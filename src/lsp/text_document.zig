const std = @import("std");
const assert = std.debug.assert;
const bounded = @import("../stdx.zig").bounded;
const json = @import("json");
const Charmap = @import("../text.zig").charmap.Charmap;
const LineIndex = @import("../text.zig").line_index.LineIndex;
const scan = @import("../text.zig").scan;
const ArrayType = bounded.ArrayType;
const Buffer = bounded.Buffer;
const Encoding = LineIndex.Encoding;
const Point = LineIndex.Point;
const Random = @import("../testing/random.zig");
const Range = LineIndex.Range;
const Span = bounded.Span;
const StaticAllocator = @import("../stdx.zig").StaticAllocator;
const log = @import("../stdx.zig").log;
const path = @import("../platform.zig").path;

pub const TextDocument = struct {
    encoding: Encoding,
    lines: LineIndex,
    place: ?TextPool.Place,
    pool: ?*TextPool,
    slot: u32,
    text: Buffer,
    uri_bytes: Buffer,
    version: i64,

    pub const Capacity = struct {
        line_count_max: u32,
        text_bytes_max: u32,
        uri_bytes_max: u32,
    };

    pub const CapacityError = error{ LinesExhausted, TextExhausted };
    pub const ChangeError = Error || RangeError;
    pub const Decode = *const fn (buffer: *Buffer) (Buffer.CapacityError || EncodingError)!void;
    pub const EncodingError = error{ ByteUndefined, EncodingUnsupported, NullByte };
    pub const Error = CapacityError || SyntaxError;
    pub const LoadError = Error || EncodingError || error{FileUnreadable};
    pub const Pool = TextPool;
    pub const RangeError = error{ RangeBackward, RangeOutside };
    pub const ReadError = Error || EncodingError || StreamError;
    pub const StreamError = error{ReadFailed};
    pub const SyntaxError = error{UTF8Invalid};
    pub const URIError = error{URITooLong};

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!TextDocument {
        assert(capacity.line_count_max > 0);
        assert(capacity.text_bytes_max > 0);
        assert(capacity.uri_bytes_max > 0);

        var lines = try LineIndex.init(gpa, capacity.line_count_max);
        errdefer lines.deinit(gpa);

        var text = try Buffer.init(gpa, capacity.text_bytes_max);
        errdefer text.deinit(gpa);

        const uri_bytes = try Buffer.init(gpa, capacity.uri_bytes_max);

        const document: TextDocument = .{
            .encoding = .utf16,
            .lines = lines,
            .place = null,
            .pool = null,
            .slot = 0,
            .text = text,
            .uri_bytes = uri_bytes,
            .version = 0,
        };

        assert(document.line_count() == 1);

        return document;
    }

    fn init_pooled(
        gpa: std.mem.Allocator,
        pool: *TextPool,
        uri_bytes_max: u32,
    ) std.mem.Allocator.Error!TextDocument {
        assert(uri_bytes_max > 0);
        assert(pool.class_count > 0);

        const uri_bytes = try Buffer.init(gpa, uri_bytes_max);

        return .{
            .encoding = .utf16,
            .lines = undefined,
            .place = null,
            .pool = pool,
            .slot = 0,
            .text = undefined,
            .uri_bytes = uri_bytes,
            .version = 0,
        };
    }

    pub fn deinit(document: *TextDocument, gpa: std.mem.Allocator) void {
        assert(document.uri_bytes.count() <= document.uri_bytes.capacity());

        if (document.pool == null) {
            assert(document.line_count() > 0);
            assert(document.text.count() <= document.text.capacity());

            document.lines.deinit(gpa);
            document.text.deinit(gpa);
        }

        document.uri_bytes.deinit(gpa);
        document.* = undefined;
    }

    pub fn apply(document: *TextDocument, range: ?Range, text: []const u8) ChangeError!void {
        assert(text.len <= std.math.maxInt(u32));
        if (range) |held| assert(held.start.line < std.math.maxInt(u32));

        const asked = range orelse return document.text_replace(text);
        const span = try document.span_checked(asked);

        assert(span.end() <= document.text_count());

        return document.splice(span, text);
    }

    pub fn apply_text(
        document: *TextDocument,
        range: ?Range,
        message: *const json.Document,
        text: json.Node,
    ) ChangeError!void {
        assert(@backingInt(text) < message.node_count);
        if (range) |held| assert(held.start.line < std.math.maxInt(u32));

        const asked = range orelse return document.text_set(message, text);
        const span = try document.span_checked(asked);

        assert(span.end() <= document.text_count());

        return document.splice_text(span, message, text);
    }

    fn encoding_get(document: *const TextDocument) Encoding {
        return document.encoding;
    }

    pub fn encoding_set(document: *TextDocument, encoding: Encoding) void {
        document.encoding = encoding;

        assert(document.encoding == encoding);
    }

    pub fn line(document: *const TextDocument, line_number: u32) []const u8 {
        assert(line_number < document.line_count());

        const start = document.lines.line_start(line_number);
        const end = document.lines.line_end(line_number, document.text.const_slice());

        assert(start <= end);
        assert(end <= document.text.count());

        return document.text.const_slice()[start..end];
    }

    pub fn line_count(document: *const TextDocument) u32 {
        const count = document.lines.count();

        assert(count > 0);

        return count;
    }

    pub fn line_end_offset(document: *const TextDocument, line_number: u32) u32 {
        assert(line_number < document.line_count());

        const end = document.lines.line_end(line_number, document.text.const_slice());

        assert(end <= document.text.count());

        return end;
    }

    pub fn line_start_offset(document: *const TextDocument, line_number: u32) u32 {
        assert(line_number < document.line_count());

        return document.lines.line_start(line_number);
    }

    pub fn load_path(
        document: *TextDocument,
        io: std.Io,
        held: []const u8,
        decode: ?Decode,
    ) LoadError!void {
        assert(held.len > 0);

        var opened = path.open(io, held) catch {
            log.line("skipping a path that could not be opened", .{});

            return error.FileUnreadable;
        };

        defer opened.close(io);

        var buffer: [load_buffer_bytes]u8 = undefined;
        var reader = opened.reader(io, &buffer);
        const unreadable = "skipping a path that could not be read";

        return document.load_read(&reader.interface, unreadable, decode);
    }

    pub fn load_stdin(document: *TextDocument, io: std.Io, decode: ?Decode) LoadError!void {
        var buffer: [load_buffer_bytes]u8 = undefined;
        var input = std.Io.File.stdin().readerStreaming(io, &buffer);

        return document.load_read(&input.interface, "standard input could not be read", decode);
    }

    fn load_read(
        document: *TextDocument,
        reader: *std.Io.Reader,
        unreadable: []const u8,
        decode: ?Decode,
    ) LoadError!void {
        assert(unreadable.len > 0);

        document.text_read(reader, decode) catch |err| switch (err) {
            error.ByteUndefined,
            error.EncodingUnsupported,
            error.LinesExhausted,
            error.NullByte,
            error.TextExhausted,
            error.UTF8Invalid,
            => |rejection| return rejection,
            error.ReadFailed => {
                log.line("{s}", .{unreadable});

                return error.FileUnreadable;
            },
        };
    }

    pub fn lines_index(document: *const TextDocument) *const LineIndex {
        assert(document.lines.count() > 0);

        return &document.lines;
    }

    pub fn offset_in(document: *const TextDocument, position: Point, encoding: Encoding) ?u32 {
        const offset = document.lines.offset_of(document.text.const_slice(), position, encoding);

        if (offset) |held| assert(held <= document.text_count());

        return offset;
    }

    pub fn offset_of(document: *const TextDocument, position: Point) ?u32 {
        return document.offset_in(position, document.encoding);
    }

    pub fn point_in(document: *const TextDocument, offset: u32, encoding: Encoding) Point {
        assert(offset <= document.text_count());

        const position = document.lines.point_of(document.text.const_slice(), offset, encoding);

        assert(position.line < document.line_count());

        return position;
    }

    pub fn point_of(document: *const TextDocument, offset: u32) Point {
        assert(offset < std.math.maxInt(u32));

        return document.point_in(offset, document.encoding);
    }

    pub fn range_of(document: *const TextDocument, span: Span) Range {
        assert(span.length <= std.math.maxInt(u32) - span.offset);

        return document.lines.range_of(document.text.const_slice(), span, document.encoding);
    }

    pub fn reset(document: *TextDocument) void {
        document.text.clear();
        document.uri_bytes.clear();
        document.version = 0;

        document.lines.clear();

        assert(document.uri_bytes.empty());
        assert(document.line_count() == 1);
    }

    fn span_checked(document: *const TextDocument, range: Range) RangeError!Span {
        const first = document.offset_of(range.start) orelse return error.RangeOutside;
        const last = document.offset_of(range.end) orelse return error.RangeOutside;
        if (first > last) return error.RangeBackward;

        assert(last <= document.text_count());

        return Span.between(.{ .start = first, .stop = last });
    }

    pub fn span_in(document: *const TextDocument, range: Range, encoding: Encoding) Span {
        const span = document.lines.span_of(document.text.const_slice(), range, encoding);

        assert(span.end() <= document.text_count());

        return span;
    }

    pub fn span_of(document: *const TextDocument, range: Range) Span {
        return document.span_in(range, document.encoding);
    }

    pub fn splice(document: *TextDocument, replaced: Span, inserted: []const u8) Error!void {
        assert(replaced.length <= std.math.maxInt(u32) - replaced.offset);
        assert(inserted.len <= std.math.maxInt(u32));

        document.room_splice(replaced, inserted);

        return spliced(&document.lines, &document.text, replaced, inserted);
    }

    pub fn splice_text(
        document: *TextDocument,
        replaced: Span,
        message: *const json.Document,
        text: json.Node,
    ) Error!void {
        assert(replaced.length <= std.math.maxInt(u32) - replaced.offset);
        assert(@backingInt(text) < message.node_count);

        const inserted = message.text_of(text) orelse return error.UTF8Invalid;
        return document.splice(replaced, inserted);
    }

    pub fn text_bytes(document: *const TextDocument) []const u8 {
        return document.text.const_slice();
    }

    pub fn text_count(document: *const TextDocument) u32 {
        return document.text.count();
    }

    pub fn text_read(
        document: *TextDocument,
        source: *std.Io.Reader,
        decode: ?Decode,
    ) ReadError!void {
        const target = document.read_target();

        target.clear();

        target.read_from(source) catch |err| {
            document.clear();

            return switch (err) {
                error.Overflow => error.TextExhausted,
                error.ReadFailed => error.ReadFailed,
            };
        };

        if (decode) |decoded| {
            decoded(target) catch |err| {
                document.clear();

                return switch (err) {
                    error.ByteUndefined,
                    error.EncodingUnsupported,
                    error.NullByte,
                    => |rejection| rejection,
                    error.Overflow => error.TextExhausted,
                };
            };
        }

        if (document.pool) |pool| return document.text_replace(pool.scratch.const_slice());

        if (!std.unicode.utf8ValidateSlice(document.text.const_slice())) {
            document.clear();

            return error.UTF8Invalid;
        }

        return document.index_rebuild();
    }

    pub fn text_replace(document: *TextDocument, bytes: []const u8) Error!void {
        document.clear();

        if (!std.unicode.utf8ValidateSlice(bytes)) return error.UTF8Invalid;

        document.room_fit(.{
            .line_count = LineIndex.line_count_of(bytes),
            .text_bytes = bytes.len,
        });

        document.text.push(bytes) catch |err| switch (err) {
            error.Overflow => {
                document.clear();

                return error.TextExhausted;
            },
        };

        return document.index_rebuild();
    }

    pub fn text_set(
        document: *TextDocument,
        message: *const json.Document,
        text: json.Node,
    ) Error!void {
        assert(@backingInt(text) < message.node_count);

        const bytes = message.text_of(text) orelse {
            document.clear();

            return error.UTF8Invalid;
        };

        return document.text_replace(bytes);
    }

    pub fn uri(document: *const TextDocument) []const u8 {
        return document.uri_bytes.const_slice();
    }

    pub fn uri_set(document: *TextDocument, bytes: []const u8) URIError!void {
        assert(bytes.len <= std.math.maxInt(u32));

        document.uri_bytes.clear();

        document.uri_bytes.push(bytes) catch |err| switch (err) {
            error.Overflow => return error.URITooLong,
        };

        assert(document.uri_bytes.count() == bytes.len);
    }

    pub fn version_get(document: *const TextDocument) i64 {
        return document.version;
    }

    pub fn version_set(document: *TextDocument, version: i64) void {
        assert(version >= std.math.minInt(i32));
        assert(version <= std.math.maxInt(i32));

        document.version = version;

        assert(document.version == version);
    }

    fn clear(document: *TextDocument) void {
        document.text.clear();
        document.lines.clear();

        assert(document.text_count() == 0);
        assert(document.line_count() == 1);
    }

    fn index_rebuild(document: *TextDocument) Error!void {
        document.lines.build(document.text.const_slice()) catch |err| switch (err) {
            error.Truncated => {
                document.clear();

                return error.LinesExhausted;
            },
        };

        document.lines.validate(document.text.count());

        assert(document.line_count() <= document.lines.capacity());
    }

    fn move_to(document: *TextDocument, place: TextPool.Place) void {
        assert(place.class != document.place.?.class);

        const pool = document.pool.?;
        const before = document.place.?;
        const text = pool.text_of(place);
        const starts = pool.lines_of(place);
        const length = document.text.count();
        const line_total = document.lines.count();

        assert(place.class != before.class);
        assert(length <= text.len);
        assert(line_total <= starts.len);

        @memcpy(text[0..length], document.text.const_slice());
        @memcpy(starts[0..line_total], document.lines.starts.const_slice());
        pool.release(before);
        document.place = place;
        document.text = .{ .allocated = false, .bytes = text, .length = length };

        document.lines = .{
            .starts = .{ .allocated = false, .buffer = starts, .item_count = line_total },
        };

        assert(document.text_count() == length);
        assert(document.line_count() == line_total);
    }

    fn place_release(document: *TextDocument) void {
        const pool = document.pool.?;
        const place = document.place.?;

        assert(document.text_count() == 0);
        assert(document.line_count() == 1);

        pool.release(place);
        document.place = null;
        document.text = undefined;
        document.lines = undefined;
    }

    fn place_set(document: *TextDocument, place: TextPool.Place) void {
        const pool = document.pool.?;

        assert(document.place == null);
        assert(place.class < pool.class_count);
        assert(place.slot < pool.classes[place.class].slot_count);

        document.place = place;
        document.text = .{ .allocated = false, .bytes = pool.text_of(place), .length = 0 };

        document.lines = .{
            .starts = .{ .allocated = false, .buffer = pool.lines_of(place), .item_count = 0 },
        };

        document.lines.clear();

        assert(document.text_count() == 0);
        assert(document.line_count() == 1);
    }

    fn read_target(document: *TextDocument) *Buffer {
        if (document.pool) |pool| return &pool.scratch;
        return &document.text;
    }

    fn room_fit(document: *TextDocument, wanted: TextPool.Room) void {
        assert(wanted.text_bytes < std.math.maxInt(u32));

        const pool = document.pool orelse return;
        const place = document.place.?;

        assert(document.text_count() == 0);
        assert(wanted.line_count > 0);

        const below = pool.acquire(wanted, place.class) orelse {
            return document.room_make(wanted);
        };

        document.move_to(below);

        assert(document.place.?.class < place.class);
    }

    fn room_make(document: *TextDocument, wanted: TextPool.Room) void {
        assert(wanted.text_bytes < std.math.maxInt(u32));

        const pool = document.pool orelse return;
        const place = document.place.?;

        assert(wanted.line_count > 0);

        if (pool.classes[place.class].holds(wanted)) return;

        const above = pool.acquire(wanted, pool.class_count) orelse {
            return;
        };

        document.move_to(above);

        assert(document.place.?.class > place.class);
    }

    fn room_splice(document: *TextDocument, replaced: Span, inserted: []const u8) void {
        assert(inserted.len <= std.math.maxInt(u32));

        if (document.pool == null) return;

        assert(replaced.end() <= document.text_count());

        const line_total = document.lines.spliced_line_count(replaced, &.{
            .inserted = inserted,
            .source = document.text_bytes(),
        });

        const length: u64 = @as(u64, document.text_count()) - replaced.length + inserted.len;

        document.room_make(.{
            .line_count = line_total,
            .text_bytes = length,
        });
    }
};

const TextPool = struct {
    class_count: u32,
    classes: [class_count_max]Class,
    scratch: Buffer,

    const ClassPosition = struct {
        count: u32,
        index: u32,
    };

    const Room = struct {
        line_count: u64,
        text_bytes: u64,
    };

    const SlotShare = struct {
        class_count: u32,
        text_bytes: u32,
    };

    pub const Capacity = struct {
        document_count_max: u32,
        line_count_max: u32,
        pool_bytes_max: u32,
        text_bytes_max: u32,
        text_bytes_min: u32,
    };

    pub const Class = struct {
        free: ArrayType(u32),
        line_count: u32,
        lines: []u32,
        slot_count: u32,
        text_bytes: u32,
        texts: []u8,

        fn init(
            gpa: std.mem.Allocator,
            capacity: *const Capacity,
            position: ClassPosition,
        ) std.mem.Allocator.Error!Class {
            assert(position.index < position.count);

            const text_bytes = class_text_bytes(capacity, position.index);
            const line_count = class_line_count(capacity, text_bytes);

            const slot_count = class_slot_count(capacity, .{
                .class_count = position.count,
                .text_bytes = text_bytes,
            });

            const texts = try StaticAllocator.reserve(u8, gpa, slot_count * text_bytes);
            errdefer StaticAllocator.release(u8, gpa, texts);

            const lines = try StaticAllocator.reserve(u32, gpa, slot_count * line_count);
            errdefer StaticAllocator.release(u32, gpa, lines);

            var free = try ArrayType(u32).init(gpa, slot_count);

            for (0..slot_count) |taken| free.push(slot_count - 1 - @as(u32, @intCast(taken)));

            assert(free.full());
            assert(free.get(slot_count - 1) == 0);

            return .{
                .free = free,
                .line_count = line_count,
                .lines = lines,
                .slot_count = slot_count,
                .text_bytes = text_bytes,
                .texts = texts,
            };
        }

        fn deinit(class: *Class, gpa: std.mem.Allocator) void {
            assert(class.free.count() <= class.slot_count);
            assert(class.texts.len == @as(usize, class.slot_count) * class.text_bytes);

            StaticAllocator.release(u8, gpa, class.texts);
            StaticAllocator.release(u32, gpa, class.lines);
            class.free.deinit(gpa);
            class.* = undefined;
        }

        fn holds(class: *const Class, wanted: Room) bool {
            assert(class.text_bytes > 0);
            assert(class.line_count > 0);

            if (wanted.text_bytes > class.text_bytes) return false;
            return wanted.line_count <= class.line_count;
        }
    };

    pub const Place = struct {
        class: u32,
        slot: u32,
    };

    fn init(gpa: std.mem.Allocator, capacity: *const Capacity) std.mem.Allocator.Error!*TextPool {
        assert(capacity.text_bytes_min > 0);
        assert(capacity.text_bytes_min <= capacity.text_bytes_max);
        assert(capacity.line_count_max > 0);
        assert(capacity.line_count_max <= capacity.text_bytes_max);
        assert(capacity.pool_bytes_max >= capacity.text_bytes_max);

        const pool = try StaticAllocator.create(TextPool, gpa);
        errdefer StaticAllocator.destroy(TextPool, gpa, pool);

        pool.class_count = class_count_of(capacity);

        pool.scratch = try Buffer.init(gpa, capacity.text_bytes_max);
        errdefer pool.scratch.deinit(gpa);

        var initialised: u32 = 0;
        errdefer for (pool.classes[0..initialised]) |*class| class.deinit(gpa);

        for (pool.classes[0..pool.class_count], 0..) |*class, class_index| {
            const position: ClassPosition = .{
                .count = pool.class_count,
                .index = @intCast(class_index),
            };

            class.* = try .init(gpa, capacity, position);
            initialised += 1;
        }

        assert(pool.classes[pool.class_count - 1].text_bytes == capacity.text_bytes_max);
        assert(pool.classes[pool.class_count - 1].line_count == capacity.line_count_max);

        return pool;
    }

    fn deinit(pool: *TextPool, gpa: std.mem.Allocator) void {
        assert(pool.class_count > 0);
        assert(pool.class_count <= class_count_max);

        for (pool.classes[0..pool.class_count]) |*class| class.deinit(gpa);

        pool.scratch.deinit(gpa);
        StaticAllocator.destroy(TextPool, gpa, pool);
    }

    fn acquire(pool: *TextPool, wanted: Room, class_end: u32) ?Place {
        assert(class_end <= pool.class_count);
        assert(wanted.line_count > 0);
        assert(wanted.text_bytes < std.math.maxInt(u32));

        for (pool.classes[0..class_end], 0..) |*class, class_index| {
            if (!class.holds(wanted)) continue;

            const slot = class.free.pop() orelse continue;

            assert(slot < class.slot_count);

            return .{ .class = @intCast(class_index), .slot = slot };
        }

        return null;
    }

    fn lines_of(pool: *const TextPool, place: Place) []u32 {
        assert(place.class < pool.class_count);

        const class = &pool.classes[place.class];
        const start = @as(usize, place.slot) * class.line_count;

        assert(place.slot < class.slot_count);
        assert(start + class.line_count <= class.lines.len);

        return class.lines[start..][0..class.line_count];
    }

    fn release(pool: *TextPool, place: Place) void {
        assert(place.class < pool.class_count);

        const class = &pool.classes[place.class];

        assert(place.slot < class.slot_count);
        assert(!class.free.full());

        class.free.push(place.slot);
    }

    fn text_of(pool: *const TextPool, place: Place) []u8 {
        assert(place.class < pool.class_count);

        const class = &pool.classes[place.class];
        const start = @as(usize, place.slot) * class.text_bytes;

        assert(place.slot < class.slot_count);
        assert(start + class.text_bytes <= class.texts.len);

        return class.texts[start..][0..class.text_bytes];
    }
};

pub const PooledError = error{
    PoolExhausted,
    URITooLong,
};

const TestReader = json.DocumentType(.{ .node_count_max = 4, .text_bytes_max = 64 });
pub const class_count_max: u32 = 16;
pub const load_buffer_bytes: u32 = 1 << 12;
const test_line_count_max: u32 = 8;
const test_text_bytes_max: u32 = 1 << 12;
const test_uri_bytes_max: u32 = 64;
const test_edit_count: u32 = 4_000;

const test_capacity: TextDocument.Capacity = .{
    .line_count_max = test_line_count_max,
    .text_bytes_max = test_text_bytes_max,
    .uri_bytes_max = test_uri_bytes_max,
};

pub fn pool_init(
    gpa: std.mem.Allocator,
    capacity: *const TextPool.Capacity,
) std.mem.Allocator.Error!*TextPool {
    return TextPool.init(gpa, capacity);
}

pub fn pool_deinit(pool: *TextPool, gpa: std.mem.Allocator) void {
    pool.deinit(gpa);
}

pub fn pooled_init(
    gpa: std.mem.Allocator,
    pool: *TextPool,
    uri_bytes_max: u32,
) std.mem.Allocator.Error!TextDocument {
    assert(uri_bytes_max < std.math.maxInt(u32));

    return TextDocument.init_pooled(gpa, pool, uri_bytes_max);
}

pub fn pooled_open(document: *TextDocument, uri: []const u8) PooledError!void {
    const pool = document.pool.?;

    assert(uri.len > 0);
    assert(document.place == null);

    document.uri_set(uri) catch |err| switch (err) {
        error.URITooLong => {
            document.uri_bytes.clear();

            return err;
        },
    };

    const place = pool.acquire(.{ .line_count = 1, .text_bytes = 0 }, pool.class_count) orelse {
        document.uri_bytes.clear();

        return error.PoolExhausted;
    };

    document.place_set(place);
}

pub fn pooled_close(document: *TextDocument) void {
    assert(document.pool != null);
    assert(document.place != null);

    document.reset();
    document.place_release();

    assert(document.place == null);
}

fn class_count_of(capacity: *const TextPool.Capacity) u32 {
    assert(capacity.text_bytes_min <= capacity.text_bytes_max);
    assert(@as(u64, capacity.text_bytes_min) << (class_count_max - 1) >= capacity.text_bytes_max);

    for (0..class_count_max) |class_index| {
        const text_bytes = class_text_bytes(capacity, @intCast(class_index));

        if (text_bytes == capacity.text_bytes_max) {
            assert(class_index + 1 < std.math.maxInt(u32));

            return @intCast(class_index + 1);
        }
    }

    unreachable;
}

fn class_line_count(capacity: *const TextPool.Capacity, text_bytes: u32) u32 {
    assert(text_bytes > 0);
    assert(text_bytes <= capacity.text_bytes_max);

    const scaled = @divFloor(
        @as(u64, capacity.line_count_max) * text_bytes,
        capacity.text_bytes_max,
    );

    const count: u32 = @intCast(@max(scaled, 1));

    assert(count <= capacity.line_count_max);

    return count;
}

fn class_slot_count(capacity: *const TextPool.Capacity, share: TextPool.SlotShare) u32 {
    assert(share.text_bytes > 0);
    assert(share.class_count > 0);

    const per_class = @divFloor(capacity.pool_bytes_max, share.class_count);
    const count = @divFloor(per_class, share.text_bytes);

    return std.math.clamp(count, 1, capacity.document_count_max);
}

fn class_text_bytes(capacity: *const TextPool.Capacity, class_index: u32) u32 {
    assert(class_index < class_count_max);
    assert(capacity.text_bytes_min > 0);

    const doubled = @as(u64, capacity.text_bytes_min) << @intCast(class_index);
    const returned: u32 = @intCast(@min(doubled, capacity.text_bytes_max));

    assert(returned >= capacity.text_bytes_min);
    assert(returned <= capacity.text_bytes_max);

    return returned;
}

fn spliced(
    lines: *LineIndex,
    text: *Buffer,
    replaced: Span,
    inserted: []const u8,
) TextDocument.Error!void {
    assert(replaced.length <= std.math.maxInt(u32) - replaced.offset);

    const start = replaced.offset;
    const end = replaced.end();

    assert(end <= text.count());

    if (!scan.is_char_boundary(text.const_slice(), start)) return error.UTF8Invalid;
    if (!scan.is_char_boundary(text.const_slice(), end)) return error.UTF8Invalid;
    if (!std.unicode.utf8ValidateSlice(inserted)) return error.UTF8Invalid;

    const length = @as(usize, text.count()) - replaced.length + inserted.len;
    if (length > text.capacity()) return error.TextExhausted;

    const plan = lines.splice_plan(replaced, &.{
        .inserted = inserted,
        .source = text.const_slice(),
    }) orelse {
        text.clear();
        lines.clear();

        return error.LinesExhausted;
    };

    text.splice(replaced, inserted) catch unreachable;
    lines.splice_apply(replaced, inserted, &plan);
    lines.validate(text.count());

    assert(text.count() == length);
}

fn test_failing_stream(
    _: *std.Io.Reader,
    _: *std.Io.Writer,
    _: std.Io.Limit,
) std.Io.Reader.StreamError!usize {
    return error.ReadFailed;
}

fn test_document(gpa: std.mem.Allocator) error{OutOfMemory}!TextDocument {
    return TextDocument.init(gpa, test_capacity);
}

fn parsed(reader: *TestReader, source: []const u8) !json.Node {
    assert(source.len <= std.math.maxInt(u32));

    try reader.parse(source);

    return reader.root();
}

test TextDocument {
    var document: TextDocument = try .init(std.testing.allocator, .{
        .line_count_max = 8,
        .text_bytes_max = 64,
        .uri_bytes_max = 32,
    });

    defer document.deinit(std.testing.allocator);

    try document.text_replace("one\ntwo\n");
    try document.splice(Span.between(.{ .start = 4, .stop = 7 }), "six");

    try std.testing.expectEqualStrings("one\nsix\n", document.text_bytes());
    try std.testing.expectEqual(3, document.line_count());
    try std.testing.expectEqual(1, document.lines_index().line_of(5));
    try std.testing.expectEqual(Point{ .character = 1, .line = 1 }, document.point_of(5));
    try std.testing.expectError(error.UTF8Invalid, document.text_replace("\xff"));
}

test "a document indexes its lines and maps positions" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    var reader: TestReader = undefined;

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try held.text_set(&reader.base, try parsed(&reader, "\"one\\ntwo\\nthree\""));
    try std.testing.expectEqual(3, held.line_count());
    try std.testing.expectEqual(13, held.text_count());
    try std.testing.expectEqualStrings("two\n", held.line(1));
    try std.testing.expectEqualStrings("three", held.line(2));
    try std.testing.expectEqual(8, held.line_start_offset(2));
    try std.testing.expectEqual(8, held.line_end_offset(1));
    try std.testing.expectEqual(13, held.line_end_offset(2));
    try std.testing.expectEqual(Point{ .character = 1, .line = 2 }, held.point_of(9));
    try std.testing.expectEqual(9, held.offset_of(.{ .character = 1, .line = 2 }));
    try std.testing.expectEqual(null, held.offset_of(.{ .character = 0, .line = 9 }));
    try std.testing.expectEqual(
        Point{ .character = 3, .line = 1 },
        held.range_of(Span.between(.{ .start = 4, .stop = 7 })).end,
    );
    try std.testing.expectEqual(
        Point{ .character = 5, .line = 2 },
        held.range_of(Span.between(.{ .start = 4, .stop = 99 })).end,
    );

    try std.testing.expectEqual(
        Span.between(.{ .start = 4, .stop = 7 }),
        held.span_of(held.range_of(Span.between(.{ .start = 4, .stop = 7 }))),
    );

    try std.testing.expectEqual(
        Span.between(.{ .start = 4, .stop = 7 }),
        held.span_in(
            .{
                .end = .{ .character = 3, .line = 1 },
                .start = .{ .character = 0, .line = 1 },
            },
            .utf32,
        ),
    );

    try std.testing.expectEqual(3, held.lines_index().count());
}

test "a position counts units in the negotiated encoding" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    var reader: TestReader = undefined;

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try held.text_set(&reader.base, try parsed(&reader, "\"let value = \u{1F600}x;\""));

    const offset = held.text_count() - 2;

    try std.testing.expectEqual(Point{ .character = 14, .line = 0 }, held.point_of(offset));
    try std.testing.expectEqual(offset, held.offset_of(.{ .character = 14, .line = 0 }));

    held.encoding_set(.utf8);

    try std.testing.expectEqual(Encoding.utf8, held.encoding_get());
    try std.testing.expectEqual(Point{ .character = 16, .line = 0 }, held.point_of(offset));
    try std.testing.expectEqual(offset, held.offset_in(.{ .character = 14, .line = 0 }, .utf16));
    try std.testing.expectEqual(
        Point{ .character = 13, .line = 0 },
        held.point_in(offset, .utf32),
    );

    try std.testing.expectEqual(
        Span.between(.{ .start = offset, .stop = offset + 1 }),
        held.span_in(
            .{
                .end = .{ .character = 15, .line = 0 },
                .start = .{ .character = 14, .line = 0 },
            },
            .utf16,
        ),
    );
}

test "a splice replaces the bytes it names" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    var reader: TestReader = undefined;

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try held.text_replace("one\ntwo\n");

    const range: Range = .{
        .end = .{ .character = 3, .line = 1 },
        .start = .{ .character = 0, .line = 1 },
    };

    try held.apply(range, "six");
    try std.testing.expectEqualStrings("one\nsix\n", held.text_bytes());

    const inserted = try parsed(&reader, "\"a\\nb\"");
    const full_document: ?Range = null;

    try held.splice_text(Span.between(.{ .start = 0, .stop = 3 }), &reader.base, inserted);
    try std.testing.expectEqualStrings("a\nb\nsix\n", held.text_bytes());
    try std.testing.expectEqual(4, held.line_count());
    try held.apply(full_document, "three");
    try std.testing.expectEqualStrings("three", held.text_bytes());
    try std.testing.expectEqual(1, held.line_count());
}

test "a change outside or behind the document is refused" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try held.text_replace("one\ntwo\n");

    const outside: Range = .{
        .end = .{ .character = 0, .line = 9 },
        .start = .{ .character = 0, .line = 0 },
    };

    const backward: Range = .{
        .end = .{ .character = 1, .line = 0 },
        .start = .{ .character = 1, .line = 1 },
    };

    try std.testing.expectError(error.RangeOutside, held.apply(outside, "x"));
    try std.testing.expectError(error.RangeBackward, held.apply(backward, "x"));
    try std.testing.expectEqualStrings("one\ntwo\n", held.text_bytes());

    var reader: TestReader = undefined;
    const inserted = try parsed(&reader, "\"six\"");

    const second: Range = .{
        .end = .{ .character = 3, .line = 1 },
        .start = .{ .character = 0, .line = 1 },
    };

    const refused = held.apply_text(outside, &reader.base, inserted);
    const full_document: ?Range = null;

    try std.testing.expectError(error.RangeOutside, refused);
    try held.apply_text(second, &reader.base, inserted);
    try std.testing.expectEqualStrings("one\nsix\n", held.text_bytes());
    try held.apply_text(full_document, &reader.base, inserted);
    try std.testing.expectEqualStrings("six", held.text_bytes());
}

test "a path that cannot be opened is unreadable" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    const io = std.testing.io;
    const no_decode: ?TextDocument.Decode = null;
    const loaded = held.load_path(io, "missing/scylla.txt", no_decode);

    try std.testing.expectError(error.FileUnreadable, loaded);
    try std.testing.expectEqual(0, held.text_count());
}

test "a splice the document cannot take is rejected" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    var reader: TestReader = undefined;

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try held.text_set(&reader.base, try parsed(&reader, "\"\u{1F600}\""));
    try std.testing.expectError(
        error.UTF8Invalid,
        held.splice(
            Span.between(.{
                .start = 1,
                .stop = 2,
            }),
            "x",
        ),
    );

    try std.testing.expectError(
        error.UTF8Invalid,
        held.splice(
            Span.between(.{
                .start = 0,
                .stop = 4,
            }),
            "\xff",
        ),
    );

    const flood: [test_text_bytes_max]u8 = @splat('x');

    try std.testing.expectError(
        error.TextExhausted,
        held.splice(
            Span.between(.{
                .start = 0,
                .stop = 0,
            }),
            &flood,
        ),
    );
    try std.testing.expectEqual(4, held.text_count());

    try std.testing.expectError(
        error.LinesExhausted,
        held.splice(Span.between(.{ .start = 0, .stop = 0 }), "\n\n\n\n\n\n\n\n\n"),
    );

    try std.testing.expectEqual(0, held.text_count());
    try std.testing.expectEqual(1, held.line_count());
}

test "a text past the limits is rejected whole" {
    const large = "\"" ++ @as([8_192]u8, @splat('x')) ++ "\"";
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    var reader: TestReader = undefined;

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    const large_text = try parsed(&reader, large);

    try std.testing.expectError(error.TextExhausted, held.text_set(&reader.base, large_text));
    try std.testing.expectEqual(0, held.text_count());

    const breaks = try parsed(&reader, "\"\\n\\n\\n\\n\\n\\n\\n\\n\\n\"");

    try std.testing.expectError(error.LinesExhausted, held.text_set(&reader.base, breaks));
    try std.testing.expectEqual(1, held.line_count());
    try std.testing.expectError(error.UTF8Invalid, held.text_replace("\xff"));
    try std.testing.expectError(error.Malformed, reader.parse("\"\\udc00\""));
    try std.testing.expectEqual(0, held.text_count());
}

test "a read that fails partway leaves no half read document" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try test_document(static_allocator.allocator());
    defer held.deinit(static_allocator.allocator());

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    var partial = "alpha\nbeta\ngamma\n".*;

    var source: std.Io.Reader = .{
        .vtable = &.{ .stream = test_failing_stream },
        .buffer = partial[0..8],
        .seek = 0,
        .end = 8,
    };

    const no_decode: ?TextDocument.Decode = null;

    try held.text_replace("one\ntwo\n");
    try std.testing.expectError(error.ReadFailed, held.text_read(&source, no_decode));
    try std.testing.expectEqualStrings("", held.text_bytes());
    try std.testing.expectEqual(1, held.line_count());

    var whole: std.Io.Reader = .fixed("alpha\nbeta\n");

    try held.text_read(&whole, no_decode);
    try std.testing.expectEqualStrings("alpha\nbeta\n", held.text_bytes());

    var invalid: std.Io.Reader = .fixed("\xff\xfe");

    try std.testing.expectError(error.UTF8Invalid, held.text_read(&invalid, no_decode));
}

fn test_decode(buffer: *Buffer) (Buffer.CapacityError || TextDocument.EncodingError)!void {
    if (std.mem.startsWith(u8, buffer.const_slice(), "unsupported")) {
        return error.EncodingUnsupported;
    }

    if (std.mem.findScalar(u8, buffer.const_slice(), 0) != null) return error.NullByte;

    return Charmap.cp1252.decode(buffer);
}

test "a read decodes the bytes it was given a decoder for" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    const gpa = static_allocator.allocator();

    const pool = try pool_init(gpa, &.{
        .document_count_max = 1,
        .line_count_max = test_line_count_max,
        .pool_bytes_max = test_text_bytes_max,
        .text_bytes_max = test_text_bytes_max,
        .text_bytes_min = test_text_bytes_max,
    });

    defer pool_deinit(pool, gpa);

    var owned = try test_document(gpa);
    defer owned.deinit(gpa);

    var pooled = try pooled_init(gpa, pool, test_uri_bytes_max);
    defer pooled.deinit(gpa);

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try pooled_open(&pooled, "file:///a.py");
    defer pooled_close(&pooled);

    const flood: [test_text_bytes_max]u8 = @splat(0x80);

    for ([_]*TextDocument{ &owned, &pooled }) |held| {
        var readable: std.Io.Reader = .fixed("caf\xe9\n\x80 = 1\n");

        try held.text_read(&readable, test_decode);
        try std.testing.expectEqualStrings("caf\u{e9}\n\u{20ac} = 1\n", held.text_bytes());
        try std.testing.expectEqual(Point{ .character = 1, .line = 1 }, held.point_of(9));

        const refused = [_]struct { bytes: []const u8, rejection: TextDocument.ReadError }{
            .{ .bytes = "caf\xe9\x81", .rejection = error.ByteUndefined },
            .{ .bytes = "unsupported", .rejection = error.EncodingUnsupported },
            .{ .bytes = "caf\xe9\x00", .rejection = error.NullByte },
            .{ .bytes = &flood, .rejection = error.TextExhausted },
        };

        for (refused) |case| {
            var source: std.Io.Reader = .fixed(case.bytes);

            try std.testing.expectError(case.rejection, held.text_read(&source, test_decode));
            try std.testing.expectEqualStrings("", held.text_bytes());
            try std.testing.expectEqual(1, held.line_count());
        }
    }
}

test "a random edit sequence matches a full rebuild" {
    const words = [_][]const u8{ "", "a", "\n", "\r", "\r\n", "ab\nc", "a\rb\r\nc", "\u{00e9}" };

    const capacity: TextDocument.Capacity = .{
        .line_count_max = 256,
        .text_bytes_max = 1 << 10,
        .uri_bytes_max = test_uri_bytes_max,
    };

    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var held = try TextDocument.init(static_allocator.allocator(), capacity);
    defer held.deinit(static_allocator.allocator());

    var mirror = try TextDocument.init(static_allocator.allocator(), capacity);
    defer mirror.deinit(static_allocator.allocator());

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    var random: Random = .init(0x2545_F491_4F6C_DD1D);
    var edits: u32 = 0;

    try held.text_replace("one\ntwo\nthree\n");

    for (0..test_edit_count) |_| {
        const count = held.text_count();
        const start = random.below(count + 1);
        const end = start + random.below(count + 1 - start);
        const word = words[random.below(words.len)];

        held.splice(Span.between(.{ .start = start, .stop = end }), word) catch |err| switch (err) {
            error.LinesExhausted, error.TextExhausted, error.UTF8Invalid => continue,
        };

        edits += 1;

        try mirror.text_replace(held.text_bytes());
        try std.testing.expectEqualStrings(held.text_bytes(), mirror.text_bytes());

        try std.testing.expectEqualSlices(
            u32,
            held.lines_index().starts.const_slice(),
            mirror.lines_index().starts.const_slice(),
        );
    }

    try std.testing.expect(edits > 1_000);
}

test "a past eol change clamps to line content across crlf lf and lone cr" {
    var held = try test_document(std.testing.allocator);
    defer held.deinit(std.testing.allocator);

    try held.text_replace("function g() { return 1; }\r\nfunction f() { return f(); }\r\n");

    try held.apply(
        .{
            .end = .{ .character = 27, .line = 0 },
            .start = .{ .character = 27, .line = 0 },
        },
        " // x",
    );

    try std.testing.expectEqualStrings(
        "function g() { return 1; } // x\r\nfunction f() { return f(); }\r\n",
        held.text_bytes(),
    );

    try held.text_replace("const a = 1;\nnext\n");

    try held.apply(
        .{
            .end = .{ .character = 20, .line = 0 },
            .start = .{ .character = 20, .line = 0 },
        },
        " // y",
    );

    try std.testing.expectEqualStrings("const a = 1; // y\nnext\n", held.text_bytes());

    try held.text_replace("a = 1\rfooBar = 2\r");
    try std.testing.expectEqual(3, held.line_count());

    try held.apply(
        .{
            .end = .{ .character = 0, .line = 1 },
            .start = .{ .character = 0, .line = 1 },
        },
        "x",
    );

    try std.testing.expectEqualStrings("a = 1\rxfooBar = 2\r", held.text_bytes());

    try held.apply(
        .{
            .end = .{ .character = 0, .line = 1 },
            .start = .{ .character = 5, .line = 0 },
        },
        "\n",
    );

    try held.apply(
        .{
            .end = .{ .character = 0, .line = 2 },
            .start = .{ .character = 11, .line = 1 },
        },
        "\n",
    );

    try std.testing.expectEqualStrings("a = 1\nxfooBar = 2\n", held.text_bytes());
    try std.testing.expectEqual(3, held.line_count());
}

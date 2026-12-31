const std = @import("std");
const assert = std.debug.assert;
const Scratch = @This();

bytes: []align(alignment) u8,
kept: u32,
refused: bool = false,
used: u32,

pub const Items = struct {
    count: u32,
    offset: u32,
};

pub const Range = struct {
    offset: u32,
    size: u32,
};

pub const offset_none: u32 = std.math.maxInt(u32);
pub const alignment: u32 = @alignOf(u32);

pub fn init(bytes: []align(alignment) u8) Scratch {
    assert(bytes.len > 0);

    const limit = @min(bytes.len, offset_none - 1);
    const size = std.mem.alignBackward(u32, limit, alignment);

    return .{ .bytes = bytes[0..size], .kept = @intCast(size), .used = 0 };
}

pub fn at(scratch: *Scratch, comptime Item: type, offset: u32) *Item {
    comptime item_check(Item);

    assert(offset != offset_none);

    const limit = if (offset < scratch.kept) scratch.used else scratch.bytes.len;

    assert(offset + @sizeOf(Item) <= limit);

    return @ptrCast(@alignCast(&scratch.bytes[offset]));
}

pub fn create(scratch: *Scratch, comptime Item: type, item: Item) ?u32 {
    comptime item_check(Item);

    if (!scratch.fits(@sizeOf(Item))) return null;

    const offset = scratch.used;

    scratch.used += @sizeOf(Item);
    scratch.at(Item, offset).* = item;

    return offset;
}

pub fn keep(scratch: *Scratch, size: u32) u32 {
    assert(size <= scratch.unused().len);
    assert(scratch.used % alignment == 0);

    const offset = scratch.used;
    const padded = std.mem.alignForward(u32, offset + size, alignment);

    scratch.used = @intCast(padded);

    assert(scratch.used <= scratch.kept);

    return offset;
}

pub fn create_kept(scratch: *Scratch, comptime Item: type, item: Item) ?u32 {
    comptime item_check(Item);

    if (!scratch.fits(@sizeOf(Item))) return null;

    scratch.kept -= @sizeOf(Item);
    scratch.at(Item, scratch.kept).* = item;

    return scratch.kept;
}

fn fits(scratch: *Scratch, size: u32) bool {
    assert(scratch.used <= scratch.kept);
    assert(scratch.used % alignment == 0);
    assert(size % alignment == 0);

    const result = scratch.kept - scratch.used >= size;

    if (!result) scratch.refused = true;

    return result;
}

pub fn holds(scratch: *const Scratch, range: Range) bool {
    assert(scratch.used <= scratch.kept);
    assert(range.offset <= scratch.bytes.len);

    if (range.offset >= scratch.kept) return range.size <= scratch.bytes.len - range.offset;

    return range.offset + range.size <= scratch.used;
}

pub fn offset_of(scratch: *const Scratch, item: anytype) u32 {
    assert(@intFromPtr(item) >= @intFromPtr(scratch.bytes.ptr));

    const Item = @typeInfo(@TypeOf(item)).pointer.child;
    const offset: u32 = @intCast(@intFromPtr(item) - @intFromPtr(scratch.bytes.ptr));

    assert(offset % alignment == 0);
    assert(scratch.holds(.{ .offset = offset, .size = @sizeOf(Item) }));

    return offset;
}

pub fn release(scratch: *Scratch, used: u32) void {
    assert(used <= scratch.used);
    assert(used % alignment == 0);

    scratch.used = used;
}

pub fn slice_at(scratch: *Scratch, comptime Item: type, items: Items) []Item {
    comptime item_check(Item);

    assert(items.count > 0);
    assert(items.offset != offset_none);

    const size = items.count * @sizeOf(Item);

    assert(scratch.holds(.{ .offset = items.offset, .size = size }));

    return @ptrCast(@alignCast(scratch.bytes[items.offset..][0..size]));
}

pub fn items_from(scratch: *Scratch, comptime Item: type, offset: u32) []Item {
    comptime item_check(Item);

    assert(offset <= scratch.used);
    assert((scratch.used - offset) % @sizeOf(Item) == 0);

    return @ptrCast(@alignCast(scratch.bytes[offset..scratch.used]));
}

pub fn unused(scratch: *Scratch) []u8 {
    assert(scratch.used <= scratch.kept);
    assert(scratch.used % alignment == 0);

    return scratch.bytes[scratch.used..scratch.kept];
}

fn item_check(comptime Item: type) void {
    assert(@alignOf(Item) <= alignment);
    assert(@sizeOf(Item) > 0);
    assert(@sizeOf(Item) % alignment == 0);
}

test "a scratch hands out items in order and takes them back" {
    var bytes: [16]u8 align(alignment) = undefined;
    var scratch: Scratch = .init(&bytes);
    const first = scratch.create(u32, 7).?;
    const mark = scratch.used;
    const second = scratch.create([2]u32, .{ 8, 9 }).?;

    try std.testing.expectEqual(7, scratch.at(u32, first).*);
    try std.testing.expectEqual([2]u32{ 8, 9 }, scratch.at([2]u32, second).*);
    try std.testing.expectEqual(null, scratch.create([2]u32, .{ 0, 0 }));

    try std.testing.expectEqualSlices(u32, &.{ 7, 8, 9 }, scratch.items_from(u32, first));
    try std.testing.expectEqualSlices(u32, &.{}, scratch.items_from(u32, scratch.used));

    scratch.release(mark);

    try std.testing.expectEqual(second, scratch.create([3]u32, .{ 1, 2, 3 }).?);
    try std.testing.expectEqual(null, scratch.create(u32, 0));
    try std.testing.expectEqual(7, scratch.at(u32, first).*);
}

test "a scratch keeps items past a release until both ends meet" {
    var bytes: [16]u8 align(alignment) = undefined;
    var scratch: Scratch = .init(&bytes);
    const kept = scratch.create_kept(u32, 5).?;
    const second = scratch.create_kept(u32, 6).?;
    const first = scratch.create([2]u32, .{ 1, 2 }).?;

    try std.testing.expect(!scratch.refused);
    try std.testing.expectEqual(null, scratch.create_kept(u32, 7));
    try std.testing.expect(scratch.refused);
    try std.testing.expectEqual(null, scratch.create(u32, 7));
    try std.testing.expectEqual(0, scratch.unused().len);

    scratch.release(first);

    try std.testing.expectEqual(8, scratch.unused().len);
    try std.testing.expectEqual(5, scratch.at(u32, kept).*);
    try std.testing.expectEqual(6, scratch.at(u32, second).*);
    try std.testing.expect(!scratch.holds(.{ .offset = first, .size = 4 }));
    try std.testing.expect(scratch.holds(.{ .offset = second, .size = 8 }));
    try std.testing.expect(!scratch.holds(.{ .offset = kept, .size = 8 }));
}

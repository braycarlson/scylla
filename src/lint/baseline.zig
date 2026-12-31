const std = @import("std");
const assert = std.debug.assert;
const bounded = @import("../stdx.zig").bounded;
const path = @import("../platform.zig").path;
const scan = @import("../text.zig").scan;
const system = @import("../platform.zig").path.system;
const path_platform = @import("../platform.zig").path.platform;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;
const Baseline = @This();

claimed: bounded.ArrayType(bool),
entries: bounded.ArrayType(u64),
source: bounded.Buffer,

pub const Capacity = struct {
    entry_count_max: u32,
    file_bytes_max: u32,
};

pub const CapacityError = error{
    EntriesExhausted,
    TextExhausted,
};

pub const Error = CapacityError || path.SystemError;

pub const Finding = struct {
    code: []const u8,
    line: []const u8,
    path: []const u8,
};

pub const LoadResult = struct {
    invalid_count: u32,
    invalid_line_first: u32,
    loaded: u32,
};

const hash_prime: u64 = 0x0000_0100_0000_01b3;
const search_step_max: u32 = 64;
const capacity_test: Capacity = .{ .entry_count_max = 8, .file_bytes_max = 1 << 10 };

pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Baseline {
    assert(capacity.entry_count_max > 0);
    assert(capacity.file_bytes_max > 0);

    var entries = try bounded.ArrayType(u64).init(gpa, capacity.entry_count_max);
    errdefer entries.deinit(gpa);

    var claimed = try bounded.ArrayType(bool).init(gpa, capacity.entry_count_max);
    errdefer claimed.deinit(gpa);

    const source = try bounded.Buffer.init(gpa, capacity.file_bytes_max);
    return .{ .claimed = claimed, .entries = entries, .source = source };
}

pub fn deinit(baseline: *Baseline, gpa: std.mem.Allocator) void {
    assert(baseline.claimed.count() == baseline.entries.count());

    baseline.source.deinit(gpa);
    baseline.claimed.deinit(gpa);
    baseline.entries.deinit(gpa);
    baseline.* = undefined;
}

pub fn count(baseline: *const Baseline) u32 {
    const entry_count = baseline.entries.count();

    assert(entry_count == baseline.claimed.count());
    assert(entry_count <= baseline.entries.capacity());

    return entry_count;
}

pub fn covers(baseline: *Baseline, key: u64) bool {
    assert(key < std.math.maxInt(u64));

    const keys = baseline.entries.const_slice();
    const claimed = baseline.claimed.slice();

    assert(keys.len == claimed.len);
    assert(is_ordered(keys, claimed));

    const at = partition_point(keys, claimed, key);

    assert(at <= keys.len);

    if (at == keys.len) return false;
    if (keys[at] != key) return false;

    assert(!claimed[at]);

    claimed[at] = true;

    assert(is_ordered(keys, claimed));

    return true;
}

pub fn reset(baseline: *Baseline) void {
    assert(baseline.claimed.count() == baseline.entries.count());

    @memset(baseline.claimed.slice(), false);

    assert(is_ordered(baseline.entries.const_slice(), baseline.claimed.const_slice()));
}

pub fn key_at(baseline: *const Baseline, index: u32) u64 {
    assert(index < baseline.count());

    return baseline.entries.get(index);
}

pub fn key_of(finding: *const Finding) u64 {
    assert(finding.code.len <= std.math.maxInt(u32));

    var value = std.hash.Fnv1a_64.hash(finding.path);

    value ^= std.hash.Fnv1a_64.hash(finding.code);
    value *%= hash_prime;
    value ^= std.hash.Fnv1a_64.hash(std.mem.trim(u8, finding.line, scan.ascii_whitespace));

    assert(value *% hash_prime < std.math.maxInt(u64));

    return value *% hash_prime;
}

pub fn load(baseline: *Baseline, io: std.Io, held: []const u8) Error!LoadResult {
    assert(held.len <= std.math.maxInt(u32));

    baseline.entries.clear();
    baseline.claimed.clear();
    baseline.source.clear();

    system.read_into(io, &baseline.source, held) catch |err| switch (err) {
        error.Overflow => return error.TextExhausted,
        else => |failure| return failure,
    };

    var lines = std.mem.splitScalar(u8, baseline.source.const_slice(), '\n');
    var invalid_count: u32 = 0;
    var invalid_line_first: u32 = 0;
    var line_count: u32 = 0;

    while (lines.next()) |line| {
        line_count += 1;

        assert(line_count <= baseline.source.count() + 1);

        const text = std.mem.trim(u8, line, scan.ascii_whitespace);
        if (text.len == 0) continue;

        const key = scan.decimal_read(text) orelse {
            if (invalid_count == 0) invalid_line_first = line_count;

            invalid_count += 1;

            continue;
        };

        if (baseline.entries.full()) {
            baseline.entries.clear();
            baseline.claimed.clear();

            return error.EntriesExhausted;
        }

        baseline.entries.push(key);
        baseline.claimed.push(false);
    }

    std.sort.pdq(u64, baseline.entries.slice(), {}, std.sort.asc(u64));

    const result: LoadResult = .{
        .invalid_count = invalid_count,
        .invalid_line_first = invalid_line_first,
        .loaded = baseline.count(),
    };

    assert(is_ordered(baseline.entries.const_slice(), baseline.claimed.const_slice()));
    assert((result.invalid_count == 0) == (result.invalid_line_first == 0));

    return result;
}

pub fn record(baseline: *Baseline, key: u64) CapacityError!void {
    assert(key < std.math.maxInt(u64));
    assert(baseline.claimed.count() == baseline.entries.count());

    if (baseline.entries.full()) return error.EntriesExhausted;

    const at = partition_point(baseline.entries.const_slice(), baseline.claimed.const_slice(), key);

    baseline.entries.shift_tail(.{ .from = at, .to = at + 1 });
    baseline.entries.slice()[at] = key;
    baseline.claimed.shift_tail(.{ .from = at, .to = at + 1 });
    baseline.claimed.slice()[at] = false;
    assert(is_ordered(baseline.entries.const_slice(), baseline.claimed.const_slice()));
}

fn is_ordered(keys: []const u64, claimed: []const bool) bool {
    assert(keys.len == claimed.len);
    assert(keys.len <= std.math.maxInt(u32));

    if (keys.len < 2) return true;

    for (1..keys.len) |index| {
        if (keys[index - 1] > keys[index]) return false;

        if (keys[index - 1] == keys[index]) {
            if (!claimed[index - 1]) {
                if (claimed[index]) return false;
            }
        }
    }

    return true;
}

fn partition_point(keys: []const u64, claimed: []const bool, key: u64) u32 {
    assert(keys.len <= std.math.maxInt(u32));
    assert(keys.len == claimed.len);

    var low: u32 = 0;
    var high: u32 = @intCast(keys.len);

    for (0..search_step_max) |_| {
        if (low >= high) break;

        const middle = low + (high - low) / 2;
        const before = keys[middle] < key or (keys[middle] == key and claimed[middle]);

        if (before) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    assert(low == high);
    assert(low <= keys.len);

    return low;
}

fn file_test(buffer: []u8, temporary: *const std.testing.TmpDir) ![]const u8 {
    assert(buffer.len <= std.math.maxInt(u32));

    return std.mem.print(buffer, ".zig-cache/tmp/{s}/baseline", .{&temporary.sub_path});
}

test Baseline {
    const gpa = std.testing.allocator;
    var baseline: Baseline = try .init(gpa, .{ .entry_count_max = 8, .file_bytes_max = 1 << 10 });
    defer baseline.deinit(gpa);

    const key = Baseline.key_of(&.{ .code = "TS001", .line = "let value = 1;", .path = "a.rs" });

    try baseline.record(key);
    try expect(baseline.covers(key));
    try expect(!baseline.covers(key));
    try expectEqual(1, baseline.count());
    try expectEqual(key, baseline.key_at(0));

    baseline.reset();
    try expect(baseline.covers(key));
}

test "a baseline claims each recorded key once as a multiset" {
    const gpa = std.testing.allocator;
    var baseline = try Baseline.init(gpa, capacity_test);
    defer baseline.deinit(gpa);

    const key = Baseline.key_of(&.{ .code = "TS015", .line = "g = lambda v: v", .path = "a.py" });

    try baseline.record(key);
    try expect(baseline.covers(key));
    try expect(!baseline.covers(key));
    try expectEqual(1, baseline.count());

    try baseline.record(key);
    try expectEqual(2, baseline.count());
    try expect(baseline.covers(key));
    try expect(!baseline.covers(key));

    baseline.reset();
    try expect(baseline.covers(key));
    try expect(baseline.covers(key));
    try expect(!baseline.covers(key));

    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var file_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const file = try file_test(&file_buffer, &temporary);
    const io = std.testing.io;

    try path.write(io, &.{ .content = "5\n5\n3\n", .path = file });

    var loaded = try Baseline.init(gpa, capacity_test);
    defer loaded.deinit(gpa);

    const loaded_result = try loaded.load(io, file);

    try expectEqual(3, loaded_result.loaded);
    try expectEqual(0, loaded_result.invalid_count);
    try expectEqual(0, loaded_result.invalid_line_first);
    try expectEqual(3, loaded.count());
    try expect(loaded.covers(5));
    try expect(loaded.covers(5));
    try expect(!loaded.covers(5));
    try expect(loaded.covers(3));
    try expect(!loaded.covers(3));
}

test "a baseline key ignores leading and trailing space and separates paths and codes" {
    const spaced: Finding = .{ .code = "TS001", .line = "    let value = 1;  ", .path = "a.rs" };
    const plain: Finding = .{ .code = "TS001", .line = "let value = 1;", .path = "a.rs" };
    const elsewhere: Finding = .{ .code = "TS001", .line = "let value = 1;", .path = "b.rs" };
    const recoded: Finding = .{ .code = "TS002", .line = "let value = 1;", .path = "a.rs" };

    try expectEqual(key_of(&plain), key_of(&spaced));
    try expect(key_of(&plain) != key_of(&elsewhere));
    try expect(key_of(&plain) != key_of(&recoded));
}

test "a baseline records sorted and loads what it wrote" {
    var baseline = try Baseline.init(std.testing.allocator, capacity_test);
    defer baseline.deinit(std.testing.allocator);

    try baseline.record(7);
    try baseline.record(3);
    try baseline.record(5);
    try expect(baseline.covers(3));
    try expect(baseline.covers(5));
    try expect(!baseline.covers(4));
    try expectEqual(3, baseline.count());
    try expectEqual(3, baseline.key_at(0));
    try expectEqual(7, baseline.key_at(2));

    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var file_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const file = try file_test(&file_buffer, &temporary);
    const io = std.testing.io;

    try path.write(io, &.{ .content = "7\n\n3\nnot a key\n5\n", .path = file });

    var loaded = try Baseline.init(std.testing.allocator, capacity_test);
    defer loaded.deinit(std.testing.allocator);

    const result = try loaded.load(io, file);

    try expectEqual(3, result.loaded);
    try expectEqual(1, result.invalid_count);
    try expectEqual(4, result.invalid_line_first);
    try expectEqual(3, loaded.count());
    try expect(loaded.covers(7));
    try expectError(error.FileNotFound, loaded.load(io, "src/missing-baseline"));
}

test "a baseline reports malformed lines, git conflicts, random bytes, and empty files" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var file_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const file = try file_test(&file_buffer, &temporary);
    var baseline = try Baseline.init(gpa, capacity_test);
    defer baseline.deinit(gpa);

    const conflict = "<<<<<<< HEAD\n111\n=======\n222 x\n>>>>>>> branch\n";

    try path.write(io, &.{ .content = conflict, .path = file });

    const conflict_result = try baseline.load(io, file);

    try expectEqual(
        LoadResult{ .invalid_count = 4, .invalid_line_first = 1, .loaded = 1 },
        conflict_result,
    );
    try expectEqual(1, baseline.count());
    try expect(baseline.covers(111));
    try expect(!baseline.covers(222));

    try path.write(io, &.{ .content = "111\n\n222 x\n333\n", .path = file });

    const trailing_result = try baseline.load(io, file);

    try expectEqual(
        LoadResult{ .invalid_count = 1, .invalid_line_first = 3, .loaded = 2 },
        trailing_result,
    );
    try expect(baseline.covers(111));
    try expect(baseline.covers(333));
    try expect(!baseline.covers(222));
}

test "a baseline distinguishes random bytes and bad numbers from empty files" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var file_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const file = try file_test(&file_buffer, &temporary);
    var baseline = try Baseline.init(gpa, capacity_test);
    defer baseline.deinit(gpa);

    var prng = std.Random.DefaultPrng.init(0x5eed_cafe);
    var random_bytes: [300]u8 = undefined;

    prng.random().bytes(&random_bytes);

    try path.write(io, &.{ .content = &random_bytes, .path = file });

    const random_result = try baseline.load(io, file);

    try expectEqual(0, random_result.loaded);
    try expect(random_result.invalid_count > 0);
    try expect(random_result.invalid_line_first >= 1);
    try expectEqual(0, baseline.count());

    try path.write(io, &.{ .content = "", .path = file });

    try expectEqual(
        LoadResult{ .invalid_count = 0, .invalid_line_first = 0, .loaded = 0 },
        try baseline.load(io, file),
    );

    try path.write(io, &.{ .content = "  \n\t\r\n  \n", .path = file });

    try expectEqual(
        LoadResult{ .invalid_count = 0, .invalid_line_first = 0, .loaded = 0 },
        try baseline.load(io, file),
    );

    try path.write(io, &.{ .content = "18446744073709551616\n01\n-5\n", .path = file });

    try expectEqual(
        LoadResult{ .invalid_count = 3, .invalid_line_first = 1, .loaded = 0 },
        try baseline.load(io, file),
    );
}

test "a baseline that holds more keys than its table refuses the file" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var file_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const file = try file_test(&file_buffer, &temporary);

    try path.write(io, &.{ .content = "1\n2\n3\n", .path = file });

    var baseline = try Baseline.init(std.testing.allocator, .{
        .entry_count_max = 2,
        .file_bytes_max = 1 << 10,
    });

    defer baseline.deinit(std.testing.allocator);

    try expectError(error.EntriesExhausted, baseline.load(io, file));
    try expectEqual(0, baseline.count());
    try expect(!baseline.covers(1));

    var narrow = try Baseline.init(std.testing.allocator, .{
        .entry_count_max = 8,
        .file_bytes_max = 4,
    });

    defer narrow.deinit(std.testing.allocator);

    try expectError(error.TextExhausted, narrow.load(io, file));
    try expectEqual(0, narrow.count());
}

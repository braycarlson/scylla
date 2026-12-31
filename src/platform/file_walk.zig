const std = @import("std");
const builtin = @import("builtin");
const assert = std.debug.assert;
const bounded = @import("../stdx.zig").bounded;
const glob = @import("glob.zig");
const log = @import("../stdx.zig").log;
const path = @import("path.zig");
const path_platform = @import("path.zig").platform;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;
pub const Excludes = @import("file_walk/excludes.zig");
pub const Ignores = @import("file_walk/ignores.zig");
const Span = bounded.Span;
const FileWalk = @This();

arena: bounded.Buffer,
depth_max: u32,
entries: bounded.ArrayType(Entry),
scratch: bounded.Buffer,
stack: bounded.ArrayType(Pending),

pub const Capacity = struct {
    arena_bytes_max: u32,
    depth_max: u32,
    entry_count_max: u32,
    pending_max: u32,
};

pub const CapacityError = error{
    ArenaExhausted,
    DepthExceeded,
    EntriesExhausted,
    IgnoresExhausted,
    ListingExhausted,
    PathTooLong,
    PendingExhausted,
};

pub const Error = CapacityError || OpenError;
pub const InputError = error{PathEmpty};
pub const OpenError = error{Unopenable};

pub const Options = struct {
    depth_capped: bool = false,
    directories: bool = false,
    excludes: ?*glob.Filter,
    ignores: ?*Ignores,
    kept: []const []const u8 = &.{},
    preorder: bool = false,
    skipped: []const []const u8,
};

pub const Paths = struct {
    index: u32,
    remaining: u32,
    walk: *const FileWalk,

    pub fn next(iterator: *Paths) ?[]const u8 {
        assert(iterator.remaining <= iterator.walk.count());
        assert(iterator.index + iterator.remaining <= iterator.walk.count());

        if (iterator.remaining == 0) return null;

        const held = iterator.walk.path_of(iterator.index);

        iterator.index += 1;
        iterator.remaining -= 1;

        return held;
    }
};

const Descent = struct {
    ancestor: []const u8,
    held: []const u8,
};

const JoinedEntry = struct {
    arena: []const u8,
    name: []const u8,
    parent: Span,
};

const SiblingDirectory = struct {
    parent: []const u8,
    root: []const u8,
};

const WalkFilter = struct {
    excludes: ?*glob.Filter,
};

const Entry = struct {
    key: Span,
    path: Span,
};

const Pending = struct {
    depth: u32,
    path: Span,
    read: bool,
    recorded: bool,
};

const Root = struct {
    bytes: [path_platform.path_bytes_max]u8,
    length: u32,

    fn slice(root: *const Root) []const u8 {
        return root.bytes[0..root.length];
    }
};

const Walked = struct {
    paths: std.ArrayList([]const u8),

    fn deinit(walked: *Walked, gpa: std.mem.Allocator) void {
        for (walked.paths.items) |held| {
            gpa.free(held);
        }

        walked.paths.deinit(gpa);
    }

    fn contains(walked: *const Walked, needle: []const u8) bool {
        assert(needle.len <= std.math.maxInt(u32));

        for (walked.paths.items) |held| {
            if (std.mem.find(u8, held, needle) != null) return true;
        }

        return false;
    }

    fn starts_with(walked: *const Walked, prefix: []const u8) bool {
        assert(prefix.len <= std.math.maxInt(u32));

        for (walked.paths.items) |held| {
            if (std.mem.startsWith(u8, held, prefix)) return true;
        }

        return false;
    }

    fn equals(walked: *const Walked, expected: []const u8) bool {
        assert(expected.len <= std.math.maxInt(u32));

        for (walked.paths.items) |held| {
            if (std.mem.eql(u8, held, expected)) return true;
        }

        return false;
    }
};

const dots = [_][]const u8{ ".", ".." };
const listing_count_max: u32 = 1 << 24;

pub const skipped_default = [_][]const u8{
    ".bzr",
    ".direnv",
    ".eggs",
    ".git",
    ".git-rewrite",
    ".hg",
    ".mypy_cache",
    ".nox",
    ".pants.d",
    ".pytype",
    ".ruff_cache",
    ".snapshots",
    ".svn",
    ".tox",
    ".venv",
    ".zig-cache",
    "__pycache__",
    "__pypackages__",
    "__snapshots__",
    "build",
    "dist",
    "node_modules",
    "site-packages",
    "snapshots",
    "target",
    "testdata",
    "vendor",
    "venv",
    "zig-cache",
    "zig-out",
    "zig-pkg",
};

const capacity_test: Capacity = .{
    .arena_bytes_max = 1 << 16,
    .depth_max = 64,
    .entry_count_max = 256,
    .pending_max = 64,
};

const files_test = [_][]const u8{
    "a.html",
    "b.py",
    "templates/page.html",
    "templates/admin/list.html",
    "static/app.js",
    "static/vendor/lib.js",
    ".git/config",
    ".hidden/keep.html",
};

const stdin_name = "-";
const skipped_test = [_][]const u8{".git"};
const options_plain: Options = .{ .excludes = null, .ignores = null, .skipped = &skipped_test };

pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!FileWalk {
    assert(capacity.arena_bytes_max > 0);
    assert(capacity.depth_max > 0);
    assert(capacity.entry_count_max > 0);
    assert(capacity.pending_max > 0);

    var arena = try bounded.Buffer.init(gpa, capacity.arena_bytes_max);
    errdefer arena.deinit(gpa);

    var entries = try bounded.ArrayType(Entry).init(gpa, capacity.entry_count_max);
    errdefer entries.deinit(gpa);

    var scratch = try bounded.Buffer.init(gpa, path_platform.path_bytes_max + 1);
    errdefer scratch.deinit(gpa);

    const stack = try bounded.ArrayType(Pending).init(gpa, capacity.pending_max);

    return .{
        .arena = arena,
        .depth_max = capacity.depth_max,
        .entries = entries,
        .scratch = scratch,
        .stack = stack,
    };
}

pub fn deinit(walk: *FileWalk, gpa: std.mem.Allocator) void {
    walk.stack.deinit(gpa);
    walk.scratch.deinit(gpa);
    walk.entries.deinit(gpa);
    walk.arena.deinit(gpa);
    walk.* = undefined;
}

pub fn run(walk: *FileWalk, io: std.Io, root: []const u8, options: *const Options) Error!void {
    assert(root.len <= std.math.maxInt(u32));

    walk.clear();

    const trimmed = path.trimmed(root);
    if (trimmed.len == 0) return error.Unopenable;

    const span = copied(&walk.arena, trimmed) orelse return error.ArenaExhausted;

    walk.stack.push(.{ .depth = 0, .path = span, .read = true, .recorded = false });

    if (options.ignores) |ignores| {
        ignores.clear();
        ignores.read_parents(io, trimmed) catch |err| return ignores_exhausted(err);
    }

    var opened = false;
    var directory_count: u32 = 0;

    while (walk.stack.pop()) |directory| {
        directory_count += 1;

        assert(directory_count <= walk.arena.capacity());

        try walk.visit(io, directory, options, &opened);
    }

    if (!opened) return error.Unopenable;
}

fn clear(walk: *FileWalk) void {
    walk.arena.clear();
    walk.entries.clear();
    walk.scratch.clear();
    walk.stack.clear();
    assert(walk.empty());
    assert(walk.stack.empty());
}

pub fn count(walk: *const FileWalk) u32 {
    const entry_count = walk.entries.count();

    assert(entry_count <= walk.entries.capacity());

    return entry_count;
}

fn empty(walk: *const FileWalk) bool {
    return walk.count() == 0;
}

pub fn path_of(walk: *const FileWalk, index: u32) []const u8 {
    assert(index < walk.entries.count());

    const entry = walk.entries.get(index);

    assert(entry.path.end() <= walk.arena.count());
    assert(entry.path.length > 0);

    return entry.path.text(walk.arena.const_slice());
}

pub fn paths(walk: *const FileWalk) Paths {
    assert(walk.entries.count() <= walk.entries.capacity());

    return .{ .index = 0, .remaining = walk.count(), .walk = walk };
}

pub fn record(walk: *FileWalk, held: []const u8) (CapacityError || InputError)!void {
    if (held.len == 0) return error.PathEmpty;
    if (held.len > path_platform.path_bytes_max) return error.PathTooLong;
    if (walk.entries.full()) return error.EntriesExhausted;

    const span = copied(&walk.arena, held) orelse return error.ArenaExhausted;

    walk.entries.push(.{ .key = span, .path = span });
    assert(span.length == held.len);
}

pub fn sort(walk: *FileWalk) void {
    const arena = walk.arena.const_slice();

    std.sort.pdq(Entry, walk.entries.slice(), arena, entry_less);
    assert(walk.sorted());
}

pub fn dedup(walk: *FileWalk) void {
    if (walk.entries.count() < 2) return;

    walk.keyed();

    const arena = walk.arena.const_slice();
    const entries = walk.entries.slice();

    std.sort.pdq(Entry, entries, arena, key_less);

    var kept: u32 = 1;

    for (entries[1..]) |entry| {
        if (repeated(arena, entries[0..kept], entry)) continue;

        entries[kept] = entry;
        kept += 1;
    }

    walk.entries.truncate(kept);
    walk.sort();
}

fn keyed(walk: *FileWalk) void {
    assert(walk.entries.count() > 0);

    var buffer: [path_platform.path_bytes_max]u8 = undefined;
    const working = path.working_directory(std.Options.debug_io, &buffer) orelse "";

    assert(working.len <= buffer.len);

    for (walk.entries.slice()) |*entry| entry.key = walk.key_of(entry.path, working);
}

fn key_of(walk: *FileWalk, held: Span, working: []const u8) Span {
    assert(held.length > 0);
    assert(working.len <= path_platform.path_bytes_max);

    const text = held.text(walk.arena.const_slice());
    const driveless = path.is_rooted(text) and !path.is_absolute(text);
    const unresolved = climbs(text) or driveless;

    if (unresolved) return walk.key_folded(&.{ .held = text, .working = working }) orelse held;

    const rest = if (path.is_absolute(text))
        path.relative_of(&.{ .directory = working, .path = text })
    else
        path.undotted(text);

    if (rest.len == 0) return held;
    if (std.mem.eql(u8, rest, stdin_name)) return held;

    const length: u32 = @intCast(rest.len);

    return .{ .length = length, .offset = held.end() - length };
}

fn key_folded(
    walk: *FileWalk,
    options: *const struct { held: []const u8, working: []const u8 },
) ?Span {
    assert(options.held.len <= path_platform.path_bytes_max);
    assert(options.working.len <= path_platform.path_bytes_max);

    var joined_bytes: [path_platform.path_bytes_max * 2 + 1]u8 = undefined;
    var folded_bytes: [joined_bytes.len]u8 = undefined;
    const parts: path.Join = .{ .base = options.working, .relative = options.held };

    const joined_length = path.join(&joined_bytes, &parts) catch |err| switch (err) {
        error.Overflow => return null,
    };

    const absolute = joined_bytes[0..joined_length];

    const folded_length = path.normalised_into(&folded_bytes, absolute) catch |err| switch (err) {
        error.Overflow => return null,
    };

    const folded = folded_bytes[0..folded_length];
    const rest = path.relative_of(&.{ .directory = options.working, .path = folded });

    if (rest.len == 0) return null;

    return copied(&walk.arena, rest);
}

fn climbs(held: []const u8) bool {
    assert(held.len <= std.math.maxInt(u32));

    if (std.mem.find(u8, held, "..") == null) return false;

    var segments = path.segments(held);

    for (0..held.len + 1) |_| {
        const segment = segments.next() orelse return false;
        if (std.mem.eql(u8, segment, "..")) return true;
    }

    return false;
}

fn repeated(arena: []const u8, kept: []const Entry, entry: Entry) bool {
    assert(kept.len > 0);
    assert(entry.path.end() <= arena.len);

    for (0..kept.len) |step| {
        const previous = kept[kept.len - 1 - step];

        const keys: path.Pair = .{
            .left = previous.key.text(arena),
            .right = entry.key.text(arena),
        };

        if (path.order(&keys) != .eq) return false;
        if (same_file(arena, &.{ .left = previous, .right = entry })) return true;
    }

    return false;
}

fn same_file(arena: []const u8, pair: *const struct { left: Entry, right: Entry }) bool {
    assert(pair.left.path.end() <= arena.len);
    assert(pair.right.path.end() <= arena.len);

    const folded = pair.left.key.end() != pair.left.path.end() or
        pair.right.key.end() != pair.right.path.end();

    if (!folded) return true;

    const io = std.Options.debug_io;
    var left_buffer: [path_platform.path_bytes_max]u8 = undefined;
    var right_buffer: [path_platform.path_bytes_max]u8 = undefined;

    const left_real = path.real_path(
        io,
        pair.left.path.text(arena),
        &left_buffer,
    ) orelse return true;

    const right_real = path.real_path(
        io,
        pair.right.path.text(arena),
        &right_buffer,
    ) orelse return true;

    return std.mem.eql(u8, left_real, right_real);
}

fn key_less(arena: []const u8, left: Entry, right: Entry) bool {
    assert(left.path.end() <= arena.len);
    assert(right.path.end() <= arena.len);

    const keys = path.order(&.{ .left = left.key.text(arena), .right = right.key.text(arena) });
    if (keys != .eq) return keys == .lt;

    if (left.path.length != right.path.length) return left.path.length < right.path.length;
    return std.mem.lessThan(u8, left.path.text(arena), right.path.text(arena));
}

fn sorted(walk: *const FileWalk) bool {
    const arena = walk.arena.const_slice();
    return std.sort.isSorted(Entry, walk.entries.const_slice(), arena, entry_less);
}

fn entry_less(arena: []const u8, left: Entry, right: Entry) bool {
    assert(arena.len <= std.math.maxInt(u32));
    assert(left.path.length <= std.math.maxInt(u32) - left.path.offset);
    assert(right.path.length <= std.math.maxInt(u32) - right.path.offset);

    return path.order(&.{ .left = left.path.text(arena), .right = right.path.text(arena) }) == .lt;
}

fn ignores_exhausted(err: Ignores.CapacityError) CapacityError {
    return switch (err) {
        error.ArenaExhausted,
        error.FilesExhausted,
        error.LinesExhausted,
        error.PathTooLong,
        error.TextExhausted,
        => error.IgnoresExhausted,
    };
}

fn visit(
    walk: *FileWalk,
    io: std.Io,
    directory: Pending,
    options: *const Options,
    opened: *bool,
) Error!void {
    assert(directory.read or directory.recorded);
    if (directory.recorded) assert(options.preorder);

    if (directory.recorded) try walk.span_record(directory.path);

    if (!directory.read) return;

    const pushed_before = walk.stack.count();
    const outcome = walk.read(io, directory, options, opened);

    if (options.preorder) std.mem.reverse(Pending, walk.stack.slice()[pushed_before..]);

    return outcome;
}

fn read(
    walk: *FileWalk,
    io: std.Io,
    directory: Pending,
    options: *const Options,
    opened: *bool,
) Error!void {
    assert(directory.read);
    assert(directory.depth <= walk.depth_max);
    assert(directory.path.length > 0);

    if (options.ignores) |ignores| {
        const held = directory.path.text(walk.arena.const_slice());

        ignores.read(io, held) catch |err| return ignores_exhausted(err);
    }

    walk.scratch.clear();

    walk.scratch.push(directory.path.text(walk.arena.const_slice())) catch |err| switch (err) {
        error.Overflow => return error.PathTooLong,
    };

    var handle = open_directory(io, walk.scratch.const_slice(), true) orelse return;
    defer handle.close(io);

    opened.* = true;

    var iterator = handle.iterate();

    for (0..listing_count_max) |_| {
        const listing = iterator.next(io) catch |err| switch (err) {
            error.AccessDenied, error.PermissionDenied => return,
            error.Canceled, error.SystemResources, error.Unexpected => {
                log.line("directory listing stopped: {s}", .{@errorName(err)});

                return;
            },
        };

        const held = listing orelse return;

        try walk.read_listing(io, directory, options, held);
    }

    return error.ListingExhausted;
}

fn read_listing(
    walk: *FileWalk,
    io: std.Io,
    directory: Pending,
    options: *const Options,
    listing: std.Io.Dir.Entry,
) Error!void {
    assert(listing.name.len > 0);
    assert(directory.path.length <= std.math.maxInt(u32) - directory.path.offset);

    if (name_skipped(listing.name, options.skipped)) return;
    if (listing.kind == .sym_link) return;

    const entry: JoinedEntry = .{
        .arena = walk.arena.const_slice(),
        .name = listing.name,
        .parent = directory.path,
    };

    joined(&walk.scratch, &entry) catch |err| {
        return switch (err) {
            error.Overflow => error.PathTooLong,
        };
    };

    if (listing.kind == .file) {
        if (name_kept(listing.name, options.kept)) {
            return walk.admitted(directory.depth, false, options);
        }
    }

    if (options.excludes) |excludes| {
        if (excludes.excluded_itself(walk.scratch.const_slice())) return;
    }

    const descend = switch (listing.kind) {
        .directory => true,
        .file => false,
        else => probe(io, walk.scratch.const_slice()),
    };

    if (options.ignores) |ignores| {
        const kind: Ignores.Kind = if (descend) .directory else .file;
        if (ignores.covers(walk.scratch.const_slice(), kind)) return;
    }

    return walk.admitted(directory.depth, descend, options);
}

fn admitted(walk: *FileWalk, depth: u32, descend: bool, options: *const Options) Error!void {
    assert(depth <= walk.depth_max);
    assert(walk.scratch.count() > 0);

    const deeper = depth + 1;

    if (descend) {
        if (deeper > walk.depth_max) {
            if (!options.depth_capped) return error.DepthExceeded;
        }
    }

    const span = copied(&walk.arena, walk.scratch.const_slice()) orelse {
        return error.ArenaExhausted;
    };

    if (!descend) return walk.span_record(span);

    const pending: Pending = .{
        .depth = deeper,
        .path = span,
        .read = !options.depth_capped or deeper < walk.depth_max,
        .recorded = options.directories and options.preorder,
    };

    if (options.directories) {
        if (!options.preorder) try walk.span_record(span);
    }

    if (!pending.read) {
        if (!pending.recorded) return;
    }

    if (walk.stack.full()) return error.PendingExhausted;

    walk.stack.push(pending);
}

fn span_record(walk: *FileWalk, span: Span) CapacityError!void {
    assert(span.length > 0);
    assert(span.end() <= walk.arena.count());

    if (walk.entries.full()) return error.EntriesExhausted;

    walk.entries.push(.{ .key = span, .path = span });
}

fn name_skipped(name: []const u8, skipped: []const []const u8) bool {
    assert(name.len > 0);
    assert(skipped.len <= std.math.maxInt(u32));

    for (dots) |dot| {
        if (std.mem.eql(u8, name, dot)) return true;
    }

    for (skipped) |held| {
        if (std.mem.eql(u8, name, held)) return true;
    }

    return false;
}

fn name_kept(name: []const u8, kept: []const []const u8) bool {
    assert(name.len > 0);
    assert(kept.len <= std.math.maxInt(u32));

    for (kept) |held| {
        if (std.mem.eql(u8, name, held)) return true;
    }

    return false;
}

fn copied(arena: *bounded.Buffer, bytes: []const u8) ?Span {
    assert(bytes.len <= std.math.maxInt(u32));

    const offset = arena.count();

    arena.push(bytes) catch |err| switch (err) {
        error.Overflow => return null,
    };

    assert(arena.count() - offset == bytes.len);

    return .{ .offset = offset, .length = @intCast(bytes.len) };
}

fn joined(scratch: *bounded.Buffer, entry: *const JoinedEntry) error{Overflow}!void {
    assert(entry.name.len > 0);
    assert(entry.arena.len <= std.math.maxInt(u32));
    assert(entry.parent.length <= std.math.maxInt(u32) - entry.parent.offset);

    scratch.clear();

    try scratch.push(entry.parent.text(entry.arena));
    try scratch.push_byte(path.separator);
    try scratch.push(entry.name);
    assert(scratch.count() == entry.parent.length + 1 + entry.name.len);
}

fn open_directory(io: std.Io, held: []const u8, iterate: bool) ?std.Io.Dir {
    assert(held.len > 0);

    return std.Io.Dir.cwd().openDir(io, held, .{ .iterate = iterate }) catch |err| switch (err) {
        error.AccessDenied,
        error.BadPathName,
        error.FileNotFound,
        error.NameTooLong,
        error.NotDir,
        error.PermissionDenied,
        error.SymLinkLoop,
        => null,
        else => |other| {
            log.line("directory '{s}' could not be opened: {s}", .{ held, @errorName(other) });

            return null;
        },
    };
}

fn probe(io: std.Io, held: []const u8) bool {
    assert(held.len > 0);

    var handle = open_directory(io, held, false) orelse return false;

    handle.close(io);

    return true;
}

fn dedup_expect(
    options: *const struct { expected: []const []const u8, held: []const []const u8 },
) !void {
    assert(options.held.len > 0);
    assert(options.expected.len <= options.held.len);

    const gpa = std.testing.allocator;
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    for (options.held) |name| try walk.record(name);

    walk.sort();

    for (0..2) |_| {
        walk.dedup();

        try expectEqual(options.expected.len, walk.count());

        for (options.expected, 0..) |name, index| {
            try expectEqualStrings(name, walk.path_of(@intCast(index)));
        }
    }
}

fn root_of(temporary: *const std.testing.TmpDir) !Root {
    var root: Root = .{ .bytes = undefined, .length = 0 };
    const written = try std.mem.print(&root.bytes, ".zig-cache/tmp/{s}", .{&temporary.sub_path});

    root.length = @intCast(written.len);

    return root;
}

fn tree_test(temporary: *std.testing.TmpDir) !Root {
    for (files_test) |file| {
        try write_test(temporary, file);
    }

    return root_of(temporary);
}

fn write_test(temporary: *std.testing.TmpDir, relative: []const u8) !void {
    assert(relative.len <= std.math.maxInt(u32));

    const io = std.testing.io;

    if (std.Io.Dir.path.dirname(relative)) |parent| try temporary.dir.createDirPath(io, parent);

    try temporary.dir.writeFile(io, .{ .sub_path = relative, .data = "" });
}

fn walked_test(root: []const u8, filter: WalkFilter) !Walked {
    assert(root.len <= std.math.maxInt(u32));
    if (filter.excludes) |excludes| assert(!excludes.excludes.empty());

    const gpa = std.testing.allocator;
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options: Options = .{
        .excludes = filter.excludes,
        .ignores = null,
        .skipped = &skipped_test,
    };

    try walk.run(std.testing.io, root, &options);

    walk.sort();

    var result: Walked = .{ .paths = .empty };
    errdefer result.deinit(gpa);

    var held_paths = walk.paths();

    for (0..walk.count() + 1) |_| {
        const held = held_paths.next() orelse break;

        assert(held_paths.index <= walk.count());

        const relative = if (held.len > root.len) held[root.len + 1 ..] else held;

        try result.paths.append(gpa, try gpa.dupe(u8, relative));
    } else unreachable;

    return result;
}

fn excludes_test(gpa: std.mem.Allocator) !glob.Filter {
    return glob.Filter.init(
        gpa,
        .{
            .byte_count_max = 256,
            .class_count_max = 8,
            .pattern_count_max = 8,
        },
        .inferred,
    );
}

test FileWalk {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try write_test(&temporary, "src/main.rs");
    try write_test(&temporary, "node_modules/left.js");

    const root = try root_of(&temporary);

    const capacity: Capacity = .{
        .arena_bytes_max = 1 << 12,
        .depth_max = 8,
        .entry_count_max = 16,
        .pending_max = 16,
    };

    var walk: FileWalk = try .init(gpa, capacity);
    defer walk.deinit(gpa);

    const options: Options = .{
        .excludes = null,
        .ignores = null,
        .skipped = &FileWalk.skipped_default,
    };

    try walk.run(io, root.slice(), &options);
    try expectEqual(1, walk.count());
    try expect(std.mem.endsWith(u8, walk.path_of(0), "main.rs"));
    try expectError(error.Unopenable, walk.run(io, "/no/such/directory", &options));
}

test "every file under the root is found" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var walked = try walked_test(root.slice(), .{ .excludes = null });
    defer walked.deinit(std.testing.allocator);

    const expected = [_][]const u8{
        ".hidden/keep.html",
        "a.html",
        "b.py",
        "static/app.js",
        "static/vendor/lib.js",
        "templates/admin/list.html",
        "templates/page.html",
    };

    try expectEqual(expected.len, walked.paths.items.len);

    for (expected, walked.paths.items) |want, held| {
        try expectEqualStrings(want, held);
    }
}

test "a skipped directory is never walked" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var walked = try walked_test(root.slice(), .{ .excludes = null });
    defer walked.deinit(gpa);

    try expect(!walked.contains(".git"));

    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options: Options = .{
        .excludes = null,
        .ignores = null,
        .skipped = &.{ ".git", "static" },
    };

    try walk.run(std.testing.io, root.slice(), &options);

    var app = false;
    var page = false;
    var held_paths = walk.paths();

    for (0..walk.count() + 1) |_| {
        const held = held_paths.next() orelse break;

        assert(held_paths.index <= walk.count());

        if (std.mem.endsWith(u8, held, "app.js")) app = true;
        if (std.mem.endsWith(u8, held, "a.html")) page = true;
    } else unreachable;

    try expect(!app);
    try expect(page);
}

test "a symbolic link is never followed" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);

    temporary.dir.symLink(
        io,
        "static",
        "linked",
        .{ .is_directory = true },
    ) catch |err| switch (err) {
        error.PermissionDenied => {
            if (builtin.target.os.tag != .windows) return err;
            return error.SkipZigTest;
        },
        else => return err,
    };

    try temporary.dir.symLink(io, "a.html", "linked.html", .{ .is_directory = false });

    var walked = try walked_test(root.slice(), .{ .excludes = null });
    defer walked.deinit(std.testing.allocator);

    try expect(!walked.starts_with("linked"));
    try expect(walked.equals("static/app.js"));
}

test "a walk asked for directories reports each one it descends into" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);

    try temporary.dir.createDirPath(std.testing.io, "empty/nested");

    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options: Options = .{
        .directories = true,
        .excludes = null,
        .ignores = null,
        .skipped = &skipped_test,
    };

    try walk.run(std.testing.io, root.slice(), &options);

    walk.sort();

    const expected = [_][]const u8{
        ".hidden",
        ".hidden/keep.html",
        "a.html",
        "b.py",
        "empty",
        "empty/nested",
        "static",
        "static/app.js",
        "static/vendor",
        "static/vendor/lib.js",
        "templates",
        "templates/admin",
        "templates/admin/list.html",
        "templates/page.html",
    };

    try expectEqual(expected.len, walk.count());

    var held_paths = walk.paths();

    for (expected) |want| {
        const held = held_paths.next() orelse return error.TestUnexpectedResult;

        try expectEqualStrings(want, held[root.length + 1 ..]);
    }

    const held_paths_next = held_paths.next();

    try expect(held_paths_next == null);
    try expectEqual(0, held_paths.remaining);
}

test "a preorder walk lists each directory before its contents and siblings in listing order" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const created = [_][]const u8{ "b/y/q", "a/z", "c", "b/x", "a/w/v", "d" };

    for (created) |relative| {
        try temporary.dir.createDirPath(io, relative);
    }

    const root = try root_of(&temporary);
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options: Options = .{
        .directories = true,
        .excludes = null,
        .ignores = null,
        .preorder = true,
        .skipped = &skipped_test,
    };

    try walk.run(io, root.slice(), &options);
    try expectEqual(10, walk.count());

    for (0..walk.count()) |index| {
        try preorder_check(&walk, root.slice(), @intCast(index));
    }

    try siblings_check(&walk, &.{ .parent = root.slice(), .root = root.slice() });

    for (0..walk.count()) |index| {
        try siblings_check(&walk, &.{
            .parent = walk.path_of(@intCast(index)),
            .root = root.slice(),
        });
    }
}

fn preorder_check(walk: *const FileWalk, root: []const u8, index: u32) !void {
    assert(root.len <= std.math.maxInt(u32));
    assert(index < std.math.maxInt(u32));

    const held = walk.path_of(index);
    const parent = std.Io.Dir.path.dirname(held).?;

    if (!std.mem.eql(u8, parent, root)) {
        var parent_index: ?u32 = null;

        for (0..index) |before| {
            if (std.mem.eql(u8, walk.path_of(@intCast(before)), parent)) {
                parent_index = @intCast(before);
            }
        }

        try expect(parent_index != null);
    }

    var inside = true;

    for (index + 1..walk.count()) |after| {
        const below = descends_test(&.{ .ancestor = held, .held = walk.path_of(@intCast(after)) });

        if (below) try expect(inside);

        inside = below;
    }
}

fn descends_test(descent: *const Descent) bool {
    assert(descent.held.len <= std.math.maxInt(u32));
    assert(descent.ancestor.len <= std.math.maxInt(u32));

    if (descent.held.len <= descent.ancestor.len + 1) return false;
    if (!std.mem.startsWith(u8, descent.held, descent.ancestor)) return false;

    return descent.held[descent.ancestor.len] == path.separator;
}

fn siblings_check(walk: *const FileWalk, directory: *const SiblingDirectory) !void {
    const io = std.testing.io;

    assert(std.mem.startsWith(u8, directory.parent, directory.root));

    var handle = try std.Io.Dir.cwd().openDir(io, directory.parent, .{ .iterate = true });
    defer handle.close(io);

    var iterator = handle.iterate();
    var index: u32 = 0;

    for (0..listing_count_max) |_| {
        const listing = try iterator.next(io) orelse return;

        for (index..walk.count()) |position| {
            index = @intCast(position + 1);

            const held = walk.path_of(@intCast(position));
            if (!std.mem.eql(u8, std.Io.Dir.path.dirname(held).?, directory.parent)) continue;

            try expectEqualStrings(listing.name, path.file_name(held));

            break;
        } else return error.TestUnexpectedResult;
    }

    return error.TestUnexpectedResult;
}

test "a directory is never reported as a file" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var walked = try walked_test(root.slice(), .{ .excludes = null });
    defer walked.deinit(std.testing.allocator);

    try expect(!walked.equals("templates"));
    try expect(!walked.equals("static/vendor"));
}

test "a trailing separator on the root changes nothing" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var slashed_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const slashed = try std.mem.print(&slashed_buffer, "{s}///", .{root.slice()});
    var plain = try FileWalk.init(gpa, capacity_test);
    defer plain.deinit(gpa);

    var trailed = try FileWalk.init(gpa, capacity_test);
    defer trailed.deinit(gpa);

    try plain.run(io, root.slice(), &options_plain);
    try trailed.run(io, slashed, &options_plain);
    try expectEqual(plain.count(), trailed.count());
}

test "an excluded directory is not descended into" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var excludes = try excludes_test(gpa);
    defer excludes.deinit(gpa);

    var pattern_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const pattern = try std.mem.print(&pattern_buffer, "{s}/static", .{root.slice()});

    try excludes.exclude(pattern);

    var walked = try walked_test(root.slice(), .{ .excludes = &excludes });
    defer walked.deinit(gpa);

    try expect(!walked.starts_with("static"));
    try expect(walked.equals("templates/page.html"));
}

test "a root an exclude pattern covers is walked past that pattern" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    const Case = struct { found: bool, pattern: []const u8 };

    const cases = [_]Case{
        .{ .found = true, .pattern = "" },
        .{ .found = false, .pattern = "/**" },
        .{ .found = false, .pattern = "/templates" },
        .{ .found = false, .pattern = "/templates/page.html" },
        .{ .found = false, .pattern = "/templates/**" },
        .{ .found = true, .pattern = "/static" },
    };

    for (cases) |case| {
        var excludes = try excludes_test(gpa);
        defer excludes.deinit(gpa);

        var pattern_buffer: [path_platform.path_bytes_max]u8 = undefined;

        const pattern = try std.mem.print(&pattern_buffer, "{s}{s}", .{
            root.slice(),
            case.pattern,
        });

        try excludes.exclude(pattern);

        var walked = try walked_test(root.slice(), .{ .excludes = &excludes });
        defer walked.deinit(gpa);

        try expectEqual(case.found, walked.contains("page.html"));
    }
}

test "an excluded file is left out while its neighbours stay" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var excludes = try excludes_test(gpa);
    defer excludes.deinit(gpa);

    try excludes.exclude("*.py");

    var walked = try walked_test(root.slice(), .{ .excludes = &excludes });
    defer walked.deinit(gpa);

    try expect(!walked.contains(".py"));
    try expect(walked.equals("a.html"));
}

test "an exclude pattern reads a dotted root the way an include does" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    _ = try tree_test(&temporary);

    const sub_path = &temporary.sub_path;
    var dotted_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const dotted = try std.mem.print(&dotted_buffer, "./.zig-cache/tmp/{s}", .{sub_path});
    var pattern_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const pattern = try std.mem.print(&pattern_buffer, ".zig-cache/tmp/{s}/static", .{sub_path});
    var excludes = try excludes_test(gpa);
    defer excludes.deinit(gpa);

    try excludes.exclude(pattern);

    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options: Options = .{ .excludes = &excludes, .ignores = null, .skipped = &skipped_test };

    try walk.run(std.testing.io, dotted, &options);

    for (0..walk.count()) |index| {
        try expect(std.mem.find(u8, walk.path_of(@intCast(index)), "/static/") == null);
    }

    try expect(walk.count() > 0);
}

test "a kept file name is walked past every exclude and ignore pattern" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);

    try write_test(&temporary, "templates/kept.toml");
    try write_test(&temporary, "templates/other.toml");
    try write_test(&temporary, "static/kept.toml/inner.js");
    try write_test(&temporary, "static/ignored/kept.toml");

    const io = std.testing.io;

    try temporary.dir.writeFile(io, .{ .sub_path = ".gitignore", .data = "kept.toml\nignored/\n" });

    const gpa = std.testing.allocator;
    var excludes = try excludes_test(gpa);
    defer excludes.deinit(gpa);

    try excludes.exclude("*.toml");

    var ignores = try Ignores.init(
        gpa,
        .{
            .arena_bytes_max = 1 << 12,
            .file_count_max = 16,
            .line_count_max = 64,
            .text_bytes_max = 1 << 12,
        },
        .{ .parents = false },
    );

    defer ignores.deinit(gpa);

    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options: Options = .{
        .excludes = &excludes,
        .ignores = &ignores,
        .kept = &.{"kept.toml"},
        .skipped = &skipped_test,
    };

    try walk.run(io, root.slice(), &options);

    var kept_count: u32 = 0;
    var neighbour_count: u32 = 0;

    for (0..walk.count()) |index| {
        const held = walk.path_of(@intCast(index));

        try expect(std.mem.find(u8, held, "inner.js") == null);
        try expect(std.mem.find(u8, held, "ignored") == null);

        if (std.mem.endsWith(u8, held, "templates/kept.toml")) kept_count += 1;
        if (std.mem.endsWith(u8, held, "a.html")) neighbour_count += 1;
        if (std.mem.endsWith(u8, held, "other.toml")) return error.TestUnexpectedResult;
    }

    try expectEqual(1, kept_count);
    try expectEqual(1, neighbour_count);
}

test "a root that names nothing says so" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    try expectError(error.Unopenable, walk.run(io, "/no/such/directory/anywhere", &options_plain));
    try expectError(error.Unopenable, walk.run(io, "", &options_plain));
    try expect(walk.empty());
}

test "an empty directory walks to nothing" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try root_of(&temporary);
    var walked = try walked_test(root.slice(), .{ .excludes = null });
    defer walked.deinit(std.testing.allocator);

    try expectEqual(0, walked.paths.items.len);
}

test "a tree deeper than the stack is refused" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var name_buffer: [256]u8 = undefined;
    var name = std.Io.Writer.fixed(&name_buffer);

    for (0..12) |index| {
        try name.print("d{d}/", .{index});
    }

    try name.writeAll("leaf.html");
    try write_test(&temporary, name.buffered());

    const root = try root_of(&temporary);
    var capacity = capacity_test;

    capacity.depth_max = 2;

    var walk = try FileWalk.init(gpa, capacity);
    defer walk.deinit(gpa);

    try expectError(error.DepthExceeded, walk.run(std.testing.io, root.slice(), &options_plain));
}

test "a capped walk reports what lies within its depth and reads no deeper" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try write_test(&temporary, "d0/d1/d2/deep.html");
    try write_test(&temporary, "d0/shallow.html");

    const root = try root_of(&temporary);
    var capacity = capacity_test;

    capacity.depth_max = 2;

    var walk = try FileWalk.init(gpa, capacity);
    defer walk.deinit(gpa);

    const options: Options = .{
        .depth_capped = true,
        .directories = true,
        .excludes = null,
        .ignores = null,
        .skipped = &skipped_test,
    };

    try walk.run(std.testing.io, root.slice(), &options);

    walk.sort();

    const expected = [_][]const u8{ "d0", "d0/d1", "d0/shallow.html" };

    try expectEqual(expected.len, walk.count());

    for (expected, 0..) |want, index| {
        const held = walk.path_of(@intCast(index));

        try expectEqualStrings(want, held[root.length + 1 ..]);
    }

    try expectError(error.DepthExceeded, walk.run(std.testing.io, root.slice(), &options_plain));
}

test "a walk larger than the entry table is truncated" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    for (0..32) |index| {
        var name_buffer: [32]u8 = undefined;
        const name = try std.mem.print(&name_buffer, "file{d}.html", .{index});

        try write_test(&temporary, name);
    }

    const root = try root_of(&temporary);
    var capacity = capacity_test;

    capacity.entry_count_max = 4;

    var walk = try FileWalk.init(gpa, capacity);
    defer walk.deinit(gpa);

    try expectError(error.EntriesExhausted, walk.run(std.testing.io, root.slice(), &options_plain));
}

test "a walk that outgrows its arena is truncated" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var capacity = capacity_test;

    capacity.arena_bytes_max = 64;

    var walk = try FileWalk.init(gpa, capacity);
    defer walk.deinit(gpa);

    try expectError(error.ArenaExhausted, walk.run(std.testing.io, root.slice(), &options_plain));
}

test "a walk with more pending directories than its stack holds is refused" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var capacity = capacity_test;

    capacity.pending_max = 1;

    var walk = try FileWalk.init(gpa, capacity);
    defer walk.deinit(gpa);

    const outcome = walk.run(std.testing.io, root.slice(), &options_plain);

    try expectError(error.PendingExhausted, outcome);
}

test "a second run forgets the first" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    try walk.run(io, root.slice(), &options_plain);

    const walked_count = walk.count();

    try walk.run(io, root.slice(), &options_plain);
    try expectEqual(walked_count, walk.count());
}

test "a sorted walk reads the same every time" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    var walked_once = try walked_test(root.slice(), .{ .excludes = null });
    defer walked_once.deinit(gpa);

    var walked_twice = try walked_test(root.slice(), .{ .excludes = null });
    defer walked_twice.deinit(gpa);

    try expectEqual(walked_once.paths.items.len, walked_twice.paths.items.len);

    for (walked_once.paths.items, walked_twice.paths.items) |left, right| {
        try expectEqualStrings(left, right);
    }
}

test "a walk allocates nothing once its tables are reserved" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary);
    const config: std.testing.FailingAllocator.Config = .{ .fail_index = std.math.maxInt(u32) };
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, config);
    const gpa = failing.allocator();
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    try walk.run(io, root.slice(), &options_plain);

    const expected = walk.count();
    const allocations = failing.allocations;

    try walk.run(io, root.slice(), &options_plain);

    walk.sort();

    try expectEqual(expected, walk.count());
    try expectEqual(allocations, failing.allocations);
}

test "a recorded path is walked and a sorted dedup drops the repeats" {
    const gpa = std.testing.allocator;
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const long: [path_platform.path_bytes_max + 1]u8 = @splat('a');

    try walk.record("/tmp/b.rs");
    try walk.record("/tmp/a.rs");
    try walk.record("/tmp/b.rs");
    try expectError(error.PathEmpty, walk.record(""));
    try expectError(error.PathTooLong, walk.record(&long));
    try expectEqual(3, walk.count());

    walk.sort();
    walk.dedup();

    try expectEqual(2, walk.count());
    try expectEqualStrings("/tmp/a.rs", walk.path_of(0));
    try expectEqualStrings("/tmp/b.rs", walk.path_of(1));

    walk.dedup();

    try expectEqual(2, walk.count());
}

test "a file named under two spellings is kept once" {
    try dedup_expect(&.{ .expected = &.{"src/a.py"}, .held = &.{ "src/a.py", "./src/a.py" } });
    try dedup_expect(&.{ .expected = &.{"./src/a.py"}, .held = &.{ "./src/a.py", "./src/a.py" } });

    try dedup_expect(&.{
        .expected = &.{ "./b.py", "src/a.py" },
        .held = &.{ "./b.py", "./src/a.py", "src/a.py" },
    });

    try dedup_expect(&.{
        .expected = &.{"src/a.py"},
        .held = &.{ "src/a.py", "src//a.py", "src/./a.py" },
    });

    try dedup_expect(&.{ .expected = &.{"src/a.py"}, .held = &.{ ".//./src/a.py", "src/a.py" } });
    try dedup_expect(&.{ .expected = &.{"src/a.py"}, .held = &.{ "src/../src/a.py", "src/a.py" } });

    try dedup_expect(&.{
        .expected = &.{"x/../src/a.py"},
        .held = &.{ "x/../src/a.py", "src/../src/a.py" },
    });

    const io = std.testing.io;
    var buffer: [path_platform.path_bytes_max]u8 = undefined;
    const working = path.working_directory(io, &buffer).?;
    var absolute_bytes: [path_platform.path_bytes_max]u8 = undefined;
    const absolute = try std.mem.print(&absolute_bytes, "{s}/src/a.py", .{working});

    try dedup_expect(&.{ .expected = &.{"src/a.py"}, .held = &.{ absolute, "src/a.py" } });

    var climbed_bytes: [path_platform.path_bytes_max]u8 = undefined;
    const parts = .{path.file_name(working)};
    const climbed = try std.mem.print(&climbed_bytes, "../{s}/src/a.py", parts);

    try dedup_expect(&.{
        .expected = &.{"./src/a.py"},
        .held = &.{ absolute, climbed, "./src/a.py" },
    });

    try dedup_expect(&.{
        .expected = &.{"/x/a.py"},
        .held = &.{ "/x/a.py", "/x//a.py", "/x/y/../a.py" },
    });

    const doubled: []const []const u8 = switch (path.platform_native) {
        .posix => &.{"/x/a.py"},
        .windows => &.{ "//x/a.py", "/x/a.py" },
    };

    try dedup_expect(&.{ .expected = doubled, .held = &.{ "/x/a.py", "//x/a.py" } });
}

test "a dedup keeps files whose names only look alike" {
    const names = [_][]const u8{
        "-",
        "../src/a.py",
        "./-",
        "/src/a.py",
        "a.py",
        "src/A.py",
        "src/a.py",
        "src/a.pyi",
        "src/a/a.py",
    };

    const gpa = std.testing.allocator;
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    for (&names) |name| try walk.record(name);

    walk.sort();
    walk.dedup();

    try expectEqual(names.len, walk.count());
}

test "a dedup resolves a parent step that crosses a symbolic link" {
    if (builtin.target.os.tag == .windows) return;

    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try root_of(&temporary);

    try temporary.dir.createDirPath(io, "deep/er");
    try write_test(&temporary, "a.py");
    try write_test(&temporary, "deep/a.py");
    try temporary.dir.symLink(io, "deep/er", "link", .{ .is_directory = true });

    var bytes: [4][path_platform.path_bytes_max]u8 = undefined;
    const names = [_][]const u8{ "a.py", "deep/../a.py", "link/../a.py", "deep/a.py" };
    var held: [4][]const u8 = undefined;

    for (&names, &held, &bytes) |name, *slot, *target| {
        slot.* = try std.mem.print(target, "{s}/{s}", .{ root.slice(), name });
    }

    try dedup_expect(&.{ .expected = &.{ held[0], held[3], held[2] }, .held = &held });
    try dedup_expect(&.{ .expected = held[0..1], .held = held[0..2] });
    try dedup_expect(&.{ .expected = &.{ held[0], held[2] }, .held = &.{ held[2], held[0] } });
}

test "a full walk refuses another record" {
    const gpa = std.testing.allocator;
    var capacity = capacity_test;

    capacity.entry_count_max = 1;

    var walk = try FileWalk.init(gpa, capacity);
    defer walk.deinit(gpa);

    try walk.record("/tmp/a.rs");
    try expectError(error.EntriesExhausted, walk.record("/tmp/b.rs"));
    try expectEqual(1, walk.count());
}

test "the default skip list is sorted and names no product" {
    var found_git = false;
    var found_modules = false;
    var found_zig_cache = false;
    var found_zig_package = false;

    for (skipped_default[1..], skipped_default[0 .. skipped_default.len - 1]) |held, before| {
        try expect(!std.mem.lessThan(u8, held, before));
    }

    for (skipped_default) |held| {
        if (std.mem.eql(u8, held, ".git")) found_git = true;
        if (std.mem.eql(u8, held, ".zig-cache")) found_zig_cache = true;
        if (std.mem.eql(u8, held, "node_modules")) found_modules = true;
        if (std.mem.eql(u8, held, "zig-pkg")) found_zig_package = true;
    }

    try expect(found_git);
    try expect(found_modules);
    try expect(found_zig_cache);
    try expect(found_zig_package);
}

test "the default skip list skips zig cache and package directories" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try write_test(&temporary, "src/main.zig");
    try write_test(&temporary, ".zig-cache/o/abc/dependencies.zig");
    try write_test(&temporary, "zig-cache/old.zig");
    try write_test(&temporary, "zig-out/gen.zig");
    try write_test(&temporary, "zig-pkg/dep-1.0.0/x.zig");

    const root = try root_of(&temporary);
    const gpa = std.testing.allocator;
    var walk = try FileWalk.init(gpa, capacity_test);
    defer walk.deinit(gpa);

    const options_default: Options = .{
        .excludes = null,
        .ignores = null,
        .skipped = &FileWalk.skipped_default,
    };

    const io = std.testing.io;

    try walk.run(io, root.slice(), &options_default);
    try expectEqual(1, walk.count());
    try expectEqualStrings("main.zig", path.file_name(walk.path_of(0)));

    const options_unskipped: Options = .{
        .excludes = null,
        .ignores = null,
        .skipped = &.{},
    };

    try walk.run(io, root.slice(), &options_unskipped);
    try expectEqual(5, walk.count());
}

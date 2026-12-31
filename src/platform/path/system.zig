const std = @import("std");
const builtin = @import("builtin");
const assert = std.debug.assert;
const bounded = @import("../../stdx.zig").bounded;
const log = @import("../../stdx.zig").log;
const path_platform = @import("platform.zig");
const stat_of = @import("stat.zig").stat_of;
const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;

pub const Rename = struct {
    source: []const u8,
    target: []const u8,
};

pub const SystemError = error{
    AccessDenied,
    FileNotFound,
    IsDirectory,
    NameTooLong,
    NotDirectory,
    PathNotFound,
    PermissionDenied,
    SymlinkLoop,
    Unexpected,
};

pub const Write = struct {
    content: []const u8,
    path: []const u8,
};

pub const ReadError = error{Overflow} || SystemError;
const ComponentIterator = std.Io.Dir.path.NativeComponentIterator;

const Held = struct {
    bytes: [path_bytes_max]u8,
    length: u32,

    fn slice(held: *const Held) []const u8 {
        return held.bytes[0..held.length];
    }
};

const native = path_platform.PathType(path_platform.platform_native);
const path_bytes_max = path_platform.path_bytes_max;
const access_denied_windows = "Access is denied. (os error 5)";
const path_missing_windows = "The system cannot find the path specified. (os error 3)";
const symlink_windows = "The name of the file cannot be resolved by the system. (os error 1921)";

const missing_parent_error: SystemError = if (builtin.target.os.tag == .windows)
    error.PathNotFound
else
    error.FileNotFound;

pub fn create(io: std.Io, bytes: []const u8) SystemError!std.Io.File {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    return std.Io.Dir.cwd().createFile(io, held, .{ .truncate = true }) catch |err|
        located(io, held, err);
}

pub fn create_directories(io: std.Io, bytes: []const u8) SystemError!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    var components = std.Io.Dir.path.componentIterator(held);

    const deepest = components.last() orelse {
        const root = components.root() orelse return error.FileNotFound;

        return root_directory_ensure(io, root);
    };

    const existing = try ancestor_directory_find(io, &components, deepest);
    const missing_first = if (existing) components.next() else components.first();

    if (missing_first) |start| try directory_chain_create(io, &components, start);

    assert(is_directory(io, deepest.path));
}

pub fn is_directory(io: std.Io, bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    return kind_of(io, bytes) == .directory;
}

pub fn is_file(io: std.Io, bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    return kind_of(io, bytes) == .file;
}

pub fn open(io: std.Io, bytes: []const u8) SystemError!std.Io.File {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    return std.Io.Dir.cwd().openFile(io, held, .{ .mode = .read_only }) catch |err|
        located(io, held, err);
}

pub fn read_into(io: std.Io, target: *bounded.Buffer, bytes: []const u8) ReadError!void {
    assert(target.empty());
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    const body = std.Io.Dir.cwd().readFile(io, held, target.bytes) catch |err| {
        return located(io, held, err);
    };

    if (body.len == target.bytes.len) return error.Overflow;

    target.length = @intCast(body.len);

    assert(target.count() < target.capacity());
}

pub fn real_path(
    io: std.Io,
    bytes: []const u8,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(bytes.len > 0);

    const length = std.Io.Dir.cwd().realPathFile(io, bytes, buffer) catch |err| switch (err) {
        error.AccessDenied,
        error.BadPathName,
        error.FileNotFound,
        error.NameTooLong,
        error.NotDir,
        error.OperationUnsupported,
        error.PermissionDenied,
        error.SymLinkLoop,
        => return null,
        else => |other| {
            log.line("path '{s}' could not be resolved: {s}", .{ bytes, @errorName(other) });

            return null;
        },
    };

    if (length == 0) return null;

    assert(length <= buffer.len);

    return buffer[0..length];
}

pub fn remove(io: std.Io, bytes: []const u8) SystemError!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    std.Io.Dir.cwd().deleteFile(io, held) catch |err| return system_error_of(err);
}

pub fn remove_directory(io: std.Io, bytes: []const u8) SystemError!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    std.Io.Dir.cwd().deleteDir(io, held) catch |err| return system_error_of(err);
}

pub fn remove_tree(io: std.Io, bytes: []const u8) SystemError!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return error.NameTooLong;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    if (stat_of(io, held) == null) return error.FileNotFound;

    std.Io.Dir.cwd().deleteTree(io, held) catch |err| return system_error_of(err);

    assert(stat_of(io, held) == null);
}

pub fn rename(io: std.Io, moved: *const Rename) SystemError!void {
    assert(moved.source.len <= std.math.maxInt(u32));

    const source = native.path_of(moved.source) orelse return error.NameTooLong;
    const target = native.path_of(moved.target) orelse return error.NameTooLong;
    const cwd = std.Io.Dir.cwd();

    assert(source.len <= path_bytes_max);
    assert(target.len <= path_bytes_max);

    std.Io.Dir.rename(cwd, source, cwd, target, io) catch |err| return system_error_of(err);
}

pub fn error_text(err: SystemError, platform: path_platform.Platform) ?[]const u8 {
    const held: ?[]const u8 = switch (platform) {
        .posix => posix_text(err),
        .windows => windows_text(err),
    };

    if (held) |text| assert(text.len > 0);

    switch (err) {
        error.Unexpected => assert(held == null),
        else => assert(held != null),
    }

    return held;
}

fn posix_text(err: SystemError) ?[]const u8 {
    return switch (err) {
        error.AccessDenied => "Permission denied (os error 13)",
        error.FileNotFound => "No such file or directory (os error 2)",
        error.IsDirectory => "Is a directory (os error 21)",
        error.NameTooLong => "File name too long (os error 36)",
        error.NotDirectory => "Not a directory (os error 20)",
        error.PathNotFound => "No such file or directory (os error 2)",
        error.PermissionDenied => "Operation not permitted (os error 1)",
        error.SymlinkLoop => "Too many levels of symbolic links (os error 40)",
        error.Unexpected => null,
    };
}

fn windows_text(err: SystemError) ?[]const u8 {
    return switch (err) {
        error.AccessDenied, error.IsDirectory, error.PermissionDenied => access_denied_windows,
        error.FileNotFound => "The system cannot find the file specified. (os error 2)",
        error.NameTooLong => "The filename or extension is too long. (os error 206)",
        error.NotDirectory, error.PathNotFound => path_missing_windows,
        error.SymlinkLoop => symlink_windows,
        error.Unexpected => null,
    };
}

pub fn system_error_of(err: anyerror) SystemError {
    return switch (err) {
        error.AccessDenied => error.AccessDenied,
        error.FileNotFound => error.FileNotFound,
        error.IsDir, error.IsDirectory => error.IsDirectory,
        error.NameTooLong => error.NameTooLong,
        error.NotDir, error.NotDirectory => error.NotDirectory,
        error.PathNotFound => error.PathNotFound,
        error.PermissionDenied => error.PermissionDenied,
        error.SymLinkLoop, error.SymlinkLoop => error.SymlinkLoop,
        else => error.Unexpected,
    };
}

pub fn working_directory(io: std.Io, buffer: *[path_bytes_max]u8) ?[]const u8 {
    const length = std.process.currentPath(io, buffer) catch |err| {
        log.line("working directory could not be read: {s}", .{@errorName(err)});

        return null;
    };

    assert(length > 0);
    assert(length <= buffer.len);

    return buffer[0..length];
}

pub fn write(io: std.Io, written: *const Write) SystemError!void {
    assert(written.path.len <= path_bytes_max);

    const file = try create(io, written.path);
    defer file.close(io);

    file.writeStreamingAll(io, written.content) catch |err| return system_error_of(err);
}

fn ancestor_directory_find(
    io: std.Io,
    components: *ComponentIterator,
    deepest: ComponentIterator.Component,
) SystemError!bool {
    assert(deepest.path.len > 0);
    assert(deepest.path.len <= path_bytes_max);

    const cwd = std.Io.Dir.cwd();
    var current: ?ComponentIterator.Component = deepest;

    for (0..deepest.path.len + 1) |_| {
        const component = current orelse return false;

        const held_stat = cwd.statFile(
            io,
            component.path,
            .{ .follow_symlinks = true },
        ) catch |err| switch (err) {
            error.FileNotFound => {
                current = components.previous();

                continue;
            },
            else => return system_error_of(err),
        };

        if (held_stat.kind != .directory) return error.NotDirectory;
        return true;
    }

    unreachable;
}

fn directory_chain_create(
    io: std.Io,
    components: *ComponentIterator,
    start: ComponentIterator.Component,
) SystemError!void {
    assert(start.path.len > 0);
    assert(components.path.len <= path_bytes_max);

    const cwd = std.Io.Dir.cwd();
    var current: ?ComponentIterator.Component = start;

    for (0..components.path.len + 1) |_| {
        const component = current orelse return;

        cwd.createDir(io, component.path, .default_dir) catch |err| switch (err) {
            error.PathAlreadyExists => try existing_directory_verify(io, component.path),
            else => return system_error_of(err),
        };

        current = components.next();
    }

    unreachable;
}

fn existing_directory_verify(io: std.Io, held: []const u8) SystemError!void {
    assert(held.len > 0);
    assert(held.len <= path_bytes_max);

    const held_stat = std.Io.Dir.cwd().statFile(
        io,
        held,
        .{ .follow_symlinks = true },
    ) catch |err| switch (err) {
        error.FileNotFound => return error.NotDirectory,
        else => return system_error_of(err),
    };

    if (held_stat.kind != .directory) return error.NotDirectory;
}

fn root_directory_ensure(io: std.Io, root: []const u8) SystemError!void {
    assert(root.len > 0);
    assert(root.len <= path_bytes_max);

    const held_stat = std.Io.Dir.cwd().statFile(
        io,
        root,
        .{ .follow_symlinks = true },
    ) catch |err| return system_error_of(err);

    if (held_stat.kind != .directory) return error.NotDirectory;
}

fn kind_of(io: std.Io, bytes: []const u8) ?std.Io.File.Kind {
    assert(bytes.len <= std.math.maxInt(u32));

    const held = native.path_of(bytes) orelse return null;

    assert(held.len == bytes.len);
    assert(held.len <= path_bytes_max);

    const held_stat = std.Io.Dir.cwd().statFile(
        io,
        held,
        .{ .follow_symlinks = true },
    ) catch |err| switch (err) {
        error.AccessDenied,
        error.BadPathName,
        error.FileNotFound,
        error.IsDir,
        error.NameTooLong,
        error.NotDir,
        error.PermissionDenied,
        error.Streaming,
        error.SymLinkLoop,
        => return null,
        else => |other| {
            log.line("path '{s}' could not be statted: {s}", .{ held, @errorName(other) });

            return null;
        },
    };

    return held_stat.kind;
}

fn located(io: std.Io, held: []const u8, err: anyerror) SystemError {
    assert(held.len <= path_bytes_max);

    const classified = system_error_of(err);

    switch (classified) {
        error.FileNotFound => {},
        error.AccessDenied,
        error.IsDirectory,
        error.NameTooLong,
        error.NotDirectory,
        error.PathNotFound,
        error.PermissionDenied,
        error.SymlinkLoop,
        error.Unexpected,
        => return classified,
    }

    if (builtin.target.os.tag != .windows) return classified;

    const parent = std.Io.Dir.path.dirname(held) orelse return classified;
    if (is_directory(io, parent)) return classified;
    return error.PathNotFound;
}

fn is_project_root(io: std.Io, bytes: []const u8, markers: []const []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(markers.len <= std.math.maxInt(u32));

    var scratch: [path_bytes_max]u8 = undefined;

    for (markers) |marker| {
        assert(marker.len > 0);

        const parts: path_platform.Join = .{ .base = bytes, .relative = marker };

        const length = native.join(&scratch, &parts) catch |err| switch (err) {
            error.Overflow => continue,
        };

        if (stat_of(io, scratch[0..length]) != null) return true;
    }

    return false;
}

fn held_joined(parts: *const path_platform.Join) !Held {
    assert(parts.base.len <= std.math.maxInt(u32));
    assert(parts.relative.len <= std.math.maxInt(u32));

    var held: Held = .{ .bytes = undefined, .length = 0 };

    held.length = try native.join(&held.bytes, &parts.*);

    return held;
}

fn root_scratch(buffer: []u8, temporary: *const std.testing.TmpDir) ![]const u8 {
    assert(buffer.len <= std.math.maxInt(u32));

    return std.mem.print(buffer, ".zig-cache/tmp/{s}", .{&temporary.sub_path});
}

test open {
    const io = std.testing.io;
    const file = try open(io, "build.zig");
    defer file.close(io);

    var buffer: [16]u8 = undefined;
    var reader = file.reader(io, &.{});
    const length = try reader.interface.readSliceShort(&buffer);

    try expect(length > 0);
    try std.testing.expectError(error.FileNotFound, open(io, "src/missing.zig"));
}

test "the filesystem entry points round trip" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = try root_scratch(&root_buffer, &temporary);
    const source = try held_joined(&.{ .base = root, .relative = "one.rs" });

    try std.testing.expectError(error.FileNotFound, open(io, source.slice()));
    try expect(stat_of(io, source.slice()) == null);
    try expect(is_directory(io, root));
    try expect(!is_file(io, root));

    const created = try create(io, source.slice());

    try created.writeStreamingAll(io, "fn helper() {}\n");
    created.close(io);

    var body_buffer: [64]u8 = undefined;
    const body = try std.Io.Dir.cwd().readFile(io, source.slice(), &body_buffer);

    try expectEqualStrings("fn helper() {}\n", body);

    const facts = stat_of(io, source.slice()) orelse return error.TestUnexpectedResult;

    try std.testing.expectEqual(15, facts.size);
    try expect(facts.seconds > 1_600_000_000);
    try expect(is_file(io, source.slice()));

    const target = try held_joined(&.{ .base = root, .relative = "two.rs" });

    try rename(io, &.{ .source = source.slice(), .target = target.slice() });
    try std.testing.expectError(error.FileNotFound, open(io, source.slice()));

    const opened = try open(io, target.slice());

    opened.close(io);
    try remove(io, target.slice());
    try std.testing.expectError(error.FileNotFound, open(io, target.slice()));

    const removed_again = remove(io, target.slice());

    try std.testing.expectError(error.FileNotFound, removed_again);
    try remove_directory(io, root);
    try expect(!is_directory(io, root));
}

test "a path past the short windows limit round trips" {
    const io = std.testing.io;
    const segment_bytes = 32;
    const name: [segment_bytes - 1]u8 = @splat('a');
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    var held = try held_joined(&.{
        .base = try root_scratch(&root_buffer, &temporary),
        .relative = "",
    });

    for (0..path_bytes_max) |_| {
        if (held.length + segment_bytes + 4 >= 320) break;

        held = try held_joined(&.{ .base = held.slice(), .relative = &name });
    }

    try create_directories(io, held.slice());

    const file_path = try held_joined(&.{ .base = held.slice(), .relative = "one.rs" });

    try expect(file_path.length > 260);

    const created = try create(io, file_path.slice());

    try created.writeStreamingAll(io, "fn helper() {}\n");
    created.close(io);

    const facts = stat_of(io, file_path.slice()) orelse return error.TestUnexpectedResult;

    try std.testing.expectEqual(15, facts.size);

    const opened = try open(io, file_path.slice());

    opened.close(io);
    try remove(io, file_path.slice());
}

test "a path that does not fit is refused rather than truncated" {
    const io = std.testing.io;
    const overlong: [path_bytes_max + 1]u8 = @splat('a');

    try expect(native.path_of(&overlong) == null);
    try std.testing.expectError(error.NameTooLong, open(io, &overlong));
    try std.testing.expectError(error.NameTooLong, create(io, &overlong));
    try expect(stat_of(io, &overlong) == null);

    const removed = remove(io, &overlong);

    try std.testing.expectError(error.NameTooLong, removed);
    try expect(!is_file(io, &overlong));
}

test "a written file reads back and a project root is told by its markers" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const bytes = try held_joined(&.{
        .base = try root_scratch(&root_buffer, &temporary),
        .relative = "root",
    });

    const nested = try held_joined(&.{ .base = bytes.slice(), .relative = "nested/deeper" });
    const file = try held_joined(&.{ .base = nested.slice(), .relative = "held.txt" });
    const missing = try held_joined(&.{ .base = bytes.slice(), .relative = "missing/held.txt" });

    try create_directories(io, nested.slice());
    try expect(is_directory(io, nested.slice()));
    try write(io, &.{ .content = "held", .path = file.slice() });

    var body_buffer: [16]u8 = undefined;
    const body = try std.Io.Dir.cwd().readFile(io, file.slice(), &body_buffer);

    try expectEqualStrings("held", body);

    const written = write(io, &.{ .content = "held", .path = missing.slice() });

    try std.testing.expectError(missing_parent_error, written);
    try expect(is_project_root(io, nested.slice(), &.{"held.txt"}));
    try expect(is_project_root(io, bytes.slice(), &.{ "nested", "held.txt" }));
    try expect(!is_project_root(io, bytes.slice(), &.{"held.txt"}));
    try expect(!is_project_root(io, bytes.slice(), &.{}));
}

test "a system error names the error a file operation failed with" {
    try std.testing.expectEqual(error.AccessDenied, system_error_of(error.AccessDenied));
    try std.testing.expectEqual(error.FileNotFound, system_error_of(error.FileNotFound));
    try std.testing.expectEqual(error.IsDirectory, system_error_of(error.IsDir));
    try std.testing.expectEqual(error.Unexpected, system_error_of(error.Unexpected));

    const opened = open(std.testing.io, "a/path/that/is/not/there.toml");

    try std.testing.expectError(missing_parent_error, opened);
}

test "a system error classifies its own members to themselves" {
    const members = [_]SystemError{
        error.AccessDenied,
        error.FileNotFound,
        error.IsDirectory,
        error.NameTooLong,
        error.NotDirectory,
        error.PathNotFound,
        error.PermissionDenied,
        error.SymlinkLoop,
        error.Unexpected,
    };

    for (members) |member| {
        try std.testing.expectEqual(member, system_error_of(member));
        try std.testing.expectEqual(member, system_error_of(system_error_of(member)));
    }

    try std.testing.expectEqual(error.NotDirectory, system_error_of(error.NotDir));
    try std.testing.expectEqual(error.SymlinkLoop, system_error_of(error.SymLinkLoop));
    try std.testing.expectEqual(error.Unexpected, system_error_of(error.NoSpaceLeft));
}

test "a missing file is not found and a missing directory above it names the path on windows" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = try root_scratch(&root_buffer, &temporary);
    const absent = try held_joined(&.{ .base = root, .relative = "absent.toml" });
    const nested = try held_joined(&.{ .base = root, .relative = "gone/absent.toml" });

    try std.testing.expectError(error.FileNotFound, open(std.testing.io, absent.slice()));

    const written = write(std.testing.io, &.{ .content = "x", .path = nested.slice() });

    try std.testing.expectError(missing_parent_error, written);
}

test "a file read into a buffer that cannot hold it is refused" {
    var small = try bounded.Buffer.init(std.testing.allocator, 8);
    defer small.deinit(std.testing.allocator);

    try std.testing.expectError(error.Overflow, read_into(std.testing.io, &small, "build.zig"));
    try expect(small.empty());

    const missing = read_into(std.testing.io, &small, "/nonexistent/scylla");

    try std.testing.expectError(missing_parent_error, missing);
}

test "a system error reads as the io error rust prints on each platform" {
    const denied = "Permission denied (os error 13)";
    const missing = "No such file or directory (os error 2)";

    try expectEqualStrings(denied, error_text(error.AccessDenied, .posix).?);
    try expectEqualStrings(missing, error_text(error.FileNotFound, .posix).?);
    try expectEqualStrings(missing, error_text(error.PathNotFound, .posix).?);
    try expectEqualStrings("Is a directory (os error 21)", error_text(error.IsDirectory, .posix).?);
    try expectEqualStrings(access_denied_windows, error_text(error.AccessDenied, .windows).?);
    try expectEqualStrings(path_missing_windows, error_text(error.PathNotFound, .windows).?);
    try expect(error_text(error.Unexpected, .posix) == null);
    try expect(error_text(error.Unexpected, .windows) == null);

    const failure = if (open(std.testing.io, "a/path/that/is/not/there.toml")) |file| {
        file.close(std.testing.io);

        return error.TestUnexpectedResult;
    } else |err| err;

    try expect(error_text(failure, path_platform.platform_native) != null);
}

test "a removed tree takes its files and directories and a missing root is not found" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = try held_joined(&.{
        .base = try root_scratch(&root_buffer, &temporary),
        .relative = "tree",
    });

    const nested = try held_joined(&.{ .base = root.slice(), .relative = "a/b" });
    const file = try held_joined(&.{ .base = nested.slice(), .relative = "held.txt" });

    try create_directories(io, nested.slice());
    try write(io, &.{ .content = "held", .path = file.slice() });
    try remove_tree(io, root.slice());
    try expect(!is_directory(io, root.slice()));
    try expect(stat_of(io, file.slice()) == null);
    try std.testing.expectError(error.FileNotFound, remove_tree(io, root.slice()));

    const overlong: [path_bytes_max + 1]u8 = @splat('a');

    try std.testing.expectError(error.NameTooLong, remove_tree(io, &overlong));
}

test "creating directories is idempotent and handles repeated and trailing separators" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    var slashed_buffer: [path_bytes_max]u8 = undefined;
    const root = try root_scratch(&root_buffer, &temporary);
    const slashed = try std.mem.print(&slashed_buffer, "{s}/alpha//beta/gamma/", .{root});
    const clean = try held_joined(&.{ .base = root, .relative = "alpha/beta/gamma" });

    try create_directories(io, slashed);
    try expect(is_directory(io, clean.slice()));
    try create_directories(io, clean.slice());
    try create_directories(io, slashed);

    const blocking_file = try held_joined(&.{ .base = root, .relative = "file.txt" });
    const under_file = try held_joined(&.{ .base = blocking_file.slice(), .relative = "child" });

    try write(io, &.{ .content = "x", .path = blocking_file.slice() });
    try std.testing.expectError(error.NotDirectory, create_directories(io, blocking_file.slice()));
    try std.testing.expectError(error.NotDirectory, create_directories(io, under_file.slice()));
    try std.testing.expectError(error.FileNotFound, create_directories(io, ""));
}

test "creating a directory under a virtual filesystem fails without spinning" {
    if (builtin.target.os.tag != .linux) return;

    const io = std.testing.io;

    try create_directories(io, "/");
    try create_directories(io, "/proc");
    try std.testing.expectError(
        error.FileNotFound,
        create_directories(io, "/proc/nonexistent-scylla-test-dir"),
    );
    try std.testing.expectError(
        error.FileNotFound,
        create_directories(io, "/proc/nonexistent-scylla-test-dir/1"),
    );

    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = try root_scratch(&root_buffer, &temporary);
    const real = try held_joined(&.{ .base = root, .relative = "real" });
    const link_dir = try held_joined(&.{ .base = root, .relative = "link_dir" });
    const link_child = try held_joined(&.{ .base = link_dir.slice(), .relative = "sub" });
    const dangling = try held_joined(&.{ .base = root, .relative = "dangling" });

    try create_directories(io, real.slice());
    try std.Io.Dir.cwd().symLink(io, "real", link_dir.slice(), .{ .is_directory = true });
    try create_directories(io, link_child.slice());
    try expect(is_directory(io, link_child.slice()));

    try std.Io.Dir.cwd().symLink(
        io,
        "missing-target",
        dangling.slice(),
        .{ .is_directory = false },
    );

    try std.testing.expectError(error.NotDirectory, create_directories(io, dangling.slice()));

    const dangling_child = try held_joined(&.{ .base = dangling.slice(), .relative = "sub" });

    try std.testing.expectError(error.NotDirectory, create_directories(io, dangling_child.slice()));
}

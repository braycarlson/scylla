const std = @import("std");
const assert = std.debug.assert;
pub const path_bytes_max: u32 = 4_096;

pub fn file_read(
    io: std.Io,
    path: []const u8,
    buffer: []u8,
) ?[]const u8 {
    assert(path.len > 0);
    assert(buffer.len > 0);

    return std.Io.Dir.cwd().readFile(io, path, buffer) catch |err| switch (err) {
        error.AccessDenied,
        error.AntivirusInterference,
        error.BadPathName,
        error.Canceled,
        error.ConnectionResetByPeer,
        error.DeviceBusy,
        error.FileBusy,
        error.FileLocksUnsupported,
        error.FileNotFound,
        error.FileTooBig,
        error.InputOutput,
        error.IsDir,
        error.LockViolation,
        error.NameTooLong,
        error.NetworkNotFound,
        error.NoDevice,
        error.NoSpaceLeft,
        error.NotDir,
        error.NotOpenForReading,
        error.PathAlreadyExists,
        error.PermissionDenied,
        error.PipeBusy,
        error.ProcessFdQuotaExceeded,
        error.ReadOnlyFileSystem,
        error.SocketUnconnected,
        error.SymLinkLoop,
        error.SystemFdQuotaExceeded,
        error.SystemResources,
        error.Unexpected,
        error.WouldBlock,
        => null,
    };
}

pub fn path_absolute(
    io: std.Io,
    path: []const u8,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(path.len > 0);
    assert(buffer.len == path_bytes_max);

    var directory_buffer: [path_bytes_max]u8 = undefined;
    var resolve_buffer: [path_bytes_max * 4]u8 = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&resolve_buffer);

    const directory_length = std.process.currentPath(io, &directory_buffer) catch |err| {
        switch (err) {
            error.Canceled,
            error.CurrentDirUnlinked,
            error.NameTooLong,
            error.PathExceedsLimit,
            error.Unexpected,
            => return null,
        }
    };

    const directory = directory_buffer[0..directory_length];
    const paths = [_][]const u8{ directory, path };

    const resolved = std.Io.Dir.path.resolveAlloc(fixed.allocator(), &paths) catch |err| {
        switch (err) {
            error.OutOfMemory => return null,
        }
    };

    if (resolved.len > buffer.len) return null;

    assert(std.Io.Dir.path.isAbsolute(resolved));

    @memcpy(buffer[0..resolved.len], resolved);

    return buffer[0..resolved.len];
}

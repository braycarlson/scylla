const std = @import("std");
const assert = std.debug.assert;
const bounded = @import("../../stdx.zig").bounded;
const path = @import("../path.zig");
const Text = @import("git_config.zig").Text;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const GitRepository = @This();

common: Text,
directory: Text,
linked: bool,
worktree: []const u8,

const Named = struct {
    base: []const u8,
    name: []const u8,
};

const branch_prefix = "refs/heads/";
const git_entry = ".git";
const gitdir_prefix = "gitdir:";
const pointer_bytes_max: u32 = 1 << 12;
const reference_prefix = "ref:";
const whitespace = " \t\r\n";

pub fn read(repository: *GitRepository, io: std.Io, worktree: []const u8) bool {
    assert(worktree.len > 0);

    repository.common = .empty;
    repository.directory = .empty;
    repository.linked = false;
    repository.worktree = worktree;

    named_push(&repository.directory, &.{ .base = worktree, .name = git_entry });

    const entry = repository.directory.slice();
    if (entry.len == 0) return false;

    if (!path.is_directory(io, entry)) {
        if (!repository.link_follow(io)) return false;
    }

    repository.common_read(io);

    return repository.common.slice().len > 0 and repository.directory.slice().len > 0;
}

pub fn branch(repository: *const GitRepository, io: std.Io, out: *Text) ?[]const u8 {
    assert(repository.directory.slice().len > 0);
    assert(out.slice().len == 0);

    var head: Text = .empty;
    var storage: [pointer_bytes_max]u8 = undefined;

    named_push(&head, &.{ .base = repository.directory.slice(), .name = "HEAD" });

    const text = pointer_read(io, head.slice(), &storage) orelse return null;
    if (!std.mem.startsWith(u8, text, reference_prefix)) return null;

    const reference = std.mem.trimStart(u8, text[reference_prefix.len..], whitespace);
    if (!std.mem.startsWith(u8, reference, branch_prefix)) return null;

    out.append(reference[branch_prefix.len..]);

    return out.slice();
}

pub fn named_push(out: *Text, named: *const Named) void {
    assert(named.base.len > 0);
    assert(named.name.len > 0);

    out.append(named.base);

    if (!path.is_separator(named.base[named.base.len - 1])) out.push('/');

    out.append(named.name);
}

fn common_read(repository: *GitRepository, io: std.Io) void {
    assert(repository.common.length == 0);
    assert(repository.directory.length > 0);

    const directory = repository.directory.slice();
    if (directory.len == 0) return;

    var pointer: Text = .empty;
    var storage: [pointer_bytes_max]u8 = undefined;

    named_push(&pointer, &.{ .base = directory, .name = "commondir" });

    const held = pointer_read(io, pointer.slice(), &storage) orelse "";

    if (held.len == 0) {
        repository.common.append(directory);

        return;
    }

    if (path.is_rooted(held)) {
        repository.common.append(held);

        return;
    }

    named_push(&repository.common, &.{ .base = directory, .name = held });
}

fn link_follow(repository: *GitRepository, io: std.Io) bool {
    assert(!repository.linked);
    assert(repository.directory.length > 0);

    var storage: [pointer_bytes_max]u8 = undefined;
    const text = pointer_read(io, repository.directory.slice(), &storage) orelse return false;
    if (!std.mem.startsWith(u8, text, gitdir_prefix)) return false;

    const held = std.mem.trimStart(u8, text[gitdir_prefix.len..], whitespace);
    if (held.len == 0) return false;

    repository.directory.clear();
    repository.linked = true;

    if (path.is_rooted(held)) {
        repository.directory.append(held);
    } else {
        named_push(&repository.directory, &.{ .base = repository.worktree, .name = held });
    }

    return true;
}

fn pointer_read(
    io: std.Io,
    name: []const u8,
    storage: *[pointer_bytes_max]u8,
) ?[]const u8 {
    if (name.len == 0) return null;

    var buffer: bounded.Buffer = .init_storage(storage);

    path.system.read_into(io, &buffer, name) catch |err| switch (err) {
        error.AccessDenied,
        error.FileNotFound,
        error.IsDirectory,
        error.NameTooLong,
        error.NotDirectory,
        error.Overflow,
        error.PathNotFound,
        error.PermissionDenied,
        error.SymlinkLoop,
        error.Unexpected,
        => return null,
    };

    assert(buffer.count() < pointer_bytes_max);

    return std.mem.trimEnd(u8, buffer.const_slice(), whitespace);
}

fn expect_branch(io: std.Io, repository: *const GitRepository, expected: ?[]const u8) !void {
    var held: Text = .empty;
    const found = repository.branch(io, &held);

    if (expected) |name| {
        assert(name.len > 0);

        try expectEqualStrings(name, found orelse return error.TestUnexpectedResult);

        return;
    }

    try expectEqual(null, found);
}

test "a git directory is its own common directory and names its branch" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path.platform.path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];
    var repository: GitRepository = undefined;

    try expect(!repository.read(io, root));
    try temporary.dir.createDirPath(io, ".git");
    try expect(repository.read(io, root));
    try expect(!repository.linked);

    const branch_none: ?[]const u8 = null;

    try expectEqualStrings(repository.directory.slice(), repository.common.slice());
    try expect(std.mem.endsWith(u8, repository.common.slice(), "/.git"));
    try expect_branch(io, &repository, branch_none);

    const heads = [_]struct { []const u8, ?[]const u8 }{
        .{ "ref: refs/heads/main\n", "main" },
        .{ "ref:   refs/heads/feature/x  \r\n", "feature/x" },
        .{ "ref: refs/tags/v1\n", null },
        .{ "0123456789012345678901234567890123456789\n", null },
        .{ "", null },
    };

    for (heads) |head| {
        try temporary.dir.writeFile(io, .{ .sub_path = ".git/HEAD", .data = head[0] });
        try expect_branch(io, &repository, head[1]);
    }
}

test "a linked worktree has its own git directory and shares the common one" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path.platform.path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];

    try temporary.dir.createDirPath(io, "repo/.git/worktrees/wt");
    try temporary.dir.createDirPath(io, "wt");

    const files = [_][2][]const u8{
        .{ "repo/.git/worktrees/wt/HEAD", "ref: refs/heads/side\n" },
        .{ "repo/.git/worktrees/wt/commondir", "../..\n" },
        .{ "wt/.git", "gitdir: ../repo/.git/worktrees/wt\n" },
    };

    for (files) |file| {
        try temporary.dir.writeFile(io, .{ .sub_path = file[0], .data = file[1] });
    }

    var worktree: Text = .empty;

    named_push(&worktree, &.{ .base = root, .name = "wt" });

    var repository: GitRepository = undefined;

    try expect(repository.read(io, worktree.slice()));
    try expect(repository.linked);
    try expect_branch(io, &repository, "side");

    var common_buffer: [path.platform.path_bytes_max]u8 = undefined;
    var shared: Text = .empty;
    var shared_buffer: [path.platform.path_bytes_max]u8 = undefined;

    named_push(&shared, &.{ .base = root, .name = "repo/.git" });

    try expectEqualStrings(
        path.real_path(io, shared.slice(), &shared_buffer).?,
        path.real_path(io, repository.common.slice(), &common_buffer).?,
    );

    try temporary.dir.writeFile(io, .{ .sub_path = "wt/.git", .data = "gitdir:\n" });
    try expect(!repository.read(io, worktree.slice()));
}

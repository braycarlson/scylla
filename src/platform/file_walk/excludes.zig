const std = @import("std");
const assert = std.debug.assert;
const builtin = @import("builtin");
const path = @import("../path.zig");
const path_platform = @import("../path.zig").platform;
const Environment = @import("../config.zig").Environment;
const git_condition = @import("git_condition.zig");
const pattern = @import("pattern.zig");
const GitConfig = @import("git_config.zig");
const GitParameters = @import("git_parameters.zig");
const GitRepository = @import("git_repository.zig");
const expectEqualStrings = std.testing.expectEqualStrings;
const path_bytes_max = path_platform.path_bytes_max;
const Text = GitConfig.Text;

pub const Configured = struct {
    environment: ?Environment = null,
    path: ?[]const u8,
};

pub const Local = union(enum) {
    disabled,
    path: []const u8,
    unset,
};

const Database = struct {
    passwd: []const u8,
    status: []const u8,
};

const Frame = struct {
    config: GitConfig,
    path: Text,
};

const Mode = enum { reading, scanning };

const ProfileDirectoryGet = *const fn (
    token: isize,
    directory: [*]u16,
    size: *u32,
) callconv(.winapi) i32;

const Resolution = struct {
    state: ValueState = .unset,
    value: [path_bytes_max]u8 = undefined,
    value_length: u32 = 0,

    fn assign(resolution: *Resolution, value: []const u8) void {
        assert(value.len <= path_bytes_max);

        if (value.len == 0) {
            resolution.state = .disabled;
            resolution.value_length = 0;

            return;
        }

        @memcpy(resolution.value[0..value.len], value);
        resolution.value_length = @intCast(value.len);
        resolution.state = .set;

        assert(resolution.state == .set);
    }

    fn slice(resolution: *const Resolution) []const u8 {
        assert(resolution.state == .set);
        assert(resolution.value_length > 0);
        assert(resolution.value_length <= resolution.value.len);

        return resolution.value[0..resolution.value_length];
    }
};

const Scope = enum { repository, shared };

const UserLookup = struct {
    entries: []const u8,
    field: u32 = passwd_identifier_field,
    user: []const u8,
};

const ValueState = enum(u8) {
    disabled,
    set,
    unset,
};

const Walk = struct {
    budget: u32,
    database: *const Database,
    depth: u32,
    environment: *const Environment,
    frames: [include_depth_max + 1]Frame,
    home: ?[]const u8,
    io: std.Io,
    mode: Mode,
    remote_count: u32,
    remote_decided: u32,
    remote_decisions: [remote_conditions_max]bool,
    remote_matched: bool,
    remote_pattern: Text,
    remote_pending: bool,
    repository: ?*const GitRepository,
    resolution: Resolution,
    scope: Scope,
    worktree: ?[]const u8,
    worktree_configured: bool,

    fn run(walk: *Walk) void {
        assert(walk.depth == 0);
        assert(walk.remote_decided == 0);

        for (0..remote_conditions_max + 1) |_| {
            walk.pass(.reading);

            if (!walk.remote_pending) return;
            if (walk.remote_decided == remote_conditions_max) return;

            walk.pass(.scanning);
            walk.remote_decisions[walk.remote_decided] = walk.remote_matched;
            walk.remote_decided += 1;
        }

        unreachable;
    }

    fn pass(walk: *Walk, mode: Mode) void {
        assert(walk.depth == 0);
        assert(walk.remote_decided <= remote_conditions_max);

        walk.budget = budget_bytes_max;
        walk.mode = mode;
        walk.remote_count = 0;
        walk.remote_matched = false;
        walk.remote_pending = false;
        walk.resolution = .{};
        walk.scope = .shared;
        walk.worktree_configured = false;

        walk.system_apply();
        walk.global_apply();

        if (walk.repository) |repository| walk.repository_apply(repository);

        walk.parameters_apply();

        assert(walk.depth == 0);
    }

    fn system_apply(walk: *Walk) void {
        assert(walk.depth == 0);
        assert(walk.resolution.state == .unset);

        const nosystem = walk.environment.git_config_nosystem;

        if (nosystem) |held| {
            if (is_true(held)) return;
        }

        walk.file_apply(walk.environment.git_config_system orelse system_config);
    }

    fn global_apply(walk: *Walk) void {
        assert(walk.depth == 0);
        assert(walk.scope == .shared);

        if (walk.environment.git_config_global) |configured| {
            walk.file_apply(configured);

            return;
        }

        var buffer: [path_bytes_max]u8 = undefined;

        if (configuration_of(walk.environment, walk.home, &buffer)) |held| {
            var name: Text = .empty;

            GitRepository.named_push(&name, &.{ .base = held, .name = "git/config" });
            walk.file_apply(name.slice());
        }

        const home = filled(walk.home) orelse return;
        var name: Text = .empty;

        GitRepository.named_push(&name, &.{ .base = home, .name = ".gitconfig" });
        walk.file_apply(name.slice());
    }

    fn repository_apply(walk: *Walk, repository: *const GitRepository) void {
        assert(walk.depth == 0);
        assert(!walk.worktree_configured);

        var shared: Text = .empty;

        GitRepository.named_push(&shared, &.{
            .base = repository.common.slice(),
            .name = "config",
        });

        walk.scope = .repository;
        walk.file_apply(shared.slice());
        walk.scope = .shared;

        if (!walk.worktree_configured) return;

        var private: Text = .empty;

        GitRepository.named_push(&private, &.{
            .base = repository.directory.slice(),
            .name = "config.worktree",
        });

        walk.file_apply(private.slice());
    }

    fn parameters_apply(walk: *Walk) void {
        assert(walk.depth == 0);
        assert(walk.scope == .shared);

        const variables = walk.environment.variables orelse return;
        var parameters: GitParameters = .of(variables);
        const entry_count_max = @as(u64, parameters.count) + parameters.list.len + 1;

        for (0..entry_count_max) |_| {
            const entry = parameters.next() orelse return;

            walk.entry_apply(&entry);
            walk.frames_drain();
        }

        unreachable;
    }

    fn file_apply(walk: *Walk, name: []const u8) void {
        assert(walk.depth == 0);
        assert(name.len <= std.math.maxInt(u32));

        if (name.len == 0) return;

        walk.frame_push(name);
        walk.frames_drain();

        assert(walk.depth == 0);
    }

    fn frame_push(walk: *Walk, name: []const u8) void {
        assert(name.len > 0);
        assert(walk.depth < walk.frames.len);

        const frame = &walk.frames[walk.depth];

        frame.path = .empty;
        frame.path.append(name);

        if (!frame.config.open(walk.io, name, &walk.budget)) return;

        walk.depth += 1;

        assert(walk.depth <= walk.frames.len);
    }

    fn frames_drain(walk: *Walk) void {
        assert(walk.depth <= walk.frames.len);

        const steps_max = @as(u64, walk.budget) * 2 + walk.frames.len * 2;

        for (0..steps_max) |_| {
            if (walk.depth == 0) return;

            const frame = &walk.frames[walk.depth - 1];

            const entry = frame.config.next() orelse {
                frame.config.close(walk.io);
                walk.depth -= 1;

                continue;
            };

            walk.entry_apply(&entry);
        }

        unreachable;
    }

    fn entry_apply(walk: *Walk, entry: *const GitConfig.Entry) void {
        assert(walk.depth <= walk.frames.len);

        const name = entry.name;

        if (std.mem.eql(u8, name, worktree_name)) {
            const own = walk.scope == .repository and walk.depth == 1;

            if (own) walk.worktree_configured = is_true(entry.value orelse "true");

            return;
        }

        const value = entry.value orelse return;

        if (std.mem.eql(u8, name, excludes_name)) return walk.excludes_assign(value);
        if (std.mem.eql(u8, name, include_name)) return walk.include(value);
        if (is_remote_url(name)) return walk.remote_scan(value);

        const condition = git_condition.condition_of(name) orelse return;

        if (walk.holds(&condition)) walk.include(value);
    }

    fn excludes_assign(walk: *Walk, value: []const u8) void {
        assert(value.len <= GitConfig.text_bytes_max);

        const optional = std.mem.startsWith(u8, value, optional_prefix);
        const named = if (optional) value[optional_prefix.len..] else value;

        if (optional) {
            var held: Text = .empty;
            const present = walk.located(named, &held) and walk.is_present(held.slice());

            if (!present) {
                walk.resolution = .{};

                return;
            }
        }

        walk.resolution.assign(if (named.len > path_bytes_max) "" else named);

        assert(walk.resolution.state != .unset);
    }

    fn is_present(walk: *const Walk, name: []const u8) bool {
        assert(name.len <= GitConfig.text_bytes_max);

        if (name.len == 0) return false;
        return path.stat_of(walk.io, name) != null;
    }

    fn include(walk: *Walk, value: []const u8) void {
        assert(walk.depth <= walk.frames.len);
        assert(value.len <= GitConfig.text_bytes_max);

        if (walk.depth > include_depth_max) return;

        var held: Text = .empty;

        if (!walk.expanded(value, &held)) return;

        const named = held.slice();
        if (named.len == 0) return;
        if (path.is_rooted(named)) return walk.frame_push(named);

        const source = walk.source_of() orelse return;
        const name = path.file_name(source);

        assert(name.len <= source.len);

        var beside: Text = .empty;

        beside.append(source[0 .. source.len - name.len]);
        beside.append(named);

        if (beside.overflowed) return;

        walk.frame_push(beside.slice());
    }

    fn source_of(walk: *const Walk) ?[]const u8 {
        assert(walk.depth <= walk.frames.len);

        if (walk.depth == 0) return null;

        const source = walk.frames[walk.depth - 1].path.slice();

        assert(source.len > 0);

        return source;
    }

    fn holds(walk: *Walk, condition: *const git_condition.Condition) bool {
        assert(walk.depth <= walk.frames.len);

        switch (condition.*) {
            .branch => |held| {
                const repository = walk.repository orelse return false;
                var name: Text = .empty;
                const branch = repository.branch(walk.io, &name) orelse return false;

                return git_condition.branch_holds(&.{ .pattern = held, .subject = branch });
            },
            .directory => |*held| return walk.directory_holds(held),
            .remote => |held| return walk.remote_holds(held),
            .unknown => return false,
        }
    }

    fn directory_holds(walk: *const Walk, directory: *const git_condition.Directory) bool {
        assert(walk.depth <= walk.frames.len);
        assert(directory.pattern.len <= GitConfig.text_bytes_max);

        const repository = walk.repository orelse return false;
        const tilde = directory.pattern.len > 0 and directory.pattern[0] == '~';
        var held: Text = .empty;

        if (tilde) {
            if (!walk.expanded_real(directory.pattern, &held)) return false;
        } else {
            held.append(directory.pattern);
        }

        const variables = walk.environment.variables;

        return git_condition.directory_holds(walk.io, &.{
            .folded = directory.folded,
            .pattern = held.slice(),
        }, &.{
            .repository = repository,
            .source = walk.source_of(),
            .working = if (variables) |map| map.get("PWD") else null,
        });
    }

    fn remote_holds(walk: *Walk, held: []const u8) bool {
        assert(held.len <= GitConfig.text_bytes_max);
        assert(walk.remote_decided <= remote_conditions_max);

        if (walk.mode == .scanning) return true;

        const index = walk.remote_count;

        walk.remote_count += 1;

        if (index < walk.remote_decided) return walk.remote_decisions[index];

        if (!walk.remote_pending) {
            walk.remote_pattern = .empty;
            walk.remote_pattern.append(held);
            walk.remote_pending = true;
        }

        return false;
    }

    fn remote_scan(walk: *Walk, url: []const u8) void {
        assert(url.len <= GitConfig.text_bytes_max);

        if (walk.mode != .scanning) return;
        if (walk.remote_matched) return;

        walk.remote_matched = pattern.matches_once(&.{
            .pattern = walk.remote_pattern.slice(),
            .subject = url,
        });
    }

    fn located(walk: *const Walk, value: []const u8, out: *Text) bool {
        assert(value.len <= GitConfig.text_bytes_max);
        assert(out.length == 0);

        var held: Text = .empty;

        if (!walk.expanded(value, &held)) return false;

        const named = held.slice();
        const worktree = walk.worktree orelse "";
        const relative = named.len > 0 and worktree.len > 0 and !path.is_rooted(named);

        if (relative) {
            GitRepository.named_push(out, &.{ .base = worktree, .name = named });
        } else {
            out.append(named);
        }

        return !out.overflowed;
    }

    fn expanded(walk: *const Walk, value: []const u8, out: *Text) bool {
        assert(value.len <= GitConfig.text_bytes_max);
        assert(out.length == 0);

        if (std.mem.startsWith(u8, value, prefix_placeholder)) return false;

        const tilde = value.len > 0 and value[0] == '~';

        if (!tilde) {
            out.append(value);

            return true;
        }

        var buffer: [path_bytes_max]u8 = undefined;
        const end = tilde_end(value);
        const home = walk.home_named(value[1..end], &buffer) orelse return false;

        out.append(home);
        out.append(value[end..]);

        return !out.overflowed;
    }

    fn expanded_real(walk: *const Walk, value: []const u8, out: *Text) bool {
        assert(value.len > 0);
        assert(value[0] == '~');

        var buffer: [path_bytes_max]u8 = undefined;
        const end = tilde_end(value);
        const home = walk.home_named(value[1..end], &buffer) orelse return false;
        if (home.len == 0) return false;

        var real_buffer: [path_bytes_max]u8 = undefined;
        const own = end == 1;
        const real = if (own) path.real_path(walk.io, home, &real_buffer) orelse home else home;

        for (real) |byte| out.push(if (path.is_separator(byte)) '/' else byte);

        out.append(value[end..]);

        return !out.overflowed;
    }

    fn home_named(
        walk: *const Walk,
        user: []const u8,
        buffer: *[path_bytes_max]u8,
    ) ?[]const u8 {
        assert(user.len <= GitConfig.text_bytes_max);

        if (user.len == 0) return walk.home;

        var text: [config_bytes_max]u8 = undefined;
        const entries = config_read(walk.io, walk.database.passwd, &text) orelse return null;

        const home = directory_of_user(&.{
            .entries = entries,
            .field = passwd_name_field,
            .user = user,
        }) orelse return null;

        return copied(buffer, home);
    }

    fn local_of(walk: *const Walk, buffer: *[path_bytes_max]u8) Local {
        assert(walk.depth == 0);
        assert(walk.mode == .reading);

        switch (walk.resolution.state) {
            .disabled => return .disabled,
            .set => {},
            .unset => return .unset,
        }

        var held: Text = .empty;

        if (!walk.located(walk.resolution.slice(), &held)) return .disabled;

        return .{ .path = copied(buffer, held.slice()) orelse return .disabled };
    }
};

const WindowsErrorGet = *const fn () callconv(.winapi) u32;
const WindowsErrorSet = *const fn (code: u32) callconv(.winapi) void;
const budget_bytes_max: u32 = 1 << 26;
const config_bytes_max: u32 = 1 << 16;
const database_none: Database = .{ .passwd = "absent-passwd", .status = "absent-status" };
const database_system: Database = .{ .passwd = "/etc/passwd", .status = "/proc/self/status" };
const excludes_name = "core.excludesfile";
const include_depth_max: u32 = 10;
const include_name = "include.path";
const optional_prefix = ":(optional)";
const passwd_identifier_field: u32 = 2;
const passwd_name_field: u32 = 0;
const prefix_placeholder = "%(prefix)/";
const process_token_current = -4;
const remote_conditions_max: u32 = 256;
const remote_name_prefix = "remote.";
const remote_name_suffix = ".url";
const system_config = "/etc/gitconfig";
const user_bytes_max: u32 = 32;
const worktree_name = "extensions.worktreeconfig";

comptime {
    assert(budget_bytes_max > config_bytes_max);
    assert(include_depth_max > 0);
    assert(remote_conditions_max > 0);
}

pub fn exclude_file_of(
    io: std.Io,
    worktree: []const u8,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(worktree.len > 0);

    var repository: GitRepository = undefined;

    if (!repository.read(io, worktree)) return null;

    var held: Text = .empty;

    GitRepository.named_push(&held, &.{
        .base = repository.common.slice(),
        .name = "info/exclude",
    });

    if (held.overflowed) return null;
    return copied(buffer, held.slice());
}

pub fn path_of(
    io: std.Io,
    environment: *const Environment,
    buffer: *[path_bytes_max]u8,
) ?Configured {
    const found = path_shared(io, environment, buffer);

    if (found) |held| assert(held.len <= buffer.len);

    return .{ .environment = environment.*, .path = found };
}

fn path_shared(
    io: std.Io,
    environment: *const Environment,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    const found = path_in(
        io,
        environment,
        &.{ .database = &database_system, .repository = null },
        buffer,
    );

    if (found) |held| assert(held.len <= buffer.len);

    return found;
}

pub fn path_for(
    io: std.Io,
    environment: *const Environment,
    repository: []const u8,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(repository.len > 0);

    const found = path_in(
        io,
        environment,
        &.{ .database = &database_system, .repository = repository },
        buffer,
    );

    if (found) |held| assert(held.len <= buffer.len);

    return found;
}

pub fn local_of(
    io: std.Io,
    place: *const struct { home: ?[]const u8, repository: []const u8 },
    buffer: *[path_bytes_max]u8,
) Local {
    assert(place.repository.len > 0);
    if (place.home) |held| assert(held.len <= path_bytes_max);

    const environment: Environment = .{
        .application_data = null,
        .configuration_home = null,
        .git_config_global = "",
        .git_config_nosystem = "1",
        .home = place.home,
        .override = null,
    };

    return evaluated(io, &environment, place.repository, &database_system, buffer);
}

fn path_in(
    io: std.Io,
    environment: *const Environment,
    source: *const struct { database: *const Database, repository: ?[]const u8 },
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(source.database.passwd.len > 0);
    assert(source.database.status.len > 0);
    if (source.repository) |directory| assert(directory.len > 0);

    const database = source.database;
    const repository = source.repository;

    switch (evaluated(io, environment, repository, database, buffer)) {
        .disabled => return null,
        .path => |held| return held,
        .unset => {},
    }

    var home_buffer: [path_bytes_max]u8 = undefined;
    const home = home_of(io, environment, database, &home_buffer);
    var configuration_buffer: [path_bytes_max]u8 = undefined;

    const configuration = configuration_of(
        environment,
        home,
        &configuration_buffer,
    ) orelse return null;

    return joined(buffer, &.{ .base = configuration, .relative = "git/ignore" });
}

fn evaluated(
    io: std.Io,
    environment: *const Environment,
    worktree: ?[]const u8,
    database: *const Database,
    buffer: *[path_bytes_max]u8,
) Local {
    assert(database.passwd.len > 0);
    if (worktree) |held| assert(held.len > 0);

    var home_buffer: [path_bytes_max]u8 = undefined;
    var walk: Walk = undefined;

    walk.budget = budget_bytes_max;
    walk.database = database;
    walk.depth = 0;
    walk.environment = environment;
    walk.home = home_of(io, environment, database, &home_buffer);
    walk.io = io;
    walk.mode = .reading;
    walk.remote_count = 0;
    walk.remote_decided = 0;
    walk.remote_matched = false;
    walk.remote_pattern = .empty;
    walk.remote_pending = false;

    var repository: GitRepository = undefined;
    const found = if (worktree) |held| repository.read(io, held) else false;

    walk.repository = if (found) &repository else null;
    walk.resolution = .{};
    walk.scope = .shared;
    walk.worktree = worktree;
    walk.worktree_configured = false;
    walk.run();

    return walk.local_of(buffer);
}

fn configuration_of(
    environment: *const Environment,
    home: ?[]const u8,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    if (home) |held| assert(held.len <= path_bytes_max);

    if (filled(environment.configuration_home)) |held| return held;

    return joined(buffer, &.{ .base = home orelse return null, .relative = ".config" });
}

fn is_remote_url(name: []const u8) bool {
    assert(name.len <= GitConfig.text_bytes_max);

    if (name.len <= remote_name_prefix.len + remote_name_suffix.len) return false;
    if (!std.mem.startsWith(u8, name, remote_name_prefix)) return false;
    return std.mem.endsWith(u8, name, remote_name_suffix);
}

fn is_true(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return false;
    if (std.ascii.eqlIgnoreCase(text, "true")) return true;
    if (std.ascii.eqlIgnoreCase(text, "yes")) return true;
    if (std.ascii.eqlIgnoreCase(text, "on")) return true;

    const suffixed = std.mem.findScalar(u8, "gkmGKM", text[text.len - 1]) != null;
    const digits = if (suffixed) text[0 .. text.len - 1] else text;

    const parsed = std.fmt.parseInt(i64, digits, 0) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return false,
    };

    return parsed != 0;
}

fn tilde_end(value: []const u8) u32 {
    assert(value.len > 0);
    assert(value[0] == '~');

    for (value, 0..) |byte, index| {
        if (path.is_separator(byte)) return @intCast(index);
    }

    return @intCast(value.len);
}

fn home_of(
    io: std.Io,
    environment: *const Environment,
    database: *const Database,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(database.passwd.len > 0);
    assert(database.status.len > 0);

    if (filled(environment.home)) |held| return held;

    return fallback_home(io, database, buffer);
}

fn fallback_home(
    io: std.Io,
    database: *const Database,
    buffer: *[path_bytes_max]u8,
) ?[]const u8 {
    assert(database.passwd.len > 0);
    assert(database.status.len > 0);

    if (builtin.target.os.tag == .windows) return profile_home(buffer);

    return passwd_home(io, database, buffer);
}

fn profile_home(buffer: *[path_bytes_max]u8) ?[]const u8 {
    comptime assert(builtin.target.os.tag == .windows);

    const directory_get = @extern(ProfileDirectoryGet, .{
        .library_name = "userenv",
        .name = "GetUserProfileDirectoryW",
    });

    const error_get = @extern(WindowsErrorGet, .{
        .library_name = "kernel32",
        .name = "GetLastError",
    });

    const error_set = @extern(WindowsErrorSet, .{
        .library_name = "kernel32",
        .name = "SetLastError",
    });

    var wide: [path_bytes_max]u16 = undefined;
    var size: u32 = wide.len;

    error_set(0);

    const succeeded = directory_get(process_token_current, &wide, &size) != 0;
    const code = error_get();

    if (!succeeded) {
        if (code == 0) return buffer[0..0];

        return null;
    }

    if (size == 0) return null;
    if (size > wide.len) return null;

    return profile_copied(buffer, wide[0 .. size - 1], code);
}

fn profile_copied(buffer: *[path_bytes_max]u8, wide: []const u16, code: u32) ?[]const u8 {
    assert(wide.len < path_bytes_max);

    if (wide.len == 0) {
        if (code == 0) return buffer[0..0];

        return null;
    }

    if (std.unicode.calcWtf8Len(wide) > buffer.len) return null;

    const length = std.unicode.wtf16LeToWtf8(buffer, wide);

    assert(length >= wide.len);

    return buffer[0..length];
}

fn passwd_home(io: std.Io, database: *const Database, buffer: *[path_bytes_max]u8) ?[]const u8 {
    assert(database.passwd.len > 0);
    assert(database.status.len > 0);

    var text: [config_bytes_max]u8 = undefined;
    const status = config_read(io, database.status, &text) orelse return null;
    var user_buffer: [user_bytes_max]u8 = undefined;
    const user = copied_user(&user_buffer, user_of(status) orelse return null) orelse return null;
    const entries = config_read(io, database.passwd, &text) orelse return null;
    const home = directory_of_user(&.{ .entries = entries, .user = user }) orelse return null;

    assert(home.len < entries.len);

    return copied(buffer, home);
}

fn copied_user(buffer: *[user_bytes_max]u8, user: []const u8) ?[]const u8 {
    if (user.len > buffer.len) return null;

    @memcpy(buffer[0..user.len], user);

    assert(user.len > 0);

    return buffer[0..user.len];
}

fn user_of(status: []const u8) ?[]const u8 {
    assert(status.len < config_bytes_max);

    var lines = std.mem.splitScalar(u8, status, '\n');

    for (0..status.len + 2) |_| {
        const line = lines.next() orelse return null;

        if (!std.mem.startsWith(u8, line, "Uid:")) continue;

        var fields = std.mem.tokenizeAny(u8, line["Uid:".len..], " \t");
        const real = fields.next() orelse return null;

        assert(real.len > 0);

        return real;
    }

    unreachable;
}

fn directory_of_user(lookup: *const UserLookup) ?[]const u8 {
    assert(lookup.entries.len < config_bytes_max);
    assert(lookup.user.len > 0);

    var lines = std.mem.splitScalar(u8, lookup.entries, '\n');

    for (0..lookup.entries.len + 2) |_| {
        const line = lines.next() orelse return null;
        var fields = std.mem.splitScalar(u8, line, ':');
        var held: [7][]const u8 = @splat("");
        var field_count: u32 = 0;

        for (&held) |*field| {
            field.* = fields.next() orelse break;
            field_count += 1;
        }

        if (field_count < 6) continue;
        if (!std.mem.eql(u8, held[lookup.field], lookup.user)) continue;

        return held[5];
    }

    unreachable;
}

fn filled(value: ?[]const u8) ?[]const u8 {
    if (value) |held| assert(held.len <= std.math.maxInt(u32));

    const held = value orelse return null;

    if (held.len == 0) return null;

    return held;
}

fn config_read(io: std.Io, name: []const u8, text: *[config_bytes_max]u8) ?[]const u8 {
    assert(name.len > 0);

    const file = path.open(io, name) catch |err| switch (err) {
        error.AccessDenied,
        error.FileNotFound,
        error.IsDirectory,
        error.NameTooLong,
        error.NotDirectory,
        error.PathNotFound,
        error.PermissionDenied,
        error.SymlinkLoop,
        error.Unexpected,
        => return null,
    };

    defer file.close(io);

    var reader = file.reader(io, &.{});

    const length = reader.interface.readSliceShort(text) catch |err| switch (err) {
        error.ReadFailed => return null,
    };

    if (length == text.len) return null;

    return text[0..length];
}

fn joined(buffer: *[path_bytes_max]u8, parts: *const path.Join) ?[]const u8 {
    assert(parts.base.len <= path_bytes_max);
    assert(parts.relative.len > 0);

    const length = path.join(buffer, &parts.*) catch |err| switch (err) {
        error.Overflow => return null,
    };

    assert(length >= parts.relative.len);

    return buffer[0..length];
}

fn copied(buffer: *[path_bytes_max]u8, text: []const u8) ?[]const u8 {
    if (text.len > buffer.len) return null;

    @memcpy(buffer[0..text.len], text);

    return buffer[0..text.len];
}

fn environment_test(home: ?[]const u8) Environment {
    if (home) |held| assert(held.len <= path_bytes_max);

    return .{
        .application_data = null,
        .configuration_home = null,
        .git_config_nosystem = "1",
        .home = home,
        .override = null,
    };
}

test "the global excludes file comes from git config and expands leading tilde" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var home_buffer: [path_bytes_max]u8 = undefined;
    const home = home_buffer[0..try temporary.dir.realPath(io, &home_buffer)];
    var environment = environment_test(home);
    var buffer: [path_bytes_max]u8 = undefined;
    var expected: [path_bytes_max]u8 = undefined;
    const fallback = path_in(
        io,
        &environment,
        &.{ .database = &database_none, .repository = null },
        &buffer,
    ).?;

    try expectEqualStrings(
        joined(&expected, &.{ .base = home, .relative = ".config/git/ignore" }).?,
        fallback,
    );

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[core]\n\tExcludesFile = \"~/.gitignore_global\"\n",
    });

    const configured = path_in(
        io,
        &environment,
        &.{ .database = &database_none, .repository = null },
        &buffer,
    ).?;

    try expectEqualStrings(
        joined(&expected, &.{ .base = home, .relative = ".gitignore_global" }).?,
        configured,
    );

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[core]\n\texcludesfile = /shared~/ignore\n",
    });

    const literal = path_in(
        io,
        &environment,
        &.{ .database = &database_none, .repository = null },
        &buffer,
    ).?;

    try expectEqualStrings("/shared~/ignore", literal);

    environment.home = "";
    environment.configuration_home = home;

    const configured_only = path_in(
        io,
        &environment,
        &.{ .database = &database_none, .repository = null },
        &buffer,
    ).?;

    try expectEqualStrings(
        joined(&expected, &.{ .base = home, .relative = "git/ignore" }).?,
        configured_only,
    );

    environment.home = null;
    environment.configuration_home = null;

    const none = path_in(
        io,
        &environment,
        &.{ .database = &database_none, .repository = null },
        &buffer,
    );

    if (builtin.target.os.tag != .windows) {
        try std.testing.expectEqual(null, none);

        return;
    }

    const gpa = std.testing.allocator;
    const profile = try std.testing.environ.getAlloc(gpa, "USERPROFILE");
    defer gpa.free(profile);

    try expectEqualStrings(
        joined(&expected, &.{ .base = profile, .relative = ".config/git/ignore" }).?,
        none.?,
    );
}

test "git config precedence follows system then global then local without falling through" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var home_buffer: [path_bytes_max]u8 = undefined;
    const home = home_buffer[0..try temporary.dir.realPath(io, &home_buffer)];
    var global_buffer: [path_bytes_max]u8 = undefined;
    const global = joined(&global_buffer, &.{ .base = home, .relative = "global.gitconfig" }).?;
    var system_buffer: [path_bytes_max]u8 = undefined;
    const system = joined(&system_buffer, &.{ .base = home, .relative = "system.gitconfig" }).?;
    var environment = environment_test(home);

    environment.git_config_nosystem = null;
    environment.git_config_global = global;
    environment.git_config_system = system;

    var buffer: [path_bytes_max]u8 = undefined;

    try temporary.dir.createDirPath(io, ".config/git");
    try temporary.dir.createDirPath(io, "repo/.git");

    const excluded = [_][2][]const u8{
        .{ ".config/git/config", "[core]\nexcludesfile = /xdg\n" },
        .{ ".gitconfig", "[core]\nexcludesfile = /home\n" },
        .{ "global.gitconfig", "[core]\nexcludesfile = /global\n" },
        .{ "system.gitconfig", "[core]\nexcludesfile = /system\n" },
        .{ "repo/.git/config", "[core]\nexcludesfile = /local\n" },
    };

    for (excluded) |file| {
        try temporary.dir.writeFile(io, .{ .sub_path = file[0], .data = file[1] });
    }

    try expectEqualStrings("/global", path_shared(io, &environment, &buffer).?);

    var repository_buffer: [path_bytes_max]u8 = undefined;
    const repo = joined(&repository_buffer, &.{ .base = home, .relative = "repo" }).?;

    try expectEqualStrings("/local", path_for(io, &environment, repo, &buffer).?);

    try temporary.dir.writeFile(io, .{
        .sub_path = "global.gitconfig",
        .data = "[user]\nname = x\n",
    });

    try expectEqualStrings("/system", path_shared(io, &environment, &buffer).?);

    environment.git_config_system = "";

    var expected: [path_bytes_max]u8 = undefined;

    try expectEqualStrings(
        joined(&expected, &.{ .base = home, .relative = ".config/git/ignore" }).?,
        path_shared(io, &environment, &buffer).?,
    );

    environment.git_config_global = "";
    environment.git_config_system = system;

    try expectEqualStrings("/system", path_shared(io, &environment, &buffer).?);

    environment.git_config_nosystem = "1";

    try expectEqualStrings(
        joined(&expected, &.{ .base = home, .relative = ".config/git/ignore" }).?,
        path_shared(io, &environment, &buffer).?,
    );

    environment.git_config_global = null;

    try expectEqualStrings("/home", path_shared(io, &environment, &buffer).?);

    try temporary.dir.deleteFile(io, ".gitconfig");

    try expectEqualStrings("/xdg", path_shared(io, &environment, &buffer).?);
}

test "only core excludesfile is honoured and includes follow git order" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var home_buffer: [path_bytes_max]u8 = undefined;
    const home = home_buffer[0..try temporary.dir.realPath(io, &home_buffer)];
    var environment = environment_test(home);
    var buffer: [path_bytes_max]u8 = undefined;
    var expected: [path_bytes_max]u8 = undefined;
    const default_ignore = joined(&expected, &.{ .base = home, .relative = ".config/git/ignore" });

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[user]\n\texcludesfile = /wrong\n[core \"sub\"]\n\texcludesfile = /sub\n" ++
            "[core.sub]\n\texcludesfile = /dot\n",
    });

    try expectEqualStrings(default_ignore.?, path_shared(io, &environment, &buffer).?);

    try temporary.dir.writeFile(io, .{
        .sub_path = "included.gitconfig",
        .data = "[core]\n\texcludesfile = \"/from include/ig\" # comment\n",
    });

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[core]\n\texcludesfile = /before\n[include]\n\tpath = included.gitconfig\n",
    });

    try expectEqualStrings("/from include/ig", path_shared(io, &environment, &buffer).?);

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[include]\n\tpath = included.gitconfig\n[core] excludesfile = /after ; note\n",
    });

    try expectEqualStrings("/after", path_shared(io, &environment, &buffer).?);

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[core]\n\texcludesfile =\n",
    });

    try std.testing.expectEqual(@as(?[]const u8, null), path_shared(io, &environment, &buffer));

    try temporary.dir.writeFile(io, .{
        .sub_path = "cycle.gitconfig",
        .data = "[include]\n\tpath = cycle.gitconfig\n[core]\n\texcludesfile = /looped\n",
    });

    try temporary.dir.writeFile(io, .{
        .sub_path = ".gitconfig",
        .data = "[include]\n\tpath = cycle.gitconfig\n",
    });

    try expectEqualStrings("/looped", path_shared(io, &environment, &buffer).?);
}

test "local git config follows includes and worktree commondir" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];

    try temporary.dir.createDirPath(io, "repo/.git/worktrees/wt");
    try temporary.dir.createDirPath(io, "wt");

    try temporary.dir.writeFile(io, .{
        .sub_path = "repo/.git/extra.cfg",
        .data = "[core]\n\texcludesFile = from_local_inc\n",
    });

    try temporary.dir.writeFile(io, .{
        .sub_path = "repo/.git/config",
        .data = "[include]\n\tpath = extra.cfg\n",
    });

    try temporary.dir.writeFile(io, .{
        .sub_path = "repo/.git/worktrees/wt/commondir",
        .data = "../..\n",
    });

    var gitdir_line: [path_bytes_max]u8 = undefined;
    const gitdir_text = try std.mem.print(
        &gitdir_line,
        "gitdir: {s}/repo/.git/worktrees/wt\n",
        .{root},
    );

    try temporary.dir.writeFile(io, .{
        .sub_path = "wt/.git",
        .data = gitdir_text,
    });

    var wt_buffer: [path_bytes_max]u8 = undefined;
    const wt = joined(&wt_buffer, &.{ .base = root, .relative = "wt" }).?;
    var buffer: [path_bytes_max]u8 = undefined;
    var expected: [path_bytes_max]u8 = undefined;
    const local = local_of(io, &.{ .home = root, .repository = wt }, &buffer);

    switch (local) {
        .path => |found| try expectEqualStrings(
            joined(&expected, &.{ .base = wt, .relative = "from_local_inc" }).?,
            found,
        ),
        .disabled, .unset => return error.TestUnexpectedResult,
    }
}

test "a home missing from the environment is the user profile on windows" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const absent: ?[]const u8 = null;
    const environment = environment_test(absent);
    var buffer: [path_bytes_max]u8 = undefined;
    const home = home_of(io, &environment, &database_none, &buffer);

    if (builtin.target.os.tag != .windows) {
        try std.testing.expectEqual(null, home);

        return;
    }

    const profile = try std.testing.environ.getAlloc(gpa, "USERPROFILE");
    defer gpa.free(profile);

    try std.testing.expect(profile.len > 0);
    try expectEqualStrings(profile, home.?);
}

test "a home missing from the environment is read from the user database" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try temporary.dir.writeFile(io, .{
        .sub_path = "status",
        .data = "Name:\tscylla\nUid:\t1000\t1000\t1000\t1000\nGid:\t1000\n",
    });

    try temporary.dir.writeFile(io, .{
        .sub_path = "passwd",
        .data = "root:x:0:0:root:/root:/bin/bash\nwho:x:10000:1:who:/wrong:/bin/sh\n" ++
            "user:x:1000:1000:User,,,:/home/user:/bin/zsh\n",
    });

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];
    var passwd_buffer: [path_bytes_max]u8 = undefined;
    var status_buffer: [path_bytes_max]u8 = undefined;

    const database: Database = .{
        .passwd = joined(&passwd_buffer, &.{ .base = root, .relative = "passwd" }).?,
        .status = joined(&status_buffer, &.{ .base = root, .relative = "status" }).?,
    };

    var buffer: [path_bytes_max]u8 = undefined;

    try expectEqualStrings("/home/user", passwd_home(io, &database, &buffer).?);

    try temporary.dir.writeFile(io, .{
        .sub_path = "passwd",
        .data = "user:x:1000:1000:::/bin/sh\n",
    });

    try expectEqualStrings("", passwd_home(io, &database, &buffer).?);

    try temporary.dir.writeFile(io, .{ .sub_path = "status", .data = "Name:\tscylla\n" });

    try std.testing.expectEqual(null, passwd_home(io, &database, &buffer));
}

test "an empty git config or user database returns without panicking" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];
    var system_buffer: [path_bytes_max]u8 = undefined;

    try temporary.dir.createDirPath(io, "repo/.git");
    try temporary.dir.writeFile(io, .{ .sub_path = ".gitconfig", .data = "" });
    try temporary.dir.writeFile(io, .{ .sub_path = "empty.gitconfig", .data = "" });
    try temporary.dir.writeFile(io, .{ .sub_path = "repo/.git/config", .data = "" });

    var environment = environment_test(root);

    environment.git_config_nosystem = null;

    const system = joined(&system_buffer, &.{ .base = root, .relative = "empty.gitconfig" }).?;

    environment.git_config_system = system;

    var buffer: [path_bytes_max]u8 = undefined;
    var expected: [path_bytes_max]u8 = undefined;
    const fallback = joined(&expected, &.{ .base = root, .relative = ".config/git/ignore" }).?;

    try expectEqualStrings(fallback, path_shared(io, &environment, &buffer).?);

    var repository_buffer: [path_bytes_max]u8 = undefined;
    const repo = joined(&repository_buffer, &.{ .base = root, .relative = "repo" }).?;

    try expectEqualStrings(fallback, path_for(io, &environment, repo, &buffer).?);
    try std.testing.expectEqual(
        Local.unset,
        local_of(io, &.{ .home = root, .repository = repo }, &buffer),
    );

    if (builtin.target.os.tag != .windows) {
        environment.git_config_system = "/dev/null";

        try expectEqualStrings(fallback, path_shared(io, &environment, &buffer).?);
    }

    try temporary.dir.writeFile(io, .{ .sub_path = ".gitconfig", .data = "\n\n" });

    try expectEqualStrings(fallback, path_shared(io, &environment, &buffer).?);

    for ([_][]const u8{ "", "\n", "\n\n" }) |empty_text| {
        try std.testing.expectEqual(null, user_of(empty_text));
        try std.testing.expectEqual(
            null,
            directory_of_user(&.{ .entries = empty_text, .user = "1000" }),
        );
    }

    try temporary.dir.writeFile(io, .{ .sub_path = "status", .data = "" });
    try temporary.dir.writeFile(io, .{ .sub_path = "passwd", .data = "" });

    var passwd_buffer: [path_bytes_max]u8 = undefined;
    var status_buffer: [path_bytes_max]u8 = undefined;

    const database: Database = .{
        .passwd = joined(&passwd_buffer, &.{ .base = root, .relative = "passwd" }).?,
        .status = joined(&status_buffer, &.{ .base = root, .relative = "status" }).?,
    };

    try std.testing.expectEqual(null, passwd_home(io, &database, &buffer));

    try temporary.dir.writeFile(io, .{
        .sub_path = "status",
        .data = "Uid:\t1000\t1000\t1000\t1000\n",
    });

    try std.testing.expectEqual(null, passwd_home(io, &database, &buffer));
}

const FileTest = struct { []const u8, []const u8 };

const Layout = struct {
    environment: Environment,
    home: []const u8,
    repository: []const u8,

    fn expect_found(layout: *const Layout, expected: ?[]const u8) !void {
        assert(layout.home.len > 0);
        assert(layout.repository.len > 0);

        const io = std.testing.io;
        var buffer: [path_bytes_max]u8 = undefined;
        const found = path_for(io, &layout.environment, layout.repository, &buffer);

        const name = expected orelse {
            try std.testing.expectEqual(null, found);

            return;
        };

        var expected_buffer: [path_bytes_max]u8 = undefined;

        try expectEqualStrings(
            joined(&expected_buffer, &.{ .base = layout.home, .relative = name }).?,
            found orelse return error.TestUnexpectedResult,
        );
    }
};

fn files_write(directory: std.Io.Dir, files: []const FileTest) !void {
    assert(files.len > 0);

    const io = std.testing.io;

    for (files) |file| {
        const parent = path.directory_of(file[0]);

        assert(file[0].len > parent.len);

        try directory.createDirPath(io, parent);
        try directory.writeFile(io, .{ .sub_path = file[0], .data = file[1] });
    }
}

fn layout_test(
    temporary: *std.testing.TmpDir,
    buffers: *[2][path_bytes_max]u8,
    files: []const FileTest,
) !Layout {
    assert(files.len > 0);

    const io = std.testing.io;

    try files_write(temporary.dir, files);

    const home = buffers[0][0..try temporary.dir.realPath(io, &buffers[0])];
    const parts: path.Join = .{ .base = home, .relative = "repo" };

    assert(home.len > 0);

    return .{
        .environment = environment_test(home),
        .home = home,
        .repository = joined(&buffers[1], &parts).?,
    };
}

test "a conditional include follows the branch and the git directory" {
    const cases = [_]struct { []const u8, []const u8, ?[]const u8 }{
        .{ "onbranch:**", "main", "inc" },
        .{ "onbranch:main", "main", "inc" },
        .{ "onbranch:other", "main", "set" },
        .{ "onbranch:*", "feature/x", "set" },
        .{ "onbranch:feature/", "feature/x", "inc" },
        .{ "onBranch:main", "main", "set" },
        .{ "gitdir:repo/", "main", "inc" },
        .{ "gitdir:~/repo/", "main", "inc" },
        .{ "gitdir:~/repo", "main", "set" },
        .{ "gitdir:./repo/", "main", "inc" },
        .{ "gitdir:REPO/", "main", "set" },
        .{ "gitdir/i:REPO/", "main", "inc" },
        .{ "gitdir:", "main", "inc" },
        .{ "os:linux", "main", "set" },
    };

    for (cases) |case| {
        var temporary = std.testing.tmpDir(.{ .iterate = false });
        defer temporary.cleanup();

        var buffers: [2][path_bytes_max]u8 = undefined;
        var config: [256]u8 = undefined;
        var head: [64]u8 = undefined;

        const text = try std.mem.print(
            &config,
            "[core]\n\texcludesfile = ~/set\n[includeIf \"{s}\"]\n\tpath = inc.cfg\n",
            .{case[0]},
        );

        const layout = try layout_test(&temporary, &buffers, &.{
            .{ ".gitconfig", text },
            .{ "inc.cfg", "[core]\n\texcludesfile = ~/inc\n" },
            .{ "repo/.git/HEAD", try std.mem.print(&head, "ref: refs/heads/{s}\n", .{case[1]}) },
        });

        try layout.expect_found(case[2]);
    }
}

test "a remote url condition reads every remote, included ones too" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var buffers: [2][path_bytes_max]u8 = undefined;

    const layout = try layout_test(&temporary, &buffers, &.{
        .{
            ".gitconfig",
            "[includeIf \"hasconfig:remote.*.url:https://a.test/**\"]\n\tpath = a.cfg\n" ++
                "[includeIf \"hasconfig:remote.*.url:https://b.test/\"]\n\tpath = b.cfg\n" ++
                "[includeIf \"hasconfig:remote.*.url:https://c.test/*\"]\n\tpath = b.cfg\n" ++
                "[include]\n\tpath = remotes.cfg\n",
        },
        .{ "a.cfg", "[core]\n\texcludesfile = ~/a\n" },
        .{ "b.cfg", "[core]\n\texcludesfile = ~/b\n" },
        .{ "remotes.cfg", "[remote \"one\"]\n\turl = https://b.test/x/y\n" },
        .{
            "repo/.git/config",
            "[remote \"two\"]\n\turl = https://c.test/x/y\n[remote \"three\"]\n" ++
                "\turl = https://a.test/x/y\n[branch \"four\"]\n\turl = https://c.test/x\n",
        },
    });

    try layout.expect_found("a");
}

test "a config pair from the environment overrides every file" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var buffers: [2][path_bytes_max]u8 = undefined;

    var layout = try layout_test(&temporary, &buffers, &.{
        .{ ".gitconfig", "[core]\n\texcludesfile = ~/global\n" },
        .{ "inc.cfg", "[core]\n\texcludesfile = ~/inc\n" },
        .{ "repo/.git/HEAD", "ref: refs/heads/main\n" },
        .{ "repo/.git/config", "[core]\n\texcludesfile = ~/local\n" },
    });

    var variables: std.process.Environ.Map = .init(std.testing.allocator);
    defer variables.deinit();

    layout.environment.variables = &variables;

    const name_none: ?[]const u8 = null;

    try layout.expect_found("local");
    try variables.put("GIT_CONFIG_COUNT", "1");
    try variables.put("GIT_CONFIG_KEY_0", "Core.ExcludesFile");
    try variables.put("GIT_CONFIG_VALUE_0", "~/pair");
    try layout.expect_found("pair");
    try variables.put("GIT_CONFIG_PARAMETERS", "'core.excludesfile'='~/list'");
    try layout.expect_found("list");
    try variables.put("GIT_CONFIG_PARAMETERS", "'includeIf.onbranch:main.path=~/inc.cfg'");
    try layout.expect_found("inc");
    try variables.put("GIT_CONFIG_PARAMETERS", "'include.path=inc.cfg'");
    try layout.expect_found("pair");
    try variables.put("GIT_CONFIG_VALUE_0", "");
    try layout.expect_found(name_none);
    try variables.put("GIT_CONFIG_COUNT", "0");
    try layout.expect_found("local");
}

test "every include and a config of any size is read" {
    const gpa = std.testing.allocator;
    const filler = "\tname = a user name that is long enough to fill the file\n";
    const filler_count = @divFloor(config_bytes_max, filler.len) + 1;
    const include_count = 100;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);

    try text.appendSlice(gpa, "[user]\n");

    for (0..filler_count) |_| try text.appendSlice(gpa, filler);
    for (0..include_count) |_| try text.appendSlice(gpa, "[include]\n\tpath = user.cfg\n");

    try text.appendSlice(gpa, "[core]\n\texcludesfile = ~/last\\");

    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var buffers: [2][path_bytes_max]u8 = undefined;

    const layout = try layout_test(&temporary, &buffers, &.{
        .{ ".gitconfig", text.items },
        .{ "user.cfg", "[user]\n\tname = x\n" },
        .{ "repo/.git/HEAD", "ref: refs/heads/main\n" },
    });

    try std.testing.expect(text.items.len > config_bytes_max);
    try layout.expect_found("last");
}

test "an optional excludes file that is missing leaves the default" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var buffers: [2][path_bytes_max]u8 = undefined;
    const lead = "[core]\n\texcludesfile = ~/set\n\texcludesfile = :(optional)~/maybe\n";

    const layout = try layout_test(&temporary, &buffers, &.{
        .{ ".gitconfig", lead },
        .{ "repo/.git/HEAD", "ref: refs/heads/main\n" },
    });

    try layout.expect_found(".config/git/ignore");
    try files_write(temporary.dir, &.{.{ "maybe", "x\n" }});

    var buffer: [path_bytes_max]u8 = undefined;
    const found = path_for(std.testing.io, &layout.environment, layout.repository, &buffer);

    try std.testing.expect(std.mem.endsWith(u8, found.?, "/maybe"));
}

test "a worktree config counts only when the shared config enables it" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var buffers: [2][path_bytes_max]u8 = undefined;
    const shared = "[core]\n\texcludesfile = ~/shared\n[extensions]\n\tworktreeConfig";

    const layout = try layout_test(&temporary, &buffers, &.{
        .{ ".gitconfig", "[extensions]\n\tworktreeConfig = true\n" },
        .{ "main/.git/config", shared ++ "\n" },
        .{ "main/.git/worktrees/side/HEAD", "ref: refs/heads/side\n" },
        .{ "main/.git/worktrees/side/commondir", "../..\n" },
        .{ "main/.git/worktrees/side/config.worktree", "[core]\n\texcludesfile = ~/own\n" },
        .{ "repo/.git", "gitdir: ../main/.git/worktrees/side\n" },
    });

    try layout.expect_found("own");
    try files_write(temporary.dir, &.{.{ "main/.git/config", shared ++ " = false\n" }});
    try layout.expect_found("shared");

    var buffer: [path_bytes_max]u8 = undefined;
    const exclude = exclude_file_of(std.testing.io, layout.repository, &buffer).?;

    try std.testing.expect(std.mem.endsWith(u8, exclude, "/../../info/exclude"));
    try std.testing.expect(std.mem.find(u8, exclude, "main/.git/worktrees/side") != null);
}

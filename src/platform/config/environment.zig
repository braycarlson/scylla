const std = @import("std");
const builtin = @import("builtin");
const assert = std.debug.assert;
const Buffer = @import("../../stdx.zig").bounded.Buffer;

application_data: ?[]const u8,
configuration_home: ?[]const u8,
git_config_global: ?[]const u8 = null,
git_config_nosystem: ?[]const u8 = null,
git_config_system: ?[]const u8 = null,
home: ?[]const u8,
override: ?[]const u8,
variables: ?*const std.process.Environ.Map = null,

const Environment = @This();

pub const OS = enum {
    linux,
    macos,
    windows,

    pub const native: OS = switch (builtin.target.os.tag) {
        .windows => .windows,
        .macos => .macos,
        else => .linux,
    };
};

pub const Location = struct {
    directory_name: []const u8,
    file_name: []const u8,
    os: OS,
};

pub const CapacityError = error{Overflow};
pub const InputError = error{Unset};
pub const Error = CapacityError || InputError;

const Base = struct {
    directory: []const u8,
    home: bool,
};

const home_variable = if (builtin.target.os.tag == .windows) "USERPROFILE" else "HOME";

pub fn init(
    environment_map: *const std.process.Environ.Map,
    override_variable: []const u8,
) Environment {
    assert(override_variable.len <= std.math.maxInt(u32));

    const named = override_variable.len > 0;
    const override_value = if (named) environment_map.get(override_variable) else null;

    const environment: Environment = .{
        .application_data = filled(environment_map.get("APPDATA")),
        .configuration_home = filled(environment_map.get("XDG_CONFIG_HOME")),
        .git_config_global = environment_map.get("GIT_CONFIG_GLOBAL"),
        .git_config_nosystem = environment_map.get("GIT_CONFIG_NOSYSTEM"),
        .git_config_system = environment_map.get("GIT_CONFIG_SYSTEM"),
        .home = filled(environment_map.get(home_variable)),
        .override = filled(override_value),
        .variables = environment_map,
    };

    if (override_variable.len == 0) assert(environment.override == null);

    return environment;
}

pub fn user_config_path(
    environment: *const Environment,
    out: *Buffer,
    location: *const Location,
) Error!void {
    assert(location.directory_name.len > 0);
    assert(location.file_name.len > 0);

    out.clear();

    const base = user_config_base(environment, location.os) orelse return error.Unset;
    const tail = if (base.home) user_config_tail(location.os) else "";
    const separator = if (location.os == .windows) "\\" else "/";
    const trailing = if (location.os == .windows) "\\/" else "/";
    const directory = std.mem.trimEnd(u8, base.directory, trailing);

    const parts = [_][]const u8{
        directory,
        tail,
        separator,
        location.directory_name,
        separator,
        location.file_name,
    };

    for (parts) |part| {
        out.push(part) catch |err| switch (err) {
            error.Overflow => {
                out.clear();

                return error.Overflow;
            },
        };
    }

    assert(std.mem.endsWith(u8, out.const_slice(), location.file_name));
}

fn user_config_base(environment: *const Environment, os: OS) ?Base {
    if (os == .windows) {
        const directory = filled(environment.application_data) orelse return null;
        return .{ .directory = directory, .home = false };
    }

    if (filled(environment.override)) |directory| {
        return .{ .directory = directory, .home = false };
    }

    if (absolute_posix(environment.configuration_home)) |directory| {
        return .{ .directory = directory, .home = false };
    }

    const home_directory = filled(environment.home) orelse return null;

    assert(os != .windows);

    return .{ .directory = home_directory, .home = true };
}

fn filled(value: ?[]const u8) ?[]const u8 {
    if (value) |held| assert(held.len <= std.math.maxInt(u32));

    const held = value orelse return null;
    if (held.len == 0) return null;
    return held;
}

fn absolute_posix(value: ?[]const u8) ?[]const u8 {
    if (value) |held| assert(held.len <= std.math.maxInt(u32));

    const held = filled(value) orelse return null;

    assert(held.len > 0);

    if (held[0] != '/') return null;
    return held;
}

fn user_config_tail(os: OS) []const u8 {
    assert(os != .windows);

    return switch (os) {
        .linux => "/.config",
        .macos => "/Library/Application Support",
        .windows => unreachable,
    };
}

fn tool_location(os: OS) Location {
    return .{ .directory_name = "tool", .file_name = "tool.toml", .os = os };
}

test Environment {
    var environment_map: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment_map.deinit();

    try environment_map.put("XDG_CONFIG_HOME", "/srv/config");

    const environment: Environment = .init(&environment_map, "TOOL_CONFIG");
    var out = try Buffer.init(std.testing.allocator, 256);
    defer out.deinit(std.testing.allocator);

    try environment.user_config_path(&out, &.{
        .directory_name = "tool",
        .file_name = "tool.toml",
        .os = .linux,
    });

    try std.testing.expectEqualStrings("/srv/config/tool/tool.toml", out.const_slice());
}

test "a user config path follows each platform's base directory" {
    var environment_map: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment_map.deinit();

    try environment_map.put("APPDATA", "C:\\Users\\tester\\AppData\\Roaming");
    try environment_map.put(home_variable, "/home/tester");

    var out = try Buffer.init(std.testing.allocator, 256);
    defer out.deinit(std.testing.allocator);

    const plain: Environment = .init(&environment_map, "TOOL_CONFIG");
    const windows = tool_location(.windows);
    const linux = tool_location(.linux);
    const macos = tool_location(.macos);

    try plain.user_config_path(&out, &windows);

    try std.testing.expectEqualStrings(
        "C:\\Users\\tester\\AppData\\Roaming\\tool\\tool.toml",
        out.const_slice(),
    );

    try plain.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/home/tester/.config/tool/tool.toml", out.const_slice());

    try plain.user_config_path(&out, &macos);

    try std.testing.expectEqualStrings(
        "/home/tester/Library/Application Support/tool/tool.toml",
        out.const_slice(),
    );

    try environment_map.put("XDG_CONFIG_HOME", "/srv/config");

    const configured: Environment = .init(&environment_map, "TOOL_CONFIG");

    try configured.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/srv/config/tool/tool.toml", out.const_slice());

    try environment_map.put("TOOL_CONFIG", "/opt/override");

    const overridden: Environment = .init(&environment_map, "TOOL_CONFIG");

    try overridden.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/opt/override/tool/tool.toml", out.const_slice());
    try overridden.user_config_path(&out, &windows);
    try std.testing.expect(std.mem.startsWith(u8, out.const_slice(), "C:\\Users\\tester"));
}

test "a user config path ends in the tool directory and file" {
    var environment_map = try std.testing.environ.createMap(std.testing.allocator);
    defer environment_map.deinit();

    const environment: Environment = .init(&environment_map, "");
    const native = tool_location(OS.native);
    var out = try Buffer.init(std.testing.allocator, 256);
    defer out.deinit(std.testing.allocator);

    if (environment.user_config_path(&out, &native)) |_| {
        const suffix = if (OS.native == .windows) "\\tool\\tool.toml" else "/tool/tool.toml";

        try std.testing.expect(std.mem.endsWith(u8, out.const_slice(), suffix));
    } else |err| switch (err) {
        error.Overflow, error.Unset => try std.testing.expect(out.empty()),
    }

    var small = try Buffer.init(std.testing.allocator, 4);
    defer small.deinit(std.testing.allocator);

    if (environment.user_config_path(&small, &native)) |_| {
        return error.TestUnexpectedResult;
    } else |err| switch (err) {
        error.Overflow, error.Unset => {},
    }

    try std.testing.expect(small.empty());
}

test "an unset home is refused and an override counts only when named" {
    var environment_map: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment_map.deinit();

    try environment_map.put("TOOL_CONFIG", "/opt/override");

    const unnamed: Environment = .init(&environment_map, "");
    const named: Environment = .init(&environment_map, "TOOL_CONFIG");
    const linux = tool_location(.linux);
    var out = try Buffer.init(std.testing.allocator, 256);
    defer out.deinit(std.testing.allocator);

    try std.testing.expect(unnamed.override == null);
    try std.testing.expectError(error.Unset, unnamed.user_config_path(&out, &linux));
    try std.testing.expect(out.empty());
    try named.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/opt/override/tool/tool.toml", out.const_slice());
}

test "empty or relative xdg config home falls back to home and empty appdata is unset" {
    const gpa = std.testing.allocator;
    var out = try Buffer.init(gpa, 256);
    defer out.deinit(gpa);

    var environment_map: std.process.Environ.Map = .init(gpa);
    defer environment_map.deinit();

    try environment_map.put(home_variable, "/home/tester");
    try environment_map.put("XDG_CONFIG_HOME", "");
    try environment_map.put("APPDATA", "");
    try environment_map.put("TOOL_CONFIG", "");
    try environment_map.put("GIT_CONFIG_GLOBAL", "");

    const blank: Environment = .init(&environment_map, "TOOL_CONFIG");

    try std.testing.expectEqual(@as(?[]const u8, null), blank.application_data);
    try std.testing.expectEqual(@as(?[]const u8, null), blank.configuration_home);
    try std.testing.expectEqual(@as(?[]const u8, null), blank.override);
    try std.testing.expectEqualStrings("", blank.git_config_global.?);

    const linux = tool_location(.linux);

    try blank.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/home/tester/.config/tool/tool.toml", out.const_slice());

    const macos = tool_location(.macos);

    try blank.user_config_path(&out, &macos);
    try std.testing.expectEqualStrings(
        "/home/tester/Library/Application Support/tool/tool.toml",
        out.const_slice(),
    );

    const windows = tool_location(.windows);

    try std.testing.expectError(error.Unset, blank.user_config_path(&out, &windows));
    try std.testing.expect(out.empty());

    try environment_map.put("XDG_CONFIG_HOME", "relative/config");

    const relative: Environment = .init(&environment_map, "TOOL_CONFIG");

    try relative.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/home/tester/.config/tool/tool.toml", out.const_slice());
    try relative.user_config_path(&out, &macos);
    try std.testing.expectEqualStrings(
        "/home/tester/Library/Application Support/tool/tool.toml",
        out.const_slice(),
    );

    try environment_map.put(home_variable, "");

    const empty_home: Environment = .init(&environment_map, "TOOL_CONFIG");

    try std.testing.expectError(error.Unset, empty_home.user_config_path(&out, &linux));
    try std.testing.expect(out.empty());

    const literal: Environment = .{
        .application_data = "",
        .configuration_home = "relative/config",
        .home = "/home/tester",
        .override = "",
    };

    try literal.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/home/tester/.config/tool/tool.toml", out.const_slice());
    try std.testing.expectError(error.Unset, literal.user_config_path(&out, &windows));

    const trailing: Environment = .{
        .application_data = "C:\\Users\\tester\\AppData\\Roaming\\",
        .configuration_home = "/srv/config/",
        .home = "/home/tester/",
        .override = null,
    };

    try trailing.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/srv/config/tool/tool.toml", out.const_slice());
    try trailing.user_config_path(&out, &windows);
    try std.testing.expectEqualStrings(
        "C:\\Users\\tester\\AppData\\Roaming\\tool\\tool.toml",
        out.const_slice(),
    );

    const root_xdg: Environment = .{
        .application_data = null,
        .configuration_home = "/",
        .home = "/home/tester",
        .override = null,
    };

    try root_xdg.user_config_path(&out, &linux);
    try std.testing.expectEqualStrings("/tool/tool.toml", out.const_slice());
}

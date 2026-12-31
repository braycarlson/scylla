const std = @import("std");
const assert = std.debug.assert;
const Language = @import("../language.zig").Language;
const SourceType = @import("../language.zig").SourceType;
const file_read = @import("../path.zig").file_read;
const path_absolute = @import("../path.zig").path_absolute;

pub const Goal = enum {
    commonjs,
    module,
    script,
};

pub const PackageGoal = struct {
    fallback: Goal,
    goal: ?Goal,
};

pub const Grammar = struct {
    ambient: bool = false,
    dialect: Dialect,
    goal: Goal,
    module_extension: bool = false,
};

pub const Dialect = enum {
    javascript,
    tsx,
    typescript,

    pub fn grammar(dialect: Dialect, goal: Goal) Grammar {
        const result: Grammar = .{ .dialect = dialect, .goal = goal };

        assert(result.dialect == dialect);
        assert(result.goal == goal);

        return result;
    }

    pub fn allows_jsx(dialect: Dialect) bool {
        const result = dialect != .typescript;

        if (result) assert(dialect == .javascript or dialect == .tsx);

        return result;
    }

    pub fn is_tsx(dialect: Dialect) bool {
        const result = dialect == .tsx;

        if (result) assert(dialect.typed());

        return result;
    }

    pub fn typed(dialect: Dialect) bool {
        const result = dialect != .javascript;

        if (result) assert(dialect == .typescript or dialect == .tsx);

        return result;
    }

    pub fn name(dialect: Dialect) []const u8 {
        const result: []const u8 = switch (dialect) {
            .javascript => "javascript",
            .tsx => "tsx",
            .typescript => "typescript",
        };

        assert(result.len > 0);

        return result;
    }

    pub fn of_extension(extension: []const u8) ?Dialect {
        assert(extension.len <= std.math.maxInt(u32));

        const language = Language.of_extension(extension) orelse return null;
        const marked = std.mem.eql(u8, extension, "tsx");

        if (marked) assert(language == .typescript);

        return switch (language) {
            .javascript => .javascript,
            .typescript => if (marked) .tsx else .typescript,
            else => null,
        };
    }

    pub fn of_language(language: Language) Dialect {
        assert(language == .javascript or language == .typescript);

        const result: Dialect = if (language == .javascript) .javascript else .typescript;

        assert(result.typed() == (language == .typescript));

        return result;
    }
};

const JSONString = struct {
    content: []const u8,
    next: u32,
};

const package_directory_depth_max: u32 = 64;
const package_json_bytes_max: u32 = 1 << 18;
const package_path_bytes_max: u32 = 4_096;

pub fn package_goal_from_json(source: []const u8) ?Goal {
    assert(source.len <= std.math.maxInt(u32));

    var cursor: usize = 0;
    var depth: u32 = 0;
    var expect_key = false;

    for (0..source.len + 1) |_| {
        cursor = json_skip_space(source, cursor);
        if (cursor >= source.len) return null;

        const byte = source[cursor];

        switch (byte) {
            '{' => {
                depth += 1;
                expect_key = depth == 1;
                cursor += 1;
            },
            '}' => {
                if (depth == 0) return null;

                depth -= 1;
                expect_key = false;
                cursor += 1;
            },
            '[' => {
                depth += 1;
                expect_key = false;
                cursor += 1;
            },
            ']' => {
                if (depth == 0) return null;

                depth -= 1;
                expect_key = false;
                cursor += 1;
            },
            ',' => {
                expect_key = depth == 1;
                cursor += 1;
            },
            '"' => {
                const token = json_read_string(source, cursor) orelse return null;
                const is_top_key = depth == 1 and expect_key;

                cursor = token.next;

                if (is_top_key) {
                    expect_key = false;

                    if (std.mem.eql(u8, token.content, "type")) {
                        return json_read_type_value(source, cursor);
                    }
                }
            },
            else => {
                expect_key = false;
                cursor += 1;
            },
        }
    }

    return null;
}

pub fn package_goal_for_path(io: std.Io, path: []const u8) PackageGoal {
    assert(path.len > 0);
    assert(path.len <= std.math.maxInt(u32));

    if (SourceType.of_path(path)) |source_type| {
        switch (source_type.flavor) {
            .module, .stub_module => return .{ .fallback = .module, .goal = .module },
            .commonjs, .stub_commonjs => return .{ .fallback = .commonjs, .goal = .commonjs },
            else => {},
        }
    }

    var absolute_buffer: [package_path_bytes_max]u8 = undefined;

    const absolute = path_absolute(io, path, &absolute_buffer) orelse {
        return .{ .fallback = .script, .goal = null };
    };

    var current = std.Io.Dir.path.dirname(absolute) orelse {
        return .{ .fallback = .script, .goal = null };
    };
    var path_buffer: [package_path_bytes_max]u8 = undefined;
    var json_buffer: [package_json_bytes_max]u8 = undefined;

    for (0..package_directory_depth_max) |_| {
        const candidate = package_json_path(&path_buffer, current) orelse {
            return .{ .fallback = .script, .goal = null };
        };

        if (file_read(io, candidate, &json_buffer)) |content| {
            if (package_goal_from_json(content)) |goal| {
                return .{ .fallback = goal, .goal = goal };
            }

            return .{ .fallback = .commonjs, .goal = null };
        }

        const parent = std.Io.Dir.path.dirname(current) orelse break;
        if (std.mem.eql(u8, parent, current)) break;

        current = parent;
    }

    return .{ .fallback = .script, .goal = null };
}

fn json_skip_space(source: []const u8, start: usize) usize {
    assert(start <= source.len);

    var cursor = start;

    for (0..source.len - start) |_| {
        const byte = source[cursor];
        const blank = byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r';
        if (!blank) return cursor;

        cursor += 1;
    }

    assert(cursor <= source.len);

    return cursor;
}

fn json_read_string(source: []const u8, start: usize) ?JSONString {
    assert(start < source.len);
    assert(source[start] == '"');

    var cursor = start + 1;
    var escaped = false;

    for (0..source.len - start) |_| {
        if (cursor >= source.len) return null;

        const byte = source[cursor];

        if (escaped) {
            escaped = false;
            cursor += 1;

            continue;
        }

        if (byte == '\\') {
            escaped = true;
            cursor += 1;

            continue;
        }

        if (byte == '"') {
            return .{ .content = source[start + 1 .. cursor], .next = @intCast(cursor + 1) };
        }

        cursor += 1;
    }

    return null;
}

fn json_read_type_value(source: []const u8, start: usize) ?Goal {
    assert(start <= source.len);

    var cursor = json_skip_space(source, start);
    if (cursor >= source.len) return null;
    if (source[cursor] != ':') return null;

    cursor = json_skip_space(source, cursor + 1);
    if (cursor >= source.len) return null;
    if (source[cursor] != '"') return null;

    const value = json_read_string(source, cursor) orelse return null;

    if (std.mem.eql(u8, value.content, "module")) return .module;
    if (std.mem.eql(u8, value.content, "commonjs")) return .commonjs;
    return null;
}

fn package_json_path(buffer: *[package_path_bytes_max]u8, directory: []const u8) ?[]const u8 {
    assert(directory.len > 0);
    assert(buffer.len == package_path_bytes_max);

    const ends_separator = directory[directory.len - 1] == '/' or
        directory[directory.len - 1] == '\\';

    if (ends_separator) {
        return std.mem.print(buffer, "{s}package.json", .{directory}) catch |err| switch (err) {
            error.NoSpaceLeft => null,
        };
    }

    return std.mem.print(buffer, "{s}/package.json", .{directory}) catch |err| switch (err) {
        error.NoSpaceLeft => null,
    };
}

test "a dialect reads its extension" {
    try std.testing.expectEqual(Dialect.typescript, Dialect.of_extension("ts").?);
    try std.testing.expectEqual(Dialect.typescript, Dialect.of_extension("mts").?);
    try std.testing.expectEqual(Dialect.tsx, Dialect.of_extension("tsx").?);
    try std.testing.expectEqual(Dialect.javascript, Dialect.of_extension("js").?);
    try std.testing.expectEqual(null, Dialect.of_extension("py"));
    try std.testing.expectEqualStrings("tsx", Dialect.tsx.name());
    try std.testing.expect(Dialect.of_language(.typescript).typed());
    try std.testing.expect(!Dialect.of_language(.javascript).typed());
    try std.testing.expect(Dialect.of_extension("tsx").?.is_tsx());
    try std.testing.expect(Dialect.javascript.allows_jsx());
    try std.testing.expect(!Dialect.typescript.allows_jsx());
}

test "package json type resolves top-level module and commonjs goals" {
    try std.testing.expectEqual(
        @as(?Goal, .commonjs),
        package_goal_from_json("{\n  \"type\": \"commonjs\"\n}"),
    );
    try std.testing.expectEqual(
        @as(?Goal, .module),
        package_goal_from_json("{\"name\": \"a\", \"type\": \"module\"}"),
    );
    try std.testing.expectEqual(
        @as(?Goal, null),
        package_goal_from_json("{\"repository\": {\"type\": \"git\"}}"),
    );
    try std.testing.expectEqual(
        @as(?Goal, .commonjs),
        package_goal_from_json("{\"repository\": {\"type\": \"git\"}, \"type\": \"commonjs\"}"),
    );
    try std.testing.expectEqual(
        @as(?Goal, null),
        package_goal_from_json("{\"name\": \"pkg\", \"type\": \"unknown\"}"),
    );
}

test "package goal for path follows nearest package json and extensions" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try temporary.dir.createDirPath(io, "cjs/sub");
    try temporary.dir.writeFile(io, .{
        .data = "{\"type\":\"commonjs\"}",
        .sub_path = "cjs/package.json",
    });
    try temporary.dir.createDirPath(io, "mod/sub");

    try temporary.dir.writeFile(io, .{
        .data = "{\"type\":\"module\"}",
        .sub_path = "mod/package.json",
    });

    try temporary.dir.createDirPath(io, "none/sub");
    try temporary.dir.writeFile(
        io,
        .{ .data = "{\"repository\":{\"type\":\"git\"}}", .sub_path = "none/package.json" },
    );

    var root_buffer: [package_path_bytes_max]u8 = undefined;
    var path_buffer: [package_path_bytes_max]u8 = undefined;
    const root_length = try temporary.dir.realPath(io, &root_buffer);
    const root = root_buffer[0..root_length];
    const cjs_js = try std.mem.print(&path_buffer, "{s}/cjs/sub/a.js", .{root});

    try std.testing.expectEqual(
        PackageGoal{ .fallback = .commonjs, .goal = .commonjs },
        package_goal_for_path(io, cjs_js),
    );

    const cjs_mjs = try std.mem.print(&path_buffer, "{s}/cjs/sub/a.mjs", .{root});
    try std.testing.expectEqual(
        PackageGoal{ .fallback = .module, .goal = .module },
        package_goal_for_path(io, cjs_mjs),
    );

    const module_js = try std.mem.print(&path_buffer, "{s}/mod/sub/a.js", .{root});
    try std.testing.expectEqual(
        PackageGoal{ .fallback = .module, .goal = .module },
        package_goal_for_path(io, module_js),
    );

    const module_cjs = try std.mem.print(&path_buffer, "{s}/mod/sub/a.cjs", .{root});
    try std.testing.expectEqual(
        PackageGoal{ .fallback = .commonjs, .goal = .commonjs },
        package_goal_for_path(io, module_cjs),
    );

    const none_js = try std.mem.print(&path_buffer, "{s}/none/sub/a.js", .{root});
    try std.testing.expectEqual(
        PackageGoal{ .fallback = .commonjs, .goal = null },
        package_goal_for_path(io, none_js),
    );
}

test "package goal for a relative path follows the package json above it" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try temporary.dir.createDirPath(io, "cjs/sub");
    try temporary.dir.writeFile(io, .{
        .data = "{\"type\":\"module\"}",
        .sub_path = "package.json",
    });
    try temporary.dir.writeFile(io, .{
        .data = "{\"type\":\"commonjs\"}",
        .sub_path = "cjs/package.json",
    });

    var absolute_buffer: [package_path_bytes_max]u8 = undefined;
    var working_buffer: [package_path_bytes_max]u8 = undefined;
    var path_buffer: [package_path_bytes_max]u8 = undefined;
    const absolute = absolute_buffer[0..try temporary.dir.realPath(io, &absolute_buffer)];
    const working = working_buffer[0..try std.process.currentPath(io, &working_buffer)];
    const inside = std.mem.startsWith(u8, absolute, working);

    try std.testing.expect(inside);

    const relative = absolute[working.len + 1 ..];
    const commonjs: PackageGoal = .{ .fallback = .commonjs, .goal = .commonjs };
    const module: PackageGoal = .{ .fallback = .module, .goal = .module };

    const Case = struct {
        expected: PackageGoal,
        suffix: []const u8,
    };

    const cases = [_]Case{
        .{ .expected = commonjs, .suffix = "cjs/sub/a.js" },
        .{ .expected = commonjs, .suffix = "cjs/a.js" },
        .{ .expected = module, .suffix = "a.js" },
        .{ .expected = module, .suffix = "cjs/../a.js" },
    };

    for (cases) |case| {
        errdefer std.debug.print("case failed: {s}\n", .{case.suffix});

        const plain = try std.mem.print(&path_buffer, "{s}/{s}", .{ relative, case.suffix });

        try std.testing.expectEqual(case.expected, package_goal_for_path(io, plain));

        const dotted = try std.mem.print(&path_buffer, "./{s}/{s}", .{ relative, case.suffix });

        try std.testing.expectEqual(case.expected, package_goal_for_path(io, dotted));
    }

    const same = package_goal_for_path(io, "./a.js");

    try std.testing.expectEqual(same, package_goal_for_path(io, "a.js"));
}

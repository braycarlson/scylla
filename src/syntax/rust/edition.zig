const std = @import("std");
const assert = std.debug.assert;
const Manifest = @import("manifest.zig").Manifest;
const file_read = @import("../path.zig").file_read;
const path_absolute = @import("../path.zig").path_absolute;
const path_bytes_max = @import("../path.zig").path_bytes_max;

pub const Edition = enum(u8) {
    r2015,
    r2018,
    r2021,
    r2024,

    pub const default: Edition = .r2024;

    pub fn at_least(edition: *const Edition, other: Edition) bool {
        const result = edition.year() >= other.year();

        assert(result == (@backingInt(edition.*) >= @backingInt(other)));
        if (edition.* == other) assert(result);

        return result;
    }

    pub fn from_cargo_toml(content: []const u8) ?Edition {
        assert(content.len <= std.math.maxInt(u32));

        const manifest: Manifest = .parse(content);
        if (!manifest.has_package) return manifest.workspace_edition;

        return switch (manifest.edition) {
            .absent => .r2015,
            .inherited => manifest.workspace_edition,
            .known => |edition| edition,
            .unknown => .default,
        };
    }

    pub fn from_directive(source: []const u8) ?Edition {
        assert(source.len <= std.math.maxInt(u32));

        var lines = std.mem.splitScalar(u8, source, '\n');

        for (0..directive_lines_max) |_| {
            const raw = lines.next() orelse break;
            const line = std.mem.trim(u8, raw, " \t\r");

            if (line.len == 0) continue;
            if (!std.mem.startsWith(u8, line, "//")) break;

            if (directive_edition_line(line)) |found| return found;
        }

        return null;
    }

    pub fn name(edition: Edition) []const u8 {
        const result: []const u8 = switch (edition) {
            .r2015 => "2015",
            .r2018 => "2018",
            .r2021 => "2021",
            .r2024 => "2024",
        };

        assert(result.len == 4);
        assert(result[0] == '2');

        return result;
    }

    pub fn parse(text: []const u8) ?Edition {
        assert(text.len <= std.math.maxInt(u32));

        if (std.mem.eql(u8, text, "2015")) return .r2015;
        if (std.mem.eql(u8, text, "2018")) return .r2018;
        if (std.mem.eql(u8, text, "2021")) return .r2021;
        if (std.mem.eql(u8, text, "2024")) return .r2024;
        return null;
    }

    pub fn resolve_file(
        io: std.Io,
        root: ?[]const u8,
        options: *const struct { name_path: []const u8, source: []const u8 },
    ) Edition {
        if (root) |held| assert(held.len > 0);
        assert(options.name_path.len > 0);
        assert(options.source.len <= std.math.maxInt(u32));

        if (from_directive(options.source)) |found| return found;

        const base = root orelse return .default;
        var path_buffer: [path_bytes_max]u8 = undefined;

        const path = std.mem.print(
            &path_buffer,
            "{s}/{s}",
            .{ base, options.name_path },
        ) catch |err| switch (err) {
            error.NoSpaceLeft => return .default,
        };

        return edition_above(io, &.{ .floor = base.len + 1, .path = path });
    }

    pub fn resolve_path(
        io: std.Io,
        options: *const struct { path: []const u8, source: []const u8 },
    ) Edition {
        assert(options.path.len > 0);
        assert(options.source.len <= std.math.maxInt(u32));

        if (from_directive(options.source)) |found| return found;

        var path_buffer: [path_bytes_max]u8 = undefined;
        const absolute = path_absolute(io, options.path, &path_buffer) orelse return .default;

        return edition_above(io, &.{ .floor = 0, .path = absolute });
    }

    pub fn year(edition: Edition) u16 {
        const result: u16 = switch (edition) {
            .r2015 => 2015,
            .r2018 => 2018,
            .r2021 => 2021,
            .r2024 => 2024,
        };

        assert(result >= 2015);
        assert(result <= 2024);

        return result;
    }
};

const Ascent = struct {
    floor: usize,
    path: []const u8,
};

const directive_lines_max: u32 = 16;
const directory_depth_max: u32 = 128;
const manifest_bytes_max: u32 = 1 << 18;

fn directive_edition_line(line: []const u8) ?Edition {
    assert(std.mem.startsWith(u8, line, "//"));

    const after = std.mem.trimStart(u8, line[2..], " \t");

    if (Edition.parse(after)) |found| return found;

    const prefixed = if (std.mem.startsWith(u8, after, "@"))
        std.mem.trimStart(u8, after[1..], " \t")
    else
        after;

    if (!std.mem.startsWith(u8, prefixed, "edition")) return null;

    const tail = std.mem.trimStart(u8, prefixed["edition".len..], " \t");
    if (tail.len == 0) return null;
    if (tail[0] != ':') return null;

    const value = std.mem.trimStart(u8, tail[1..], " \t");
    if (value.len < 4) return null;

    if (value.len > 4) {
        if (std.ascii.isAlphanumeric(value[4])) return null;
    }

    return Edition.parse(value[0..4]);
}

fn edition_above(io: std.Io, ascent: *const Ascent) Edition {
    assert(ascent.path.len > 0);
    assert(ascent.floor <= ascent.path.len);

    var buffer: [manifest_bytes_max]u8 = undefined;
    var directory = std.Io.Dir.path.dirname(ascent.path) orelse return .default;
    var inheriting: ?[]const u8 = null;

    for (0..directory_depth_max) |_| {
        if (directory.len <= ascent.floor) {
            if (ascent.floor > 0) return .default;
        }

        if (manifest_in(io, &.{ .directory = directory, .member = "." }, &buffer)) |manifest| {
            if (inheriting == null) {
                if (edition_own(&manifest)) |edition| return edition;
                if (manifest.has_package) inheriting = directory;
            }

            if (inheriting) |package| {
                const place: Manifest.Place = .{ .directory = directory, .package = package };
                const holds = manifest.has_workspace and !manifest.excludes(&place);
                if (holds) return manifest.workspace_edition orelse .default;

                if (manifest.workspace_path) |member| {
                    const held = manifest_in(
                        io,
                        &.{ .directory = directory, .member = member },
                        &buffer,
                    ) orelse return .default;

                    return held.workspace_edition orelse .default;
                }
            }
        }

        directory = std.Io.Dir.path.dirname(directory) orelse return .default;
    }

    return .default;
}

fn edition_own(manifest: *const Manifest) ?Edition {
    if (!manifest.has_package) return manifest.workspace_edition;

    return switch (manifest.edition) {
        .absent => .r2015,
        .inherited => null,
        .known => |edition| edition,
        .unknown => .default,
    };
}

fn manifest_in(
    io: std.Io,
    place: *const struct { directory: []const u8, member: []const u8 },
    buffer: *[manifest_bytes_max]u8,
) ?Manifest {
    assert(place.directory.len > 0);
    assert(place.member.len > 0);

    var path_buffer: [path_bytes_max]u8 = undefined;
    const absolute = std.Io.Dir.path.isAbsolute(place.member);

    const path = (if (absolute)
        std.mem.print(&path_buffer, "{s}/Cargo.toml", .{place.member})
    else
        std.mem.print(
            &path_buffer,
            "{s}/{s}/Cargo.toml",
            .{ place.directory, place.member },
        )) catch |err| switch (err) {
        error.NoSpaceLeft => return null,
    };

    const content = file_read(io, path, buffer) orelse return null;

    assert(content.len <= buffer.len);

    return .parse(content);
}

test "edition ordering and names match Rust editions" {
    try std.testing.expectEqual(Edition.r2024, Edition.default);
    try std.testing.expect(Edition.r2024.at_least(.r2024));
    try std.testing.expect(Edition.r2024.at_least(.r2021));
    try std.testing.expect(Edition.r2021.at_least(.r2018));
    try std.testing.expect(!Edition.r2015.at_least(.r2018));
    try std.testing.expect(!Edition.r2018.at_least(.r2021));
    try std.testing.expect(!Edition.r2021.at_least(.r2024));
    try std.testing.expectEqualStrings("2015", Edition.r2015.name());
    try std.testing.expectEqualStrings("2018", Edition.r2018.name());
    try std.testing.expectEqualStrings("2021", Edition.r2021.name());
    try std.testing.expectEqualStrings("2024", Edition.r2024.name());
    try std.testing.expectEqual(
        @as(?Edition, .r2015),
        Edition.from_directive("// 2015\nfn f() {}"),
    );
    try std.testing.expectEqual(
        @as(?Edition, .r2021),
        Edition.from_directive("//@ edition: 2021\n#\"foo\""),
    );
    try std.testing.expectEqual(
        @as(?Edition, .r2018),
        Edition.from_directive("//@ edition:2018..2024\n"),
    );
    try std.testing.expectEqual(@as(?Edition, null), Edition.from_directive("fn f() {}\n"));
    try std.testing.expectEqual(
        @as(?Edition, .r2021),
        Edition.from_cargo_toml("[package]\nname = \"x\"\nedition = \"2021\"\n"),
    );
    try std.testing.expectEqual(
        @as(?Edition, .r2021),
        Edition.from_cargo_toml("[workspace.package]\nedition = '2021'\n"),
    );
    try std.testing.expectEqual(
        @as(?Edition, null),
        Edition.from_cargo_toml("[package]\nedition.workspace = true\n"),
    );
    try std.testing.expectEqual(
        @as(?Edition, .r2015),
        Edition.from_cargo_toml("[package]\nname = \"x\"\n[workspace.package]\nedition = '2021'\n"),
    );
    try std.testing.expectEqual(
        @as(?Edition, null),
        Edition.from_cargo_toml("[dependencies]\nedition = \"2015\"\n"),
    );
}

test "a manifest above a file gives the edition cargo gives" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const io = std.testing.io;
    const filler: [20_000]u8 = @splat('#');
    const long = "[package]\nname = 'a'\n" ++ filler ++ "\nedition = '2018'\n";
    const cases = [_]struct { content: []const u8, edition: Edition, path: []const u8 }{
        .{
            .content = "[workspace]\n[workspace.package]\nedition = '2021'\n",
            .edition = .r2021,
            .path = "ws",
        },
        .{ .content = "[package]\nname = 'a'\n", .edition = .r2015, .path = "ws/absent" },
        .{
            .content = "[package]\nedition.workspace = true\n",
            .edition = .r2021,
            .path = "ws/inherits",
        },
        .{
            .content = "[package]\nedition.workspace = true\n",
            .edition = .r2021,
            .path = "ws/absent/nested",
        },
        .{
            .content = "[package]\nworkspace = '../ws'\nedition = { workspace = true }\n",
            .edition = .r2021,
            .path = "pointed",
        },
        .{ .content = long, .edition = .r2018, .path = "long" },
        .{
            .content = "[package]\nedition.workspace = true\n" ++
                "[workspace.package]\nedition = '2018'\n",
            .edition = .r2018,
            .path = "ws/root",
        },
        .{ .content = "[package]\nedition = '2027'\n", .edition = .default, .path = "newer" },
        .{
            .content = "[workspace]\nexclude = ['./out/', 'cut']\n" ++
                "members = ['cut/in', 'cutter']\n[workspace.package]\nedition = '2018'\n",
            .edition = .r2018,
            .path = "ws/mid",
        },
        .{
            .content = "[package]\nedition.workspace = true\n",
            .edition = .r2021,
            .path = "ws/mid/out/a",
        },
        .{
            .content = "[package]\nedition.workspace = true\n",
            .edition = .r2021,
            .path = "ws/mid/cut",
        },
        .{
            .content = "[package]\nedition.workspace = true\n",
            .edition = .r2018,
            .path = "ws/mid/cut/in",
        },
        .{
            .content = "[package]\nedition.workspace = true\n",
            .edition = .r2018,
            .path = "ws/mid/cutter",
        },
    };

    var path_buffer: [path_bytes_max]u8 = undefined;
    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];

    for (cases) |case| {
        const source = try std.mem.print(&path_buffer, "{s}/src", .{case.path});

        try temporary.dir.createDirPath(io, source);

        const manifest = try std.mem.print(&path_buffer, "{s}/Cargo.toml", .{case.path});

        try temporary.dir.writeFile(io, .{ .data = case.content, .sub_path = manifest });
    }

    for (cases) |case| {
        const name = try std.mem.print(&path_buffer, "{s}/src/lib.rs", .{case.path});

        try std.testing.expectEqual(
            case.edition,
            Edition.resolve_file(io, root, &.{ .name_path = name, .source = "" }),
        );

        const path = try std.mem.print(&path_buffer, "{s}/{s}/src/lib.rs", .{ root, case.path });

        try std.testing.expectEqual(
            case.edition,
            Edition.resolve_path(io, &.{ .path = path, .source = "" }),
        );

        try std.testing.expectEqual(
            Edition.r2015,
            Edition.resolve_path(io, &.{ .path = path, .source = "// 2015\n" }),
        );
    }
}

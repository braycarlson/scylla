const std = @import("std");
const assert = std.debug.assert;
const Edition = @import("edition.zig").Edition;

pub const Manifest = struct {
    edition: Field = .absent,
    has_package: bool = false,
    has_workspace: bool = false,
    workspace_edition: ?Edition = null,
    workspace_exclude: ?[]const u8 = null,
    workspace_members: ?[]const u8 = null,
    workspace_path: ?[]const u8 = null,

    pub const Field = union(enum) {
        absent,
        inherited,
        known: Edition,
        unknown,
    };

    pub const Place = struct {
        directory: []const u8,
        package: []const u8,
    };

    pub fn excludes(manifest: *const Manifest, place: *const Place) bool {
        assert(manifest.has_workspace);
        assert(std.mem.startsWith(u8, place.package, place.directory));

        const excluded = manifest.workspace_exclude orelse return false;
        if (!covers(excluded, place)) return false;

        const members = manifest.workspace_members orelse return true;
        return !covers(members, place);
    }

    pub fn parse(content: []const u8) Manifest {
        assert(content.len <= std.math.maxInt(u32));

        const mark = "\xef\xbb\xbf";
        var scanner: Scanner = .{ .content = content };
        var manifest: Manifest = .{};

        if (std.mem.startsWith(u8, content, mark)) scanner.cursor = mark.len;

        for (0..content.len + 1) |_| {
            const entry = scanner.next() orelse break;

            manifest.record(&entry);
        }

        assert(scanner.cursor <= content.len);

        return manifest;
    }

    fn record(manifest: *Manifest, entry: *const Entry) void {
        assert(entry.keys.len > 0);
        assert(entry.keys.len <= keys_max);

        const root = entry.keys[0];

        if (is_package(root)) {
            manifest.has_package = true;

            const path = entry.keys[1..];

            if (is_path(&.{ .keys = path, .path = &.{"edition"} })) {
                if (entry.value == .table) return;

                manifest.edition = edition_field_of(&entry.value);
            } else if (is_path(&.{ .keys = path, .path = &.{ "edition", "workspace" } })) {
                if (entry.value == .bare) {
                    if (std.mem.eql(u8, entry.value.bare, "true")) manifest.edition = .inherited;
                }
            } else if (is_path(&.{ .keys = path, .path = &.{"workspace"} })) {
                if (entry.value == .string) manifest.workspace_path = entry.value.string;
            } else {
                return;
            }
        } else if (std.mem.eql(u8, root, "workspace")) {
            manifest.workspace_record(entry);
        } else {
            return;
        }
    }

    fn workspace_record(manifest: *Manifest, entry: *const Entry) void {
        assert(entry.keys.len > 0);
        assert(std.mem.eql(u8, entry.keys[0], "workspace"));

        const path = entry.keys[1..];

        manifest.has_workspace = true;

        switch (entry.value) {
            .bare, .table => {},
            .list => |list| {
                if (is_path(&.{ .keys = path, .path = &.{"exclude"} })) {
                    manifest.workspace_exclude = list;
                }

                if (is_path(&.{ .keys = path, .path = &.{"members"} })) {
                    manifest.workspace_members = list;
                }
            },
            .string => |text| {
                if (!is_path(&.{ .keys = path, .path = &.{ "package", "edition" } })) return;

                manifest.workspace_edition = Edition.parse(text) orelse .default;
            },
        }

        assert(manifest.has_workspace);
    }
};

const Entry = struct {
    keys: []const []const u8,
    value: Value,
};

const Scanner = struct {
    content: []const u8,
    count: u32 = 0,
    cursor: usize = 0,
    header: u32 = 0,
    keys: [keys_max][]const u8 = undefined,
    table_count: u32 = 0,
    tables: [tables_max]u32 = undefined,

    fn array_skip(scanner: *Scanner) void {
        assert(scanner.cursor < scanner.content.len);
        assert(scanner.content[scanner.cursor] == '[' or scanner.content[scanner.cursor] == '{');

        var depth: u32 = 0;

        for (0..scanner.content.len + 1) |_| {
            const byte = scanner.peek() orelse return;

            switch (byte) {
                '"', '\'' => {
                    _ = scanner.string();
                    continue;
                },
                '#' => {
                    scanner.line_skip();
                    continue;
                },
                '[', '{' => depth += 1,
                ']', '}' => depth -= 1,
                else => {},
            }

            scanner.cursor += 1;

            if (depth == 0) return;
        }
    }

    fn bare(scanner: *Scanner) []const u8 {
        const start = scanner.cursor;

        assert(start <= scanner.content.len);

        const rest = scanner.content[start..];

        scanner.cursor += std.mem.findAny(u8, rest, " \t\r\n,}#") orelse rest.len;

        assert(scanner.cursor >= start);

        return scanner.content[start..scanner.cursor];
    }

    fn blank_skip(scanner: *Scanner) void {
        assert(scanner.cursor <= scanner.content.len);

        for (0..scanner.content.len + 1) |_| {
            const byte = scanner.peek() orelse break;

            switch (byte) {
                ' ', '\t', '\r', '\n' => scanner.cursor += 1,
                '#' => scanner.line_skip(),
                else => return,
            }
        }

        assert(scanner.cursor == scanner.content.len);
    }

    fn entry(scanner: *const Scanner, value: *const Value) Entry {
        assert(scanner.count > 0);
        assert(scanner.header <= scanner.count);

        return .{ .keys = scanner.keys[0..@min(scanner.count, keys_max)], .value = value.* };
    }

    fn header_read(scanner: *Scanner) bool {
        assert(scanner.table_count == 0);
        assert(scanner.content[scanner.cursor] == '[');

        const rest = scanner.content[scanner.cursor..];

        scanner.count = 0;
        scanner.cursor += if (std.mem.startsWith(u8, rest, "[[")) 2 else 1;

        const named = scanner.keys_read();

        scanner.header = scanner.count;
        scanner.line_skip();

        return named;
    }

    fn keys_read(scanner: *Scanner) bool {
        assert(scanner.cursor <= scanner.content.len);

        for (0..scanner.content.len + 1) |_| {
            scanner.space_skip();

            const byte = scanner.peek() orelse return false;
            const key = if (is_quote(byte)) scanner.string() else scanner.name();
            if (key.len == 0) return false;
            if (scanner.count < keys_max) scanner.keys[scanner.count] = key;

            scanner.count += 1;
            scanner.space_skip();

            if (scanner.peek() != '.') return true;

            scanner.cursor += 1;
        }

        return false;
    }

    fn line_skip(scanner: *Scanner) void {
        assert(scanner.cursor <= scanner.content.len);

        const rest = scanner.content[scanner.cursor..];

        scanner.cursor += std.mem.findScalar(u8, rest, '\n') orelse rest.len;

        assert(scanner.cursor <= scanner.content.len);
    }

    fn name(scanner: *Scanner) []const u8 {
        const start = scanner.cursor;

        assert(start <= scanner.content.len);

        for (0..scanner.content.len + 1) |_| {
            const byte = scanner.peek() orelse break;
            const named = std.ascii.isAlphanumeric(byte) or byte == '-' or byte == '_';
            if (!named) break;

            scanner.cursor += 1;
        }

        return scanner.content[start..scanner.cursor];
    }

    fn next(scanner: *Scanner) ?Entry {
        assert(scanner.table_count <= tables_max);
        assert(scanner.cursor <= scanner.content.len);

        for (0..scanner.content.len + 1) |_| {
            scanner.blank_skip();

            const byte = scanner.peek() orelse return null;
            const nested = scanner.table_count > 0;
            const closes = nested and byte == '}';
            const opens = !nested and byte == '[';
            const passes = closes or (nested and byte == ',');

            if (closes) scanner.table_count -= 1;

            if (passes) {
                scanner.cursor += 1;
                continue;
            }

            if (opens) {
                if (scanner.header_read()) return scanner.entry(&.table);

                continue;
            }

            if (scanner.pair_read()) |value| return scanner.entry(&value);
        }

        return null;
    }

    fn pair_read(scanner: *Scanner) ?Value {
        assert(scanner.cursor < scanner.content.len);

        const nested = scanner.table_count > 0;

        scanner.count = if (nested) scanner.tables[scanner.table_count - 1] else scanner.header;

        const keyed = scanner.keys_read() and scanner.peek() == '=';

        if (!keyed) {
            scanner.line_skip();
            return null;
        }

        scanner.cursor += 1;
        scanner.space_skip();

        const byte = scanner.peek() orelse return null;

        if (is_quote(byte)) return .{ .string = scanner.string() };

        if (byte == '{') {
            if (scanner.table_count < tables_max) {
                scanner.tables[scanner.table_count] = scanner.count;
                scanner.table_count += 1;
                scanner.cursor += 1;

                return .table;
            }
        }

        const start = scanner.cursor;

        switch (byte) {
            '[', '{' => scanner.array_skip(),
            else => return .{ .bare = scanner.bare() },
        }

        return .{ .list = scanner.content[start..scanner.cursor] };
    }

    fn peek(scanner: *const Scanner) ?u8 {
        assert(scanner.cursor <= scanner.content.len);

        if (scanner.cursor == scanner.content.len) return null;
        return scanner.content[scanner.cursor];
    }

    fn space_skip(scanner: *Scanner) void {
        assert(scanner.cursor <= scanner.content.len);

        for (0..scanner.content.len + 1) |_| {
            switch (scanner.peek() orelse return) {
                ' ', '\t' => scanner.cursor += 1,
                else => return,
            }
        }
    }

    fn string(scanner: *Scanner) []const u8 {
        const quote = scanner.content[scanner.cursor];
        const fence: []const u8 = if (quote == '"') "\"\"\"" else "'''";
        const fenced = std.mem.startsWith(u8, scanner.content[scanner.cursor..], fence);
        const close = if (fenced) fence else fence[0..1];

        assert(quote == '"' or quote == '\'');

        scanner.cursor += close.len;

        const start = scanner.cursor;

        for (0..scanner.content.len + 1) |_| {
            const byte = scanner.peek() orelse break;
            const rest = scanner.content[scanner.cursor..];

            if (std.mem.startsWith(u8, rest, close)) {
                const text = scanner.content[start..scanner.cursor];

                scanner.cursor += close.len;

                return if (fenced) std.mem.trimStart(u8, text, "\r\n") else text;
            }

            const ends = byte == '\n' and !fenced;
            if (ends) break;

            const escaped = byte == '\\' and quote == '"' and rest.len > 1;

            scanner.cursor += if (escaped) 2 else 1;
        }

        return scanner.content[start..scanner.cursor];
    }
};

const Value = union(enum) {
    bare: []const u8,
    list: []const u8,
    string: []const u8,
    table,
};

const keys_max: u32 = 8;
const tables_max: u32 = 8;

fn covers(list: []const u8, place: *const Manifest.Place) bool {
    assert(list.len > 0);
    assert(place.package.len >= place.directory.len);

    var scanner: Scanner = .{ .content = list, .cursor = 1 };

    for (0..list.len) |_| {
        scanner.blank_skip();

        const byte = scanner.peek() orelse return false;

        if (is_quote(byte)) {
            if (is_under(place, scanner.string())) return true;
        } else if (byte == ',') {
            scanner.cursor += 1;
        } else {
            return false;
        }
    }

    return false;
}

fn edition_field_of(value: *const Value) Manifest.Field {
    assert(value.* != .table);

    if (value.* != .string) return .unknown;

    const edition = Edition.parse(value.string) orelse return .unknown;

    assert(std.mem.eql(u8, edition.name(), value.string));

    return .{ .known = edition };
}

fn is_package(key: []const u8) bool {
    assert(key.len > 0);

    if (std.mem.eql(u8, key, "package")) return true;
    return std.mem.eql(u8, key, "project");
}

fn is_path(options: *const struct { keys: []const []const u8, path: []const []const u8 }) bool {
    assert(options.path.len > 0);
    assert(options.keys.len < keys_max);

    if (options.keys.len != options.path.len) return false;

    for (options.keys, options.path) |key, wanted| {
        if (!std.mem.eql(u8, key, wanted)) return false;
    }

    return true;
}

fn is_quote(byte: u8) bool {
    return switch (byte) {
        '"', '\'' => true,
        else => false,
    };
}

fn is_under(place: *const Manifest.Place, above: []const u8) bool {
    assert(place.package.len >= place.directory.len);
    assert(above.len <= std.math.maxInt(u32));

    const absolute = std.Io.Dir.path.isAbsolute(above);
    const member = if (absolute) place.package else place.package[place.directory.len..];
    var held = std.Io.Dir.path.componentIterator(member);
    var wanted = std.Io.Dir.path.componentIterator(above);

    for (0..above.len + 1) |_| {
        const part = wanted.next() orelse return true;
        if (std.mem.eql(u8, part.name, ".")) continue;

        const own = held.next() orelse return false;
        if (!std.mem.eql(u8, own.name, part.name)) return false;
    }

    return false;
}

test "a manifest reads its package edition as cargo does" {
    const cases = [_]struct { content: []const u8, edition: Manifest.Field }{
        .{ .content = "[package]\nname = 'a'\n", .edition = .absent },
        .{ .content = "[project]\nedition = '2018'\n", .edition = .{ .known = .r2018 } },
        .{ .content = "package.edition = '2018'\n", .edition = .{ .known = .r2018 } },
        .{
            .content = "package = { name = 'a', edition = '2018' }\n",
            .edition = .{ .known = .r2018 },
        },
        .{
            .content = "\xef\xbb\xbf[ package ] # c\r\n\"edition\" = \"\"\"2018\"\"\" # 2021\r\n",
            .edition = .{ .known = .r2018 },
        },
        .{
            .content = "[package]\ndescription = \"\"\"\n[package]\nedition = \"2024\"\n\"\"\"\n",
            .edition = .absent,
        },
        .{
            .content = "[package]\nkeywords = ['x', # ]\n '\\', \"\\\"]\"]\nedition = '2018'\n",
            .edition = .{ .known = .r2018 },
        },
        .{ .content = "[package]\nedition = { workspace = true }\n", .edition = .inherited },
        .{ .content = "[package]\nedition.workspace = true\n", .edition = .inherited },
        .{ .content = "[package.edition]\nworkspace = true\n", .edition = .inherited },
        .{ .content = "[package.metadata]\nedition = '2021'\n", .edition = .absent },
        .{ .content = "[package]\n[lib]\nedition = '2021'\n", .edition = .absent },
        .{ .content = "[package]\nedition = 2021\n", .edition = .unknown },
        .{ .content = "[package]\nedition = '2027'\n", .edition = .unknown },
        .{ .content = "[package]\n= 1\nedition = '2015'", .edition = .{ .known = .r2015 } },
    };

    for (cases) |case| {
        const manifest: Manifest = .parse(case.content);

        try std.testing.expect(manifest.has_package);
        try std.testing.expect(!manifest.has_workspace);
        try std.testing.expectEqual(case.edition, manifest.edition);
    }
}

test "a manifest keeps the workspace apart from the package" {
    const nested: Manifest = .parse("workspace = { package = { edition = '2021' } }\n");
    const member: Manifest = .parse("[package]\nworkspace = '../up'\nedition.workspace = true\n");

    try std.testing.expect(!nested.has_package);
    try std.testing.expect(nested.has_workspace);
    try std.testing.expectEqual(Edition.r2021, nested.workspace_edition.?);
    try std.testing.expect(!member.has_workspace);
    try std.testing.expectEqualStrings("../up", member.workspace_path.?);
    try std.testing.expectEqual(Manifest.Field.inherited, member.edition);

    const root: Manifest = .parse(
        "[package]\nname = 'a'\n[workspace]\n[workspace.package]\nedition = '2018'\n",
    );

    try std.testing.expect(root.has_package);
    try std.testing.expect(root.has_workspace);
    try std.testing.expectEqual(Manifest.Field.absent, root.edition);
    try std.testing.expectEqual(Edition.r2018, root.workspace_edition.?);
}

test "a workspace excludes the packages cargo excludes" {
    const cases = [_]struct { excluded: bool, lists: []const u8 }{
        .{ .excluded = false, .lists = "" },
        .{ .excluded = false, .lists = "exclude = []" },
        .{ .excluded = true, .lists = "exclude = ['inner/x']" },
        .{ .excluded = true, .lists = "exclude = [\n  'a', # ]\n  \"./inner/x/\",\n]" },
        .{ .excluded = true, .lists = "exclude = ['inner']" },
        .{ .excluded = true, .lists = "exclude = ['']" },
        .{ .excluded = true, .lists = "exclude = ['inner//x']" },
        .{ .excluded = true, .lists = "exclude = ['/ws/inner/x']" },
        .{ .excluded = false, .lists = "exclude = ['inner/xy', 'inne', 'x', '/inner/x']" },
        .{ .excluded = false, .lists = "exclude = ['inner']\nmembers = ['inner/x']" },
        .{ .excluded = true, .lists = "exclude = ['inner']\nmembers = ['inner/*']" },
    };

    for (cases) |case| {
        var buffer: [256]u8 = undefined;
        const content = try std.mem.print(&buffer, "[workspace]\n{s}\n", .{case.lists});
        const manifest: Manifest = .parse(content);
        const place: Manifest.Place = .{ .directory = "/ws", .package = "/ws/inner/x" };

        try std.testing.expectEqual(case.excluded, manifest.excludes(&place));
    }
}

test "a manifest scan ends on every cut of a manifest" {
    const content = "[package]\nedition = { workspace = true }\n" ++
        "k = [\"a\\\"]\", { b = '''c''' }]\n" ++
        "[[bin]]\nname = 'b' # c\n[workspace.package]\nedition = \"\"\"\n2021\"\"\"\n" ++
        "[workspace]\nexclude = ['a', # b\n \"b/c\"]\n";
    const place: Manifest.Place = .{ .directory = "/ws", .package = "/ws/b/c" };

    for (0..content.len + 1) |cut| {
        const manifest: Manifest = .parse(content[0..cut]);

        if (cut < "[p".len) try std.testing.expect(!manifest.has_package);
        if (!manifest.has_workspace) continue;
        if (manifest.excludes(&place)) try std.testing.expect(manifest.workspace_exclude != null);
    }

    const whole: Manifest = .parse(content);

    try std.testing.expectEqual(Manifest.Field.inherited, whole.edition);
    try std.testing.expectEqual(Edition.r2021, whole.workspace_edition.?);
    try std.testing.expect(whole.excludes(&place));
}

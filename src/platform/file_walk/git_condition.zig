const std = @import("std");
const assert = std.debug.assert;
const path = @import("../path.zig");
const pattern = @import("pattern.zig");
const GitRepository = @import("git_repository.zig");
const Text = @import("git_config.zig").Text;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const path_bytes_max = path.platform.path_bytes_max;

pub const Condition = union(enum) {
    branch: []const u8,
    directory: Directory,
    remote: []const u8,
    unknown,
};

pub const Directory = struct {
    folded: bool,
    pattern: []const u8,
};

pub const Place = struct {
    repository: *const GitRepository,
    source: ?[]const u8,
    working: ?[]const u8,
};

const Located = struct {
    folded: bool,
    literal: u32,
    pattern: Text,

    fn matches(located: *const Located, directory: []const u8) bool {
        assert(directory.len > 0);
        assert(located.literal <= located.pattern.length);

        var subject: Text = .empty;

        separated_push(&subject, directory);

        if (located.folded) fold(&subject);

        const held = located.pattern.slice();
        const text = subject.slice();

        if (text.len < located.literal) return false;
        if (!std.mem.eql(u8, held[0..located.literal], text[0..located.literal])) return false;

        return pattern.matches_once(&.{
            .pattern = held[located.literal..],
            .subject = text[located.literal..],
        });
    }
};

const branch_prefix = "onbranch:";
const directory_folded_prefix = "gitdir/i:";
const directory_prefix = "gitdir:";
const name_prefix = "includeif.";
const name_suffix = ".path";
const remote_prefix = "hasconfig:remote.*.url:";

pub fn condition_of(name: []const u8) ?Condition {
    assert(name.len <= std.math.maxInt(u32));

    if (!std.mem.startsWith(u8, name, name_prefix)) return null;

    const rest = name[name_prefix.len..];
    if (!std.mem.endsWith(u8, rest, name_suffix)) return null;

    const held = rest[0 .. rest.len - name_suffix.len];

    if (std.mem.startsWith(u8, held, branch_prefix)) {
        return .{ .branch = held[branch_prefix.len..] };
    }

    if (std.mem.startsWith(u8, held, directory_prefix)) {
        return .{ .directory = .{
            .folded = false,
            .pattern = held[directory_prefix.len..],
        } };
    }

    if (std.mem.startsWith(u8, held, directory_folded_prefix)) {
        return .{ .directory = .{
            .folded = true,
            .pattern = held[directory_folded_prefix.len..],
        } };
    }

    if (std.mem.startsWith(u8, held, remote_prefix)) {
        return .{ .remote = held[remote_prefix.len..] };
    }

    return .unknown;
}

pub fn directory_holds(io: std.Io, directory: *const Directory, place: *const Place) bool {
    assert(place.repository.directory.slice().len > 0);
    assert(place.repository.worktree.len > 0);

    var located: Located = .{ .folded = directory.folded, .literal = 0, .pattern = .empty };

    if (!directory_locate(io, directory, place.source, &located)) return false;

    var real_buffer: [path_bytes_max]u8 = undefined;
    const named = place.repository.directory.slice();
    const real = path.real_path(io, named, &real_buffer) orelse return false;

    if (located.matches(real)) return true;

    var working: Text = .empty;

    if (!working_locate(io, place, &working)) return false;
    return located.matches(working.slice());
}

pub fn branch_holds(pair: *const pattern.Pair) bool {
    assert(pair.pattern.len <= std.math.maxInt(u32));
    assert(pair.subject.len <= std.math.maxInt(u32));

    var held: Text = .empty;

    held.append(pair.pattern);
    directory_close(&held);

    if (held.overflowed) return false;
    return pattern.matches_once(&.{ .pattern = held.slice(), .subject = pair.subject });
}

fn directory_close(held: *Text) void {
    const text = held.slice();
    if (text.len == 0) return;
    if (path.is_separator(text[text.len - 1])) held.append("**");

    assert(held.length >= text.len);
}

fn directory_locate(
    io: std.Io,
    directory: *const Directory,
    source: ?[]const u8,
    located: *Located,
) bool {
    assert(located.literal == 0);
    assert(located.pattern.length == 0);
    if (source) |config| assert(config.len > 0);

    const held = directory.pattern;
    const beside = held.len > 1 and held[0] == '.' and path.is_separator(held[1]);

    if (beside) {
        const config = source orelse return false;
        var buffer: [path_bytes_max]u8 = undefined;
        const real = path.real_path(io, config, &buffer) orelse return false;
        const name = path.file_name(real);

        assert(name.len < real.len);

        separated_push(&located.pattern, real[0 .. real.len - name.len]);

        located.literal = located.pattern.length;

        located.pattern.append(held[2..]);
    } else {
        if (!path.is_rooted(held)) located.pattern.append("**/");

        located.pattern.append(held);
    }

    directory_close(&located.pattern);

    if (located.pattern.overflowed) return false;
    if (located.folded) fold(&located.pattern);

    return true;
}

fn fold(text: *Text) void {
    assert(text.length <= text.bytes.len);

    for (text.bytes[0..text.length]) |*byte| byte.* = std.ascii.toLower(byte.*);
}

fn separated_push(out: *Text, name: []const u8) void {
    assert(name.len > 0);
    assert(name.len <= path_bytes_max);

    for (name) |byte| out.push(if (path.is_separator(byte)) '/' else byte);
}

fn working_locate(io: std.Io, place: *const Place, out: *Text) bool {
    assert(out.length == 0);
    assert(place.repository.worktree.len > 0);

    if (place.repository.linked) return false;

    const working = place.working orelse return false;
    if (!path.is_absolute(working)) return false;

    var working_buffer: [path_bytes_max]u8 = undefined;
    var worktree_buffer: [path_bytes_max]u8 = undefined;
    const real = path.real_path(io, working, &working_buffer) orelse return false;

    const worktree = path.real_path(
        io,
        place.repository.worktree,
        &worktree_buffer,
    ) orelse return false;

    if (!std.mem.eql(u8, real, worktree)) return false;

    GitRepository.named_push(out, &.{ .base = working, .name = ".git" });

    return out.slice().len > 0;
}

test condition_of {
    try expectEqualStrings("main", condition_of("includeif.onbranch:main.path").?.branch);
    try expectEqualStrings("a.b/", condition_of("includeif.gitdir:a.b/.path").?.directory.pattern);
    try expect(!condition_of("includeif.gitdir:a.path").?.directory.folded);
    try expect(condition_of("includeif.gitdir/i:a.path").?.directory.folded);

    try expectEqualStrings(
        "https://x/**",
        condition_of("includeif.hasconfig:remote.*.url:https://x/**.path").?.remote,
    );

    try expectEqual(Condition.unknown, condition_of("includeif.onBranch:main.path").?);
    try expectEqual(Condition.unknown, condition_of("includeif..path").?);
    try expectEqual(null, condition_of("includeif.path"));
    try expectEqual(null, condition_of("includeif.onbranch:main.file"));
    try expectEqual(null, condition_of("include.path"));
}

test branch_holds {
    const Case = struct { []const u8, []const u8, bool };

    const cases = [_]Case{
        .{ "*", "main", true },
        .{ "*", "feature/x", false },
        .{ "**", "feature/x", true },
        .{ "feature/", "feature/x/y", true },
        .{ "feature", "feature/x", false },
        .{ "**/y", "feature/x/y", true },
        .{ "feature/**/y", "feature/y", true },
        .{ "m[a-c]in", "main", true },
        .{ "MAIN", "main", false },
        .{ "", "main", false },
        .{ "m[", "m[", false },
        .{ "main\\", "main", false },
    };

    for (cases) |case| {
        const pair: pattern.Pair = .{ .pattern = case[0], .subject = case[1] };

        try expectEqual(case[2], branch_holds(&pair));
    }
}

test "a git directory condition matches beside the config, under any parent, and folded" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];

    try temporary.dir.createDirPath(io, "repo/.git");
    try temporary.dir.writeFile(io, .{ .sub_path = "shared.cfg", .data = "" });

    var source: Text = .empty;
    var worktree: Text = .empty;

    GitRepository.named_push(&source, &.{ .base = root, .name = "shared.cfg" });
    GitRepository.named_push(&worktree, &.{ .base = root, .name = "repo" });

    var repository: GitRepository = undefined;

    try expect(repository.read(io, worktree.slice()));

    const place: Place = .{
        .repository = &repository,
        .source = source.slice(),
        .working = null,
    };

    const drive = if (path.platform_native == .windows) root[0..2] else "";
    var rooted_buffer: [path_bytes_max]u8 = undefined;
    const rooted = try std.mem.print(&rooted_buffer, "{s}/**/repo/**", .{drive});
    const Case = struct { []const u8, bool, bool };

    const cases = [_]Case{
        .{ "repo/", false, true },
        .{ "repo/.git", false, true },
        .{ "repo", false, false },
        .{ "REPO/", false, false },
        .{ "REPO/", true, true },
        .{ "./repo/", false, true },
        .{ "./re*/", false, true },
        .{ "./other/", false, false },
        .{ rooted, false, true },
        .{ "", false, true },
    };

    for (cases) |case| {
        const directory: Directory = .{ .folded = case[1], .pattern = case[0] };

        try expectEqual(case[2], directory_holds(io, &directory, &place));
    }

    const sourceless: Place = .{ .repository = &repository, .source = null, .working = null };
    const beside: Directory = .{ .folded = false, .pattern = "./repo/" };

    try expect(!directory_holds(io, &beside, &sourceless));
}

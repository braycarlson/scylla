const std = @import("std");
const builtin = @import("builtin");
const assert = std.debug.assert;
const environment = @import("environment.zig");

const Variable = enum {
    css,
    golden,
    gotypes,
    markup,
    ols,
    oxlint,
    root,
    ruff,
    scip,
    tsscope,
    zls,

    pub fn name(variable: Variable) [:0]const u8 {
        const held: [:0]const u8 = switch (variable) {
            .css => "SCYLLA_CORPUS_CSS",
            .golden => "SCYLLA_CORPUS_GOLDEN",
            .gotypes => "SCYLLA_CORPUS_GOTYPES",
            .markup => "SCYLLA_CORPUS_MARKUP",
            .ols => "SCYLLA_CORPUS_OLS",
            .oxlint => "SCYLLA_CORPUS_OXLINT",
            .root => "SCYLLA_CORPUS",
            .ruff => "SCYLLA_CORPUS_RUFF",
            .scip => "SCYLLA_CORPUS_SCIP",
            .tsscope => "SCYLLA_CORPUS_TSSCOPE",
            .zls => "SCYLLA_CORPUS_ZLS",
        };

        assert(std.mem.startsWith(u8, held, variable_prefix));
        assert(!std.mem.eql(u8, held, required_variable));

        return held;
    }

    fn golden_subdir(variable: Variable) ?[]const u8 {
        assert(@backingInt(variable) < variable_count);

        const held: ?[]const u8 = switch (variable) {
            .css => "css",
            .golden => "treesitter",
            .gotypes => "gotypes",
            .markup => "markup",
            .ols => "ols",
            .oxlint => "oxlint",
            .root => null,
            .ruff => "ruff",
            .scip => "scip",
            .tsscope => "tsscope",
            .zls => "zls",
        };

        if (held) |subdir| assert(subdir.len > 0);

        return held;
    }
};

pub const File = struct {
    name: []const u8,
    source: []const u8,

    pub fn less_than(context: void, left: File, right: File) bool {
        assert(@TypeOf(context) == void);
        assert(left.name.len > 0);
        assert(right.name.len > 0);

        return std.mem.order(u8, left.name, right.name) == .lt;
    }

    pub fn weight(file: *const File) u64 {
        assert(file.name.len > 0);
        assert(file.source.len <= std.math.maxInt(u32));

        return file.source.len;
    }
};

pub const Files = struct {
    list: std.ArrayList(File),
    owned: bool = true,

    pub fn deinit(files: *Files, gpa: std.mem.Allocator) void {
        assert(files.list.items.len <= files.list.capacity);
        assert(files.list.items.len <= entry_count_max);

        if (files.owned) {
            for (files.list.items) |file| {
                gpa.free(file.name);
                gpa.free(file.source);
            }
        }

        files.list.deinit(gpa);
        files.* = undefined;
    }

    pub fn slice(files: *const Files) []const File {
        assert(files.list.items.len <= entry_count_max);

        return files.list.items;
    }

    pub fn strided(files: *Files, gpa: std.mem.Allocator, held_stride: u32) void {
        assert(held_stride > 0);
        assert(files.list.items.len <= entry_count_max);

        const listed = files.list.items.len;
        var kept: usize = 0;

        for (files.list.items, 1..) |file, seen| {
            if (seen % held_stride == 0) {
                files.list.items[kept] = file;
                kept += 1;
            } else if (files.owned) {
                gpa.free(file.name);
                gpa.free(file.source);
            } else {}
        }

        files.list.shrinkRetainingCapacity(kept);

        assert(kept == @divFloor(listed, held_stride));
        if (held_stride == 1) assert(kept == listed);
    }
};

pub const Walker = struct {
    entry: std.Io.Dir.Walker.Entry,
    inner: std.Io.Dir.SelectiveWalker,
    walked: u32,

    pub fn init(gpa: std.mem.Allocator, root: std.Io.Dir) !Walker {
        if (builtin.target.os.tag != .windows) assert(root.handle >= 0);

        const walker: Walker = .{
            .entry = undefined,
            .inner = try root.walkSelectively(gpa),
            .walked = 0,
        };

        assert(walker.inner.stack.items.len == 1);
        assert(walker.walked == 0);

        return walker;
    }

    pub fn deinit(walker: *Walker) void {
        assert(walker.walked <= entry_count_max);
        assert(walker.inner.stack.items.len <= walker.walked + 1);

        walker.inner.deinit();
        walker.* = undefined;
    }

    pub fn advance(walker: *Walker, io: std.Io) !bool {
        while (try walker.inner.next(io)) |entry| {
            walker.walked += 1;

            assert(walker.walked <= entry_count_max);

            switch (try visit_of(io, entry)) {
                .descend => {
                    var directory = entry;

                    directory.kind = .directory;

                    try walker.inner.enter(io, directory);
                },
                .skip => {},
                .yield => {
                    walker.entry = entry;

                    return true;
                },
            }
        }

        return false;
    }
};

const Visit = enum {
    descend,
    skip,
    yield,
};

const Root = struct {
    directory: ?std.Io.Dir,
    entries: []Entry,
    path: []const u8,

    fn source_of(
        root: *const Root,
        io: std.Io,
        arena: std.mem.Allocator,
        entry: *Entry,
        limit: u32,
    ) ![]const u8 {
        assert(limit > 0);
        assert(entry.basename_start < entry.path.len);

        switch (entry.state) {
            .failed => return error.Skipped,
            .loaded => |source| return if (source.len < limit) source else error.Skipped,
            .longer_than => |length| if (limit <= length) return error.Skipped,
            .unread => {},
        }

        const directory = root.directory.?;
        const read = directory.readFileAlloc(io, entry.path, arena, .limited(limit));

        const source = read catch |err| switch (err) {
            error.StreamTooLong => {
                entry.state = .{ .longer_than = limit };

                return error.Skipped;
            },
            error.AccessDenied,
            error.BadPathName,
            error.FileNotFound,
            error.FileTooBig,
            error.IsDir,
            error.NameTooLong,
            error.NotDir,
            error.PermissionDenied,
            error.SymLinkLoop,
            => {
                entry.state = .failed;

                return error.Skipped;
            },
            else => return err,
        };

        assert(source.len < limit);

        entry.state = .{ .loaded = source };

        return source;
    }
};

const Entry = struct {
    basename_start: u32,
    path: []const u8,
    state: State,

    const State = union(enum) {
        failed,
        loaded: []const u8,
        longer_than: u32,
        unread,
    };

    fn basename(entry: *const Entry) []const u8 {
        assert(entry.basename_start < entry.path.len);

        return entry.path[entry.basename_start..];
    }
};

const FileLookup = struct {
    key: []const u8,
    text: []const u8,
};

const entry_count_max: u32 = 1 << 22;
const environment_file_bytes_max: u32 = 1 << 14;
const environment_file_relative = ".cache/scylla-harness/corpus.env";
const environment_variable = "SCYLLA_CORPUS_ENV";
const required_variable = "SCYLLA_CORPUS_REQUIRED";
const stride_variable = "SCYLLA_CORPUS_STRIDE";
const variable_count = @typeInfo(Variable).@"enum".field_names.len;
const variable_prefix = "SCYLLA_CORPUS";

pub fn collect(
    gpa: std.mem.Allocator,
    root: []const u8,
    source_bytes_max: u32,
    comptime selected: fn (basename: []const u8) bool,
) !Files {
    const io = std.testing.io;

    assert(root.len > 0);
    assert(source_bytes_max > 0);

    var files: Files = .{ .list = .empty, .owned = true };
    errdefer files.deinit(gpa);

    var walk_arena: std.heap.ArenaAllocator = .init(gpa);
    defer walk_arena.deinit();

    const walked = try root_walked(walk_arena.allocator(), io, root);
    defer if (walked.directory) |directory| directory.close(io);

    for (walked.entries) |*entry| {
        if (!selected(entry.basename())) continue;

        const read = walked.source_of(io, gpa, entry, source_bytes_max);

        const source = read catch |err| switch (err) {
            error.Skipped => continue,
            else => return err,
        };

        errdefer gpa.free(source);

        const name = try gpa.dupe(u8, entry.path);
        errdefer gpa.free(name);

        try files.list.append(gpa, .{ .name = name, .source = source });
    }

    std.mem.sort(File, files.list.items, {}, File.less_than);

    assert(files.list.items.len <= walked.entries.len);

    return files;
}

fn root_walked(arena: std.mem.Allocator, io: std.Io, path: []const u8) !Root {
    assert(path.len > 0);

    var root: Root = .{ .directory = null, .entries = &.{}, .path = path };
    const opened = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });

    if (opened) |directory| {
        root.directory = directory;
        root.entries = try entries_walked(arena, io, directory);
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }

    return root;
}

fn entries_walked(arena: std.mem.Allocator, io: std.Io, directory: std.Io.Dir) ![]Entry {
    if (builtin.target.os.tag != .windows) assert(directory.handle >= 0);

    var entries: std.ArrayList(Entry) = .empty;
    var walker = try Walker.init(arena, directory);
    defer walker.deinit();

    var walked: u32 = 0;

    while (try walker.advance(io)) : (walked += 1) {
        assert(walked < entry_count_max);

        const entry = walker.entry;
        const path = try arena.dupe(u8, entry.path);

        if (builtin.target.os.tag == .windows) std.mem.replaceScalar(u8, path, '\\', '/');

        assert(path.len >= entry.basename.len);

        try entries.append(arena, .{
            .basename_start = @intCast(path.len - entry.basename.len),
            .path = path,
            .state = .unread,
        });
    }

    assert(entries.items.len <= walker.walked);

    return entries.items;
}

pub fn named(variable: Variable) ?[]const u8 {
    const io = std.testing.io;
    const key = variable.name();

    assert(key.len >= variable_prefix.len);
    assert(!std.mem.eql(u8, key, stride_variable));

    const value = environment.lasting(key) orelse
        named_fallback(io, variable) orelse {
        if (required(io)) {
            std.debug.panic(
                "{s} is set and {s} is not: a green run would read no corpus",
                .{ required_variable, key },
            );
        }

        return null;
    };

    var directory = std.Io.Dir.cwd().openDir(io, value, .{ .iterate = false }) catch |err| {
        std.debug.panic(
            "{s} names `{s}`, which is not a directory: {s}",
            .{ key, value, @errorName(err) },
        );
    };

    directory.close(io);

    return value;
}

fn lasting_copy(value: []const u8) []const u8 {
    assert(value.len > 0);
    assert(value.len <= environment.value_bytes_max);

    return std.heap.smp_allocator.dupe(u8, value) catch |err| switch (err) {
        error.OutOfMemory => std.debug.panic("corpus path could not be copied", .{}),
    };
}

fn directory_exists(io: std.Io, path: []const u8) bool {
    assert(path.len <= environment.value_bytes_max);
    if (path.len == 0) return false;

    const opened = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = false });

    var directory = opened catch |err| switch (err) {
        error.AccessDenied,
        error.BadPathName,
        error.Canceled,
        error.FileNotFound,
        error.NameTooLong,
        error.NetworkNotFound,
        error.NoDevice,
        error.NotDir,
        error.PermissionDenied,
        error.ProcessFdQuotaExceeded,
        error.SymLinkLoop,
        error.SystemFdQuotaExceeded,
        error.SystemResources,
        error.Unexpected,
        => return false,
    };

    directory.close(io);

    return true;
}

fn environment_file_path(buffer: *[environment.value_bytes_max]u8) ?[]const u8 {
    assert(environment_file_relative.len < buffer.len);

    if (environment.get(environment_variable, buffer)) |explicit| {
        if (explicit.len > 0) return explicit;
    }

    var home_bytes: [environment.value_bytes_max]u8 = undefined;
    const home_key = if (builtin.target.os.tag == .windows) "USERPROFILE" else "HOME";
    const home = environment.get(home_key, &home_bytes) orelse return null;
    if (home.len == 0) return null;

    const trimmed = std.mem.trimEnd(u8, home, "/\\");

    assert(trimmed.len <= home.len);

    return std.mem.print(buffer, "{s}/{s}", .{ trimmed, environment_file_relative }) catch |err| {
        return switch (err) {
            error.NoSpaceLeft => null,
        };
    };
}

fn environment_file_text(io: std.Io, buffer: *[environment_file_bytes_max]u8) ?[]const u8 {
    comptime assert(environment_file_bytes_max > environment.value_bytes_max);

    var path_buffer: [environment.value_bytes_max]u8 = undefined;
    const path = environment_file_path(&path_buffer) orelse return null;
    const read = std.Io.Dir.cwd().readFile(io, path, buffer);

    const text = read catch |err| {
        switch (err) {
            error.FileNotFound, error.NotDir => {
                if (environment.lasting(environment_variable) == null) return null;
            },
            else => {},
        }

        std.debug.panic("the corpus file `{s}` cannot be read: {s}", .{ path, @errorName(err) });
    };

    if (text.len == buffer.len) {
        std.debug.panic("the corpus file `{s}` has {d} bytes or more", .{ path, buffer.len });
    }

    return text;
}

fn environment_file_value(lookup: *const FileLookup) ?[]const u8 {
    assert(lookup.key.len > 0);
    assert(lookup.text.len <= environment_file_bytes_max);

    var found: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, lookup.text, '\n');
    var line_count: u32 = 0;

    while (lines.next()) |raw_line| {
        line_count += 1;

        assert(line_count <= environment_file_bytes_max);

        var line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0) continue;
        if (line[0] == '#') continue;

        if (std.mem.startsWith(u8, line, "export")) {
            const after = line["export".len..];

            if (after.len > 0) {
                switch (after[0]) {
                    ' ', '\t' => line = std.mem.trimStart(u8, after, " \t"),
                    else => {},
                }
            }
        }

        const equals = std.mem.findScalar(u8, line, '=') orelse continue;
        const name = std.mem.trimEnd(u8, line[0..equals], " \t");
        if (!std.mem.eql(u8, name, lookup.key)) continue;

        var value = std.mem.trim(u8, line[equals + 1 ..], " \t");

        if (value.len >= 2) {
            const quoted = (value[0] == '"' and value[value.len - 1] == '"') or
                (value[0] == '\'' and value[value.len - 1] == '\'');

            if (quoted) value = value[1 .. value.len - 1];
        }

        if (value.len > 0) found = value;
    }

    return found;
}

fn named_fallback(io: std.Io, variable: Variable) ?[]const u8 {
    assert(@backingInt(variable) < variable_count);

    var candidate_buffer: [environment.value_bytes_max]u8 = undefined;

    if (environment.lasting(Variable.root.name())) |root_path| {
        if (sibling_golden_path(root_path, variable, &candidate_buffer)) |candidate| {
            if (directory_exists(io, candidate)) return lasting_copy(candidate);
        }
    }

    var text_buffer: [environment_file_bytes_max]u8 = undefined;
    const text = environment_file_text(io, &text_buffer) orelse return null;

    if (environment_file_value(&.{ .key = variable.name(), .text = text })) |value| {
        if (value.len <= environment.value_bytes_max) return lasting_copy(value);
    }

    if (environment_file_value(&.{ .key = Variable.root.name(), .text = text })) |root_path| {
        if (sibling_golden_path(root_path, variable, &candidate_buffer)) |candidate| {
            if (directory_exists(io, candidate)) return lasting_copy(candidate);
        }
    }

    return null;
}

fn sibling_golden_path(
    root: []const u8,
    variable: Variable,
    buffer: *[environment.value_bytes_max]u8,
) ?[]const u8 {
    assert(root.len <= environment.value_bytes_max);

    const subdir = variable.golden_subdir() orelse return null;
    const trimmed = std.mem.trimEnd(u8, root, "/\\");
    if (!std.mem.endsWith(u8, trimmed, "sources")) return null;
    if (trimmed.len <= "sources".len) return null;

    const separator = trimmed[trimmed.len - "sources".len - 1];

    switch (separator) {
        '/', '\\' => {},
        else => return null,
    }

    const base = trimmed[0 .. trimmed.len - "sources".len - 1];

    assert(base.len < trimmed.len);

    return std.mem.print(buffer, "{s}/goldens/{s}", .{ base, subdir }) catch |err| switch (err) {
        error.NoSpaceLeft => null,
    };
}

fn required(io: std.Io) bool {
    comptime assert(std.mem.startsWith(u8, required_variable, variable_prefix));
    comptime assert(required_variable.len > variable_prefix.len);

    if (std.testing.environ.containsConstant(required_variable)) return true;

    var text_buffer: [environment_file_bytes_max]u8 = undefined;
    const text = environment_file_text(io, &text_buffer) orelse return false;

    return environment_file_value(&.{ .key = required_variable, .text = text }) != null;
}

pub fn stride() u32 {
    var value_bytes: [environment.value_bytes_max]u8 = undefined;
    const value = environment.get(stride_variable, &value_bytes) orelse return 1;

    const parsed = std.fmt.parseUnsigned(u32, value, 10) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return 1,
    };

    const held: u32 = if (parsed > 0) parsed else 1;

    assert(held > 0);
    if (parsed > 0) assert(held == parsed);

    return held;
}

fn visit_of(io: std.Io, entry: std.Io.Dir.Walker.Entry) !Visit {
    assert(entry.basename.len > 0);
    assert(entry.path.len >= entry.basename.len);

    switch (entry.kind) {
        .directory => return .descend,
        .file => return .yield,
        .sym_link => {},
        else => return .skip,
    }

    const stat = entry.dir.statFile(io, entry.basename, .{ .follow_symlinks = true }) catch |err|
        switch (err) {
            error.FileNotFound, error.SymLinkLoop => return .skip,
            else => return err,
        };

    return switch (stat.kind) {
        .directory => .descend,
        .file => .yield,
        else => .skip,
    };
}

test "every corpus variable names a scylla corpus root" {
    for (std.enums.values(Variable)) |variable| {
        const key = variable.name();

        try std.testing.expect(std.mem.startsWith(u8, key, variable_prefix));
        try std.testing.expect(!std.mem.eql(u8, key, stride_variable));
    }

    try std.testing.expectEqualStrings("SCYLLA_CORPUS", Variable.root.name());
    try std.testing.expect(stride() > 0);
}

test "corpus env parsing and sibling golden derivation handle local layouts" {
    const text =
        \\# local corpus configuration
        \\export SCYLLA_CORPUS="/tmp/corpus/sources"
        \\SCYLLA_CORPUS_GOLDEN='/tmp/corpus/goldens/treesitter'
        \\export SCYLLA_CORPUS_ZLS=/tmp/corpus/goldens/old
        \\export SCYLLA_CORPUS_ZLS=/tmp/corpus/goldens/zls
        \\
    ;

    try std.testing.expectEqualStrings(
        "/tmp/corpus/sources",
        environment_file_value(&.{ .key = "SCYLLA_CORPUS", .text = text }).?,
    );
    try std.testing.expectEqualStrings(
        "/tmp/corpus/goldens/treesitter",
        environment_file_value(&.{ .key = "SCYLLA_CORPUS_GOLDEN", .text = text }).?,
    );
    try std.testing.expectEqualStrings(
        "/tmp/corpus/goldens/zls",
        environment_file_value(&.{ .key = "SCYLLA_CORPUS_ZLS", .text = text }).?,
    );
    try std.testing.expectEqual(
        null,
        environment_file_value(&.{ .key = "SCYLLA_CORPUS_RUFF", .text = text }),
    );

    var buffer: [environment.value_bytes_max]u8 = undefined;

    try std.testing.expectEqualStrings(
        "/tmp/corpus/goldens/treesitter",
        sibling_golden_path("/tmp/corpus/sources/", .golden, &buffer).?,
    );
    try std.testing.expectEqualStrings(
        "/tmp/corpus/goldens/ruff",
        sibling_golden_path("/tmp/corpus/sources", .ruff, &buffer).?,
    );
    try std.testing.expectEqual(null, sibling_golden_path("/tmp/corpus/sources", .root, &buffer));
    try std.testing.expectEqual(null, sibling_golden_path("/tmp/other", .golden, &buffer));
}

const std = @import("std");
const builtin = @import("builtin");
const assert = std.debug.assert;
const bounded = @import("../../stdx.zig").bounded;
const path = @import("../path.zig");
const pattern_module = @import("pattern.zig");
const Environment = @import("../config.zig").Environment;
const Excludes = @import("excludes.zig");
const FileWalk = @import("../file_walk.zig");
const path_platform = @import("../path.zig").platform;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;
const Span = bounded.Span;
const Ignores = @This();

arena: bounded.Buffer,
environment: ?Environment,
excludes: bounded.Buffer,
files: bounded.ArrayType(File),
lines: bounded.ArrayType(Line),
options: Options,
patterns: pattern_module.Table,
scratch: bounded.Buffer,
states: pattern_module.Scratch,
text: bounded.Buffer,

pub const Capacity = struct {
    arena_bytes_max: u32,
    file_count_max: u32,
    line_count_max: u32,
    text_bytes_max: u32,
};

pub const CapacityError = error{
    ArenaExhausted,
    FilesExhausted,
    LinesExhausted,
    PathTooLong,
    TextExhausted,
};

pub const Kind = enum { directory, file };

pub const Options = struct {
    dot_ignore: bool = false,
    git: bool = true,
    parents: bool = true,
    repository_required: bool = false,
};

const Anchored = enum { overflowed, unwritten, written };

const AnchoredPath = struct {
    lead: []const u8,
    relative: []const u8,
};

const FileRead = struct {
    base: []const u8,
    file_path: []const u8,
    lead: []const u8,
    origin: Origin,
};

const NamedFile = struct {
    base: []const u8,
    directory: []const u8,
    lead: []const u8,
    name: []const u8,
    origin: Origin,
};

const ParentWalk = struct {
    absolute: []const u8,
    held: []const u8,
};

const Scope = struct {
    held: []const u8,
    lead: []const u8,
};

const UnderPath = struct {
    directory: []const u8,
    held: []const u8,
};

const File = struct {
    base: Span,
    lead: Span,
    line_end: u32,
    line_start: u32,
    origin: Origin,
};

const Origin = enum(u8) { dot_ignore, exclude, global, gitignore, repository };

const Compiled = union(enum) {
    line: Line,
    skipped,
};

const Line = struct {
    anchored: bool,
    directory_only: bool,
    negated: bool,
    row: pattern_module.Row,
};

const ParsedLine = struct {
    anchored: bool,
    directory_only: bool,
    negated: bool,
    pattern: []const u8,
};

const Ancestors = struct {
    count: u32,
    ends: [ancestor_count_max]u32,

    fn of(absolute: []const u8) Ancestors {
        assert(absolute.len > 0);
        assert(path.is_absolute(absolute));

        var ancestors: Ancestors = .{ .count = 0, .ends = undefined };
        var below = absolute;

        for (0..ancestor_count_max) |_| {
            const parent = path.directory_of(below);
            if (parent.len == 0) break;
            if (parent.len >= below.len) break;

            ancestors.ends[ancestors.count] = @intCast(parent.len);
            ancestors.count += 1;
            below = parent;
        }

        assert(ancestors.count <= ancestor_count_max);

        return ancestors;
    }

    fn directory(ancestors: *const Ancestors, absolute: []const u8, index: u32) []const u8 {
        assert(index < ancestors.count);

        const end = ancestors.ends[index];

        assert(end <= absolute.len);

        return absolute[0..end];
    }
};

const Written = struct {
    relative: []const u8,
    text: []const u8,
};

const Root = struct {
    bytes: [path_platform.path_bytes_max]u8,
    length: u32,

    fn slice(root: *const Root) []const u8 {
        return root.bytes[0..root.length];
    }
};

const ancestor_count_max: u32 = 64;
const dot_ignore_file = ".ignore";
const ignore_file = ".gitignore";
const repository_markers = [_][]const u8{ ".git", ".jj" };

const options_default: Options = .{
    .dot_ignore = false,
    .git = true,
    .parents = true,
    .repository_required = false,
};

const capacity_walk_test: FileWalk.Capacity = .{
    .arena_bytes_max = 1 << 16,
    .depth_max = 64,
    .entry_count_max = 256,
    .pending_max = 64,
};

const capacity_test: Capacity = .{
    .arena_bytes_max = 1 << 12,
    .file_count_max = 16,
    .line_count_max = 64,
    .text_bytes_max = 1 << 12,
};

pub fn init(
    gpa: std.mem.Allocator,
    capacity: Capacity,
    options: Options,
) std.mem.Allocator.Error!Ignores {
    assert(capacity.arena_bytes_max > 0);
    assert(capacity.file_count_max > 0);
    assert(capacity.line_count_max > 0);
    assert(capacity.text_bytes_max > 0);

    var arena = try bounded.Buffer.init(gpa, capacity.arena_bytes_max);
    errdefer arena.deinit(gpa);

    var excludes = try bounded.Buffer.init(gpa, path_platform.path_bytes_max);
    errdefer excludes.deinit(gpa);

    var files = try bounded.ArrayType(File).init(gpa, capacity.file_count_max);
    errdefer files.deinit(gpa);

    var lines = try bounded.ArrayType(Line).init(gpa, capacity.line_count_max);
    errdefer lines.deinit(gpa);

    var patterns = try pattern_module.Table.init(gpa, .{
        .class_count_max = capacity.line_count_max,
        .token_count_max = capacity.text_bytes_max *| 4,
    });

    errdefer patterns.deinit(gpa);

    var scratch = try bounded.Buffer.init(gpa, path_platform.path_bytes_max);
    errdefer scratch.deinit(gpa);

    var states = try pattern_module.Scratch.init(gpa, capacity.text_bytes_max);
    errdefer states.deinit(gpa);

    const text = try bounded.Buffer.init(gpa, capacity.text_bytes_max);

    return .{
        .arena = arena,
        .environment = null,
        .excludes = excludes,
        .files = files,
        .lines = lines,
        .options = options,
        .patterns = patterns,
        .scratch = scratch,
        .states = states,
        .text = text,
    };
}

pub fn deinit(ignores: *Ignores, gpa: std.mem.Allocator) void {
    ignores.text.deinit(gpa);
    ignores.states.deinit(gpa);
    ignores.scratch.deinit(gpa);
    ignores.patterns.deinit(gpa);
    ignores.lines.deinit(gpa);
    ignores.files.deinit(gpa);
    ignores.excludes.deinit(gpa);
    ignores.arena.deinit(gpa);
    ignores.* = undefined;
}

pub fn clear(ignores: *Ignores) void {
    ignores.arena.clear();
    ignores.files.clear();
    ignores.lines.clear();
    ignores.patterns.clear();
    assert(ignores.files.empty());
    assert(ignores.lines.empty());
}

pub fn count(ignores: *const Ignores) u32 {
    const file_count = ignores.files.count();

    assert(file_count <= ignores.files.capacity());

    return file_count;
}

pub fn covers(ignores: *Ignores, held: []const u8, kind: Kind) bool {
    assert(held.len > 0);

    var decided: std.EnumArray(Origin, ?bool) = .initFill(null);
    var repository = false;

    for (ignores.files.const_slice()) |*file| {
        assert(file.line_start <= file.line_end);

        const base = file.base.text(ignores.arena.const_slice());
        const relative = relative_to(&.{ .directory = base, .held = held }) orelse continue;
        if (relative.len == 0) continue;

        if (file.origin == .repository) {
            repository = true;

            decided.set(.exclude, null);
            decided.set(.global, null);
            decided.set(.gitignore, null);

            continue;
        }

        if (ignores.file_decided(file, relative, kind)) |ignored| {
            decided.set(file.origin, ignored);
        }
    }

    return ignores.decision(&decided, repository);
}

pub fn options_set(ignores: *Ignores, options: Options) void {
    ignores.options = options;
}

fn file_decided(ignores: *Ignores, file: *const File, relative: []const u8, kind: Kind) ?bool {
    assert(relative.len > 0);
    assert(file.origin != .repository);

    const lead = file.lead.text(ignores.arena.const_slice());
    const lines = ignores.lines.const_slice()[file.line_start..file.line_end];
    const name = name_of(relative);
    var anchored: Anchored = .unwritten;
    var decided: ?bool = null;

    for (lines) |*line| {
        if (line.directory_only) {
            if (kind != .directory) continue;
        }

        const subject = if (line.anchored)
            ignores.anchored_subject(&anchored, &.{
                .lead = lead,
                .relative = relative,
            }) orelse continue
        else
            name;

        const matched = ignores.patterns.matches(&ignores.states, line.row, subject);

        if (matched) decided = !line.negated;
    }

    return decided;
}

fn anchored_subject(
    ignores: *Ignores,
    anchored: *Anchored,
    subject: *const AnchoredPath,
) ?[]const u8 {
    assert(subject.relative.len > 0);
    assert(subject.lead.len <= std.math.maxInt(u32));

    switch (anchored.*) {
        .overflowed => return null,
        .written => return ignores.scratch.const_slice(),
        .unwritten => {},
    }

    subject_write(&ignores.scratch, subject) catch |err| switch (err) {
        error.Overflow => {
            anchored.* = .overflowed;

            return null;
        },
    };

    anchored.* = .written;

    return ignores.scratch.const_slice();
}

fn decision(
    ignores: *const Ignores,
    decided: *const std.EnumArray(Origin, ?bool),
    repository: bool,
) bool {
    assert(decided.get(.repository) == null);

    if (decided.get(.dot_ignore)) |ignored| return ignored;

    if (ignores.options.repository_required) {
        if (!repository) return false;
    }

    if (decided.get(.gitignore)) |ignored| return ignored;
    if (decided.get(.exclude)) |ignored| return ignored;
    if (!repository) return false;
    return decided.get(.global) orelse false;
}

pub fn excludes_set(
    ignores: *Ignores,
    configured: Excludes.Configured,
) CapacityError!void {
    if (configured.path) |held| assert(held.len <= std.math.maxInt(u32));

    const file_path = configured.path orelse "";

    ignores.environment = configured.environment;
    ignores.excludes.clear();

    ignores.excludes.push(file_path) catch |err| switch (err) {
        error.Overflow => return error.PathTooLong,
    };

    assert(ignores.excludes.count() == file_path.len);
}

pub fn read(ignores: *Ignores, io: std.Io, directory: []const u8) CapacityError!void {
    assert(directory.len > 0);

    if (ignores.options.git) {
        if (holds_repository(io, directory)) {
            try ignores.marker_push(directory);
            try ignores.repository_excludes_read(io, directory, &.{
                .held = directory,
                .lead = "",
            });
        }

        try ignores.read_named(io, &.{
            .base = directory,
            .directory = directory,
            .lead = "",
            .name = ignore_file,
            .origin = .gitignore,
        });
    }

    if (ignores.options.dot_ignore) {
        try ignores.read_named(io, &.{
            .base = directory,
            .directory = directory,
            .lead = "",
            .name = dot_ignore_file,
            .origin = .dot_ignore,
        });
    }

    assert(ignores.files.count() <= ignores.files.capacity());
}

pub fn read_parents(ignores: *Ignores, io: std.Io, root: []const u8) CapacityError!void {
    assert(root.len <= std.math.maxInt(u32));

    const held = path.trimmed(root);

    assert(held.len > 0);

    var buffer: [path_platform.path_bytes_max]u8 = undefined;
    const absolute = path.real_path(io, held, &buffer) orelse return;
    const ancestors: Ancestors = .of(absolute);
    const top = if (ignores.options.git) repository_of(io, &ancestors, absolute) else null;

    if (!ignores.options.parents) return;

    const parent: ParentWalk = .{ .absolute = absolute, .held = held };

    if (ignores.options.dot_ignore) {
        try ignores.read_dot_ignore_files(io, &ancestors, &parent);
    }

    if (top) |index| try ignores.read_repository(io, &ancestors, index, &parent);
}

fn repository_excludes_read(
    ignores: *Ignores,
    io: std.Io,
    directory: []const u8,
    scope: *const Scope,
) CapacityError!void {
    assert(directory.len > 0);
    assert(scope.held.len > 0);
    assert(ignores.options.git);

    var buffer: [path_platform.path_bytes_max]u8 = undefined;

    if (ignores.global_of(io, directory, &buffer)) |global| {
        try ignores.read_file(io, &.{
            .base = scope.held,
            .file_path = global,
            .lead = scope.lead,
            .origin = .global,
        });
    }

    if (Excludes.exclude_file_of(io, directory, &buffer)) |exclude| {
        try ignores.read_file(io, &.{
            .base = scope.held,
            .file_path = exclude,
            .lead = scope.lead,
            .origin = .exclude,
        });
    }
}

fn global_of(
    ignores: *const Ignores,
    io: std.Io,
    directory: []const u8,
    buffer: *[path_platform.path_bytes_max]u8,
) ?[]const u8 {
    assert(directory.len > 0);
    assert(ignores.excludes.count() <= path_platform.path_bytes_max);

    if (ignores.environment) |*environment| {
        return Excludes.path_for(io, environment, directory, buffer);
    }

    switch (Excludes.local_of(io, &.{ .home = null, .repository = directory }, buffer)) {
        .disabled => return null,
        .path => |local| return local,
        .unset => {},
    }

    const held = ignores.excludes.const_slice();

    if (held.len == 0) return null;
    if (path.is_rooted(held)) return held;

    const length = path.join(
        buffer,
        &.{ .base = directory, .relative = held },
    ) catch |err| switch (err) {
        error.Overflow => return held,
    };

    if (path.is_file(io, buffer[0..length])) return buffer[0..length];
    return held;
}

fn read_dot_ignore_files(
    ignores: *Ignores,
    io: std.Io,
    ancestors: *const Ancestors,
    parent: *const ParentWalk,
) CapacityError!void {
    assert(ignores.options.dot_ignore);
    assert(ignores.options.parents);
    assert(parent.absolute.len <= std.math.maxInt(u32));
    assert(parent.held.len <= std.math.maxInt(u32));

    for (0..ancestors.count) |step| {
        const index: u32 = ancestors.count - 1 - @as(u32, @intCast(step));
        const directory = ancestors.directory(parent.absolute, index);
        const lead = lead_of(parent.absolute, ancestors.ends[index]);

        try ignores.read_named(io, &.{
            .base = parent.held,
            .directory = directory,
            .lead = lead,
            .name = dot_ignore_file,
            .origin = .dot_ignore,
        });
    }
}

fn read_repository(
    ignores: *Ignores,
    io: std.Io,
    ancestors: *const Ancestors,
    top: u32,
    parent: *const ParentWalk,
) CapacityError!void {
    assert(top < ancestors.count);
    assert(ignores.options.git);
    assert(parent.absolute.len <= std.math.maxInt(u32));
    assert(parent.held.len <= std.math.maxInt(u32));

    const top_directory = ancestors.directory(parent.absolute, top);
    const top_lead = lead_of(parent.absolute, ancestors.ends[top]);

    try ignores.marker_push(parent.held);
    try ignores.repository_excludes_read(io, top_directory, &.{
        .held = parent.held,
        .lead = top_lead,
    });

    for (0..top + 1) |step| {
        const index: u32 = top - @as(u32, @intCast(step));
        const directory = ancestors.directory(parent.absolute, index);
        const lead = lead_of(parent.absolute, ancestors.ends[index]);

        try ignores.read_named(io, &.{
            .base = parent.held,
            .directory = directory,
            .lead = lead,
            .name = ignore_file,
            .origin = .gitignore,
        });
    }
}

fn repository_of(io: std.Io, ancestors: *const Ancestors, absolute: []const u8) ?u32 {
    assert(ancestors.count <= ancestor_count_max);

    if (holds_repository(io, absolute)) return null;

    for (0..ancestors.count) |index| {
        const directory = ancestors.directory(absolute, @intCast(index));

        if (holds_repository(io, directory)) {
            assert(index < ancestors.count);

            return @intCast(index);
        }
    }

    return null;
}

fn marker_push(ignores: *Ignores, base: []const u8) CapacityError!void {
    assert(base.len > 0);

    if (ignores.files.full()) return error.FilesExhausted;

    const base_span = interned(&ignores.arena, base) orelse return error.ArenaExhausted;
    const lead_span = interned(&ignores.arena, "") orelse return error.ArenaExhausted;
    const line_count = ignores.lines.count();

    ignores.files.push(.{
        .base = base_span,
        .lead = lead_span,
        .line_end = line_count,
        .line_start = line_count,
        .origin = .repository,
    });

    assert(ignores.files.count() > 0);
}

fn read_named(ignores: *Ignores, io: std.Io, named: *const NamedFile) CapacityError!void {
    assert(named.directory.len > 0);
    assert(named.origin != .repository);
    assert(named.name.len <= std.math.maxInt(u32));
    assert(named.base.len <= std.math.maxInt(u32));
    assert(named.lead.len <= std.math.maxInt(u32));

    var buffer: [path_platform.path_bytes_max]u8 = undefined;

    const length = path.join(
        &buffer,
        &.{ .base = named.directory, .relative = named.name },
    ) catch |err| switch (err) {
        error.Overflow => return,
    };

    try ignores.read_file(io, &.{
        .base = named.base,
        .file_path = buffer[0..length],
        .lead = named.lead,
        .origin = named.origin,
    });
}

fn read_file(ignores: *Ignores, io: std.Io, target: *const FileRead) CapacityError!void {
    assert(target.file_path.len > 0);
    assert(target.origin != .repository);
    assert(target.base.len <= std.math.maxInt(u32));
    assert(target.lead.len <= std.math.maxInt(u32));

    const file = path.open(io, target.file_path) catch |err| switch (err) {
        error.AccessDenied,
        error.FileNotFound,
        error.IsDirectory,
        error.NameTooLong,
        error.NotDirectory,
        error.PathNotFound,
        error.PermissionDenied,
        error.SymlinkLoop,
        error.Unexpected,
        => return,
    };

    defer file.close(io);

    ignores.text_read(io, file) catch |err| switch (err) {
        error.TextExhausted => return error.TextExhausted,
        error.Unreadable => return,
    };

    const line_start = ignores.lines.count();

    try ignores.lines_compile();

    const line_end = ignores.lines.count();
    if (line_start == line_end) return;
    if (ignores.files.full()) return error.FilesExhausted;

    const base_span = interned(&ignores.arena, target.base) orelse return error.ArenaExhausted;
    const lead_span = interned(&ignores.arena, target.lead) orelse return error.ArenaExhausted;

    ignores.files.push(.{
        .base = base_span,
        .lead = lead_span,
        .line_end = line_end,
        .line_start = line_start,
        .origin = target.origin,
    });
}

fn text_read(
    ignores: *Ignores,
    io: std.Io,
    file: std.Io.File,
) error{ TextExhausted, Unreadable }!void {
    if (builtin.target.os.tag != .windows) assert(file.handle >= 0);

    ignores.text.clear();

    var reader = file.reader(io, &.{});

    const length = reader.interface.readSliceShort(ignores.text.bytes) catch {
        return error.Unreadable;
    };

    if (length == ignores.text.bytes.len) return error.TextExhausted;

    ignores.text.length = @intCast(length);

    assert(ignores.text.count() < ignores.text.capacity());
}

fn lines_compile(ignores: *Ignores) CapacityError!void {
    const text = ignores.text.const_slice();
    var lines = std.mem.splitScalar(u8, text, '\n');
    var line_count: u32 = 0;

    while (lines.next()) |line| {
        line_count += 1;

        assert(line_count <= text.len + 1);

        const held = switch (try compiled(&ignores.patterns, line)) {
            .skipped => continue,
            .line => |held| held,
        };

        if (ignores.lines.full()) return error.LinesExhausted;

        ignores.lines.push(held);
    }
}

fn compiled(patterns: *pattern_module.Table, line: []const u8) CapacityError!Compiled {
    assert(line.len <= std.math.maxInt(u32));

    const parsed = parse_line(line) orelse return .skipped;

    const row = patterns.compile(parsed.pattern) catch |err| {
        return skipped_or_exhausted(err);
    };

    assert(row.start <= row.end);

    return .{
        .line = .{
            .anchored = parsed.anchored,
            .directory_only = parsed.directory_only,
            .negated = parsed.negated,
            .row = row,
        },
    };
}

fn parse_line(line: []const u8) ?ParsedLine {
    assert(line.len <= std.math.maxInt(u32));

    var text = line;

    if (text.len > 0) {
        if (text[text.len - 1] == '\r') text = text[0 .. text.len - 1];
    }

    text = trim_trailing_spaces(text);
    if (text.len == 0) return null;
    if (text[0] == '#') return null;

    const negated = text[0] == '!';

    if (negated) text = text[1..];
    if (text.len == 0) return null;

    const directory_only = text[text.len - 1] == '/';

    if (directory_only) text = text[0 .. text.len - 1];
    if (text.len == 0) return null;

    const leading = text[0] == '/';
    const anchored = leading or std.mem.findScalar(u8, text, '/') != null;

    if (leading) text = text[1..];
    if (text.len == 0) return null;

    assert(text.len <= line.len);

    return .{
        .anchored = anchored,
        .directory_only = directory_only,
        .negated = negated,
        .pattern = text,
    };
}

fn trim_trailing_spaces(line: []const u8) []const u8 {
    assert(line.len <= std.math.maxInt(u32));

    var end = line.len;

    for (0..line.len) |_| {
        if (end == 0) break;
        if (line[end - 1] != ' ') break;

        var slashes: usize = 0;

        for (0..end - 1) |_| {
            if (line[end - 2 - slashes] != '\\') break;

            slashes += 1;
        }

        if (slashes % 2 == 1) break;

        end -= 1;
    }

    assert(end <= line.len);

    return line[0..end];
}

fn skipped_or_exhausted(err: pattern_module.Error) CapacityError!Compiled {
    return switch (err) {
        error.BytesExhausted => error.TextExhausted,
        error.ClassesExhausted => error.LinesExhausted,
        error.InvalidPattern => .skipped,
    };
}

fn holds_repository(io: std.Io, directory: []const u8) bool {
    assert(directory.len > 0);

    for (repository_markers) |marker| {
        var buffer: [path_platform.path_bytes_max]u8 = undefined;
        const parts: path.Join = .{ .base = directory, .relative = marker };

        const length = path.join(&buffer, &parts) catch |err| switch (err) {
            error.Overflow => continue,
        };

        assert(length <= buffer.len);

        if (path.stat_of(io, buffer[0..length]) != null) return true;
    }

    return false;
}

fn interned(arena: *bounded.Buffer, bytes: []const u8) ?Span {
    assert(bytes.len <= std.math.maxInt(u32));

    const offset = arena.count();

    arena.push(bytes) catch |err| switch (err) {
        error.Overflow => return null,
    };

    assert(arena.count() - offset == bytes.len);

    return .{ .offset = offset, .length = @intCast(bytes.len) };
}

fn lead_of(absolute: []const u8, end: u32) []const u8 {
    assert(end <= absolute.len);

    var rest = absolute[end..];

    for (0..rest.len) |_| {
        if (rest.len == 0) break;
        if (!path.is_separator(rest[0])) break;

        rest = rest[1..];
    }

    assert(rest.len <= absolute.len - end);

    return rest;
}

fn relative_to(under: *const UnderPath) ?[]const u8 {
    assert(under.directory.len > 0);

    if (!std.mem.startsWith(u8, under.held, under.directory)) return null;

    const rest = under.held[under.directory.len..];
    if (rest.len == 0) return rest;
    if (path.is_separator(under.directory[under.directory.len - 1])) return rest;
    if (path.is_separator(rest[0])) return rest[1..];
    return null;
}

fn subject_write(scratch: *bounded.Buffer, subject: *const AnchoredPath) error{Overflow}!void {
    assert(subject.relative.len > 0);
    assert(subject.lead.len <= std.math.maxInt(u32));

    scratch.clear();

    if (subject.lead.len > 0) {
        try portable_push(scratch, subject.lead);
        try scratch.push_byte(path.separator);
    }

    try portable_push(scratch, subject.relative);
}

fn name_of(relative: []const u8) []const u8 {
    assert(relative.len > 0);

    var start = relative.len;

    for (0..relative.len) |_| {
        if (start == 0) break;
        if (path.is_separator(relative[start - 1])) break;

        start -= 1;
    }

    assert(start <= relative.len);

    return relative[start..];
}

fn portable_push(scratch: *bounded.Buffer, bytes: []const u8) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const start = scratch.count();

    if (path_platform.platform_native == .windows) {
        for (bytes) |byte| {
            try scratch.push_byte(if (path.is_separator(byte)) path.separator else byte);
        }
    } else {
        try scratch.push(bytes);
    }

    assert(scratch.count() - start == bytes.len);
}

fn tree_test(temporary: *std.testing.TmpDir, files: []const Written) !Root {
    assert(files.len <= std.math.maxInt(u32));

    const io = std.testing.io;
    var root: Root = .{ .bytes = undefined, .length = 0 };
    const written = try std.mem.print(&root.bytes, ".zig-cache/tmp/{s}", .{&temporary.sub_path});

    root.length = @intCast(written.len);

    for (files) |file| {
        const parent = std.Io.Dir.path.dirname(file.relative);

        if (parent) |directory| try temporary.dir.createDirPath(io, directory);

        try temporary.dir.writeFile(io, .{ .sub_path = file.relative, .data = file.text });
    }

    return root;
}

fn expect_walked(root: []const u8, expected: []const []const u8) !void {
    assert(root.len > 0);
    assert(expected.len <= std.math.maxInt(u32));

    try expect_walked_with(root, options_default, expected);
}

fn expect_walked_excluding(
    options: *const struct { excludes: []const u8, root: []const u8 },
    expected: []const []const u8,
) !void {
    assert(options.root.len > 0);
    assert(options.excludes.len > 0);
    assert(expected.len <= std.math.maxInt(u32));

    try expect_walked_from(
        options.root,
        &.{ .excludes = options.excludes, .options = options_default },
        expected,
    );
}

fn expect_walked_with(
    root: []const u8,
    options: Options,
    expected: []const []const u8,
) !void {
    assert(root.len > 0);

    try expect_walked_from(root, &.{ .excludes = null, .options = options }, expected);
}

fn expect_walked_from(
    root: []const u8,
    source: *const struct { excludes: ?[]const u8, options: Options },
    expected: []const []const u8,
) !void {
    assert(root.len <= std.math.maxInt(u32));
    if (source.excludes) |held| assert(held.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var walk = try FileWalk.init(gpa, capacity_walk_test);
    defer walk.deinit(gpa);

    var ignores = try Ignores.init(gpa, capacity_test, source.options);
    defer ignores.deinit(gpa);

    if (source.excludes) |held| try ignores.excludes_set(.{ .path = held });

    try walk.run(io, root, &.{
        .excludes = null,
        .ignores = &ignores,
        .skipped = &.{".git"},
    });

    walk.sort();

    try expectEqual(expected.len, walk.count());

    var walked_paths = walk.paths();

    for (expected) |relative| {
        const walked = walked_paths.next() orelse return error.TestUnexpectedResult;

        try expectEqualStrings(relative, walked[root.len + 1 ..]);
    }
}

test Ignores {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "*.log\n" },
        .{ .relative = "debug.log", .text = "" },
        .{ .relative = "main.rs", .text = "" },
    });

    var ignores = try Ignores.init(gpa, capacity_test, .{ .parents = false });
    defer ignores.deinit(gpa);

    var walk = try FileWalk.init(gpa, capacity_walk_test);
    defer walk.deinit(gpa);

    var log_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const log_parts: path.Join = .{ .base = root.slice(), .relative = "debug.log" };
    const log_length = try path.join(&log_buffer, &log_parts);

    try walk.run(io, root.slice(), &.{ .excludes = null, .ignores = &ignores, .skipped = &.{} });
    try expectEqual(2, walk.count());
    try expect(ignores.covers(log_buffer[0..log_length], .file));
}

test "a bare name is ignored at any depth" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "notes.txt\n" },
        .{ .relative = "notes.txt", .text = "" },
        .{ .relative = "deep/notes.txt", .text = "" },
        .{ .relative = "deep/page.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "deep/page.html" });
}

test "a trailing slash names a directory and takes everything under it" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "build/\n" },
        .{ .relative = "build", .text = "" },
        .{ .relative = "build.html", .text = "" },
        .{ .relative = "out/build/page.html", .text = "" },
        .{ .relative = "templates/page.html", .text = "" },
    });

    try expect_walked(
        root.slice(),
        &.{ ".gitignore", "build", "build.html", "templates/page.html" },
    );
}

test "a slash anchors a pattern to its own directory" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "/vendor/*.html\n" },
        .{ .relative = "vendor/widget.html", .text = "" },
        .{ .relative = "nested/vendor/widget.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "nested/vendor/widget.html" });
}

test "a leading slash anchors a bare name to its own directory" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "/vendor\n" },
        .{ .relative = "vendor/widget.html", .text = "" },
        .{ .relative = "nested/vendor/widget.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "nested/vendor/widget.html" });
}

test "a negation takes an earlier match back" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "*.html\n!keep.html\n" },
        .{ .relative = "keep.html", .text = "" },
        .{ .relative = "page.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "keep.html" });
}

test "a file under an ignored directory cannot be re included" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "build/\n!build/keep.html\n" },
        .{ .relative = "build/keep.html", .text = "" },
        .{ .relative = "page.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "page.html" });
}

test "a nested file governs its own directory and wins over the root" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "*.log\n" },
        .{ .relative = "app/.gitignore", .text = "!debug.log\ncache/\n" },
        .{ .relative = "app/debug.log", .text = "" },
        .{ .relative = "app/cache/page.html", .text = "" },
        .{ .relative = "app/page.html", .text = "" },
        .{ .relative = "root.log", .text = "" },
    });

    try expect_walked(
        root.slice(),
        &.{ ".gitignore", "app/.gitignore", "app/debug.log", "app/page.html" },
    );
}

test "a file above the root governs the root by its own spelling" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".gitignore", .text = "/project/build/\n*.tmp\n" },
        .{ .relative = "project/build/page.html", .text = "" },
        .{ .relative = "project/page.html", .text = "" },
        .{ .relative = "project/scratch.tmp", .text = "" },
    });

    var project: [path_platform.path_bytes_max]u8 = undefined;
    const length = try path.join(&project, &.{ .base = root.slice(), .relative = "project" });

    try expect_walked(project[0..length], &.{"page.html"});
}

test "the repository exclude file ranks below every gitignore" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".git/info/exclude", .text = "*.tmp\nkeep.html\n" },
        .{ .relative = ".gitignore", .text = "!keep.html\n" },
        .{ .relative = "keep.html", .text = "" },
        .{ .relative = "page.html", .text = "" },
        .{ .relative = "scratch.tmp", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "keep.html", "page.html" });
}

test "a global excludes file governs a repository and nothing outside one" {
    var temporary_global = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_global.cleanup();

    var temporary_repository = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_repository.cleanup();

    var temporary_plain = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_plain.cleanup();

    const global = try tree_test(&temporary_global, &.{
        .{ .relative = "ignore", .text = "*.log\n" },
    });

    const repository = try tree_test(&temporary_repository, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".git/info/exclude", .text = "!kept.log\n" },
        .{ .relative = "debug.log", .text = "" },
        .{ .relative = "kept.log", .text = "" },
    });

    const plain = try tree_test(&temporary_plain, &.{
        .{ .relative = "debug.log", .text = "" },
    });

    var excludes: [path_platform.path_bytes_max]u8 = undefined;
    const length = try path.join(&excludes, &.{ .base = global.slice(), .relative = "ignore" });
    var hermetic = options_default;

    hermetic.parents = false;

    try expect_walked_from(
        repository.slice(),
        &.{ .excludes = excludes[0..length], .options = hermetic },
        &.{"kept.log"},
    );
    try expect_walked_from(
        plain.slice(),
        &.{ .excludes = excludes[0..length], .options = hermetic },
        &.{"debug.log"},
    );
}

const options_crate: Options = .{
    .dot_ignore = true,
    .git = true,
    .parents = true,
    .repository_required = true,
};

test "a dot ignore file is honoured with or without a repository" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".ignore", .text = "templates/y.html\n" },
        .{ .relative = "templates/x.html", .text = "" },
        .{ .relative = "templates/y.html", .text = "" },
    });

    var alone = options_crate;

    alone.git = false;
    alone.parents = false;

    try expect_walked_with(root.slice(), alone, &.{ ".ignore", "templates/x.html" });
    try expect_walked_with(root.slice(), options_crate, &.{ ".ignore", "templates/x.html" });
}

test "a gitignore needs a repository when one is required" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "*.html\n" },
        .{ .relative = "page.html", .text = "" },
    });

    var detached = options_crate;

    detached.parents = false;

    try expect_walked_with(root.slice(), detached, &.{ ".gitignore", "page.html" });

    try temporary.dir.createDirPath(io, ".git");

    try expect_walked_with(root.slice(), detached, &.{".gitignore"});
}

test "a dot ignore file outranks every gitignore" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".gitignore", .text = "keep.html\n!drop.html\n" },
        .{ .relative = "app/.ignore", .text = "!keep.html\ndrop.html\n" },
        .{ .relative = "app/drop.html", .text = "" },
        .{ .relative = "app/keep.html", .text = "" },
        .{ .relative = "keep.html", .text = "" },
    });

    try expect_walked_with(root.slice(), options_crate, &.{
        ".gitignore",
        "app/.ignore",
        "app/keep.html",
    });
}

test "a gitignore above a nested repository does not reach into it" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".gitignore", .text = "*.tmp\n" },
        .{ .relative = "inner/.git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = "inner/kept.tmp", .text = "" },
        .{ .relative = "outer.tmp", .text = "" },
    });

    try expect_walked_with(root.slice(), options_crate, &.{ ".gitignore", "inner/kept.tmp" });
}

test "a dot ignore file above the root governs it without a repository" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".ignore", .text = "/project/build/\n*.tmp\n" },
        .{ .relative = "project/build/page.html", .text = "" },
        .{ .relative = "project/page.html", .text = "" },
        .{ .relative = "project/scratch.tmp", .text = "" },
    });

    var project: [path_platform.path_bytes_max]u8 = undefined;
    const length = try path.join(&project, &.{ .base = root.slice(), .relative = "project" });
    var walked_alone = options_crate;

    walked_alone.parents = false;

    try expect_walked_with(project[0..length], options_crate, &.{"page.html"});

    try expect_walked_with(project[0..length], walked_alone, &.{
        "build/page.html",
        "page.html",
        "scratch.tmp",
    });
}

test "the exclude file of a repository above the root governs it" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".git/info/exclude", .text = "*.log\n" },
        .{ .relative = "project/debug.log", .text = "" },
        .{ .relative = "project/page.html", .text = "" },
    });

    var project: [path_platform.path_bytes_max]u8 = undefined;
    const length = try path.join(&project, &.{ .base = root.slice(), .relative = "project" });

    try expect(path.is_directory(io, project[0..length]));
    try expect_walked_with(project[0..length], options_crate, &.{"page.html"});
}

test "comments and blank lines are not patterns" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = "# nothing here\n\n   \n" },
        .{ .relative = "page.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "page.html" });
}

test "the tables are cleared between walks" {
    const gpa = std.testing.allocator;
    var temporary_ignored = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_ignored.cleanup();

    var temporary_plain = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_plain.cleanup();

    const root_ignored = try tree_test(&temporary_ignored, &.{
        .{ .relative = ".gitignore", .text = "*.html\n" },
        .{ .relative = "page.html", .text = "" },
    });

    var walk = try FileWalk.init(gpa, capacity_walk_test);
    defer walk.deinit(gpa);

    var detached = options_default;

    detached.parents = false;

    var ignores = try Ignores.init(gpa, capacity_test, detached);
    defer ignores.deinit(gpa);

    const options: FileWalk.Options = .{ .excludes = null, .ignores = &ignores, .skipped = &.{} };
    const io = std.testing.io;

    try walk.run(io, root_ignored.slice(), &options);
    try expectEqual(1, ignores.count());

    const root_plain = try tree_test(&temporary_plain, &.{
        .{ .relative = "page.html", .text = "" },
    });

    try walk.run(io, root_plain.slice(), &options);
    try expectEqual(0, ignores.count());
    try expectEqual(1, walk.count());
}

test "an ignore file that cannot be read is passed over like a missing one" {
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore/inner.txt", .text = "" },
        .{ .relative = "page.html", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore/inner.txt", "page.html" });
}

test "an ignore line too large for the pattern table refuses the walk" {
    const gpa = std.testing.allocator;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const lead = "*.log\n";
    const class = "[ab]";
    const class_count = capacity_test.line_count_max + 1;
    var text: [lead.len + class.len * class_count + 1]u8 = undefined;

    @memcpy(text[0..lead.len], lead);

    for (0..class_count) |index| {
        @memcpy(text[lead.len + index * class.len ..][0..class.len], class);
    }

    text[text.len - 1] = '\n';

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = &text },
        .{ .relative = "page.html", .text = "" },
    });

    var detached = options_default;

    detached.parents = false;

    var ignores = try Ignores.init(gpa, capacity_test, detached);
    defer ignores.deinit(gpa);

    const io = std.testing.io;

    try expectError(error.LinesExhausted, ignores.read(io, root.slice()));

    var walk = try FileWalk.init(gpa, capacity_walk_test);
    defer walk.deinit(gpa);

    const options: FileWalk.Options = .{ .excludes = null, .ignores = &ignores, .skipped = &.{} };

    try expectError(error.IgnoresExhausted, walk.run(io, root.slice(), &options));
}

test "a reconfigured table reads by its new options" {
    const gpa = std.testing.allocator;
    var ignores = try Ignores.init(gpa, capacity_test, options_default);
    defer ignores.deinit(gpa);

    try expect(ignores.options.git);
    try expect(!ignores.options.dot_ignore);

    ignores.options_set(options_crate);

    try expect(ignores.options.dot_ignore);
    try expect(ignores.options.repository_required);

    const overlong: [path_platform.path_bytes_max + 1]u8 = @splat('a');

    try expectError(error.PathTooLong, ignores.excludes_set(.{ .path = &overlong }));
}

test "a repository local git config excludes file overrides the global excludes file" {
    var temporary_global = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_global.cleanup();

    var temporary_repository = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_repository.cleanup();

    const global = try tree_test(&temporary_global, &.{
        .{ .relative = "ignore", .text = "global.py\n" },
    });

    const repository = try tree_test(&temporary_repository, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".git/config", .text = "[core]\n\texcludesFile = local_ignore\n" },
        .{ .relative = "local_ignore", .text = "local.py\n" },
        .{ .relative = "global.py", .text = "" },
        .{ .relative = "local.py", .text = "" },
        .{ .relative = "keep.py", .text = "" },
    });

    var excludes: [path_platform.path_bytes_max]u8 = undefined;
    const length = try path.join(&excludes, &.{ .base = global.slice(), .relative = "ignore" });
    var hermetic = options_default;

    hermetic.parents = false;

    try expect_walked_from(
        repository.slice(),
        &.{ .excludes = excludes[0..length], .options = hermetic },
        &.{ "global.py", "keep.py", "local_ignore" },
    );
}

test "an empty local core excludes file disables the global excludes file" {
    var temporary_global = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_global.cleanup();

    var temporary_repository = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_repository.cleanup();

    const global = try tree_test(&temporary_global, &.{
        .{ .relative = "ignore", .text = "global.py\n" },
    });

    const repository = try tree_test(&temporary_repository, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = ".git/config", .text = "[core]\n\texcludesFile =\n" },
        .{ .relative = "global.py", .text = "" },
        .{ .relative = "keep.py", .text = "" },
    });

    var excludes: [path_platform.path_bytes_max]u8 = undefined;
    const length = try path.join(&excludes, &.{ .base = global.slice(), .relative = "ignore" });
    var hermetic = options_default;

    hermetic.parents = false;

    try expect_walked_from(
        repository.slice(),
        &.{ .excludes = excludes[0..length], .options = hermetic },
        &.{ "global.py", "keep.py" },
    );
}

test "every repository of a walk gets the excludes file of its own branch" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const root = try tree_test(&temporary, &.{
        .{ .relative = "home/first", .text = "a.py\n" },
        .{ .relative = "home/second", .text = "b.py\n" },
        .{ .relative = "tree/one/.git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = "tree/one/a.py", .text = "" },
        .{ .relative = "tree/one/b.py", .text = "" },
        .{ .relative = "tree/one/inner/.git/HEAD", .text = "ref: refs/heads/dev\n" },
        .{ .relative = "tree/one/inner/a.py", .text = "" },
        .{ .relative = "tree/one/inner/b.py", .text = "" },
        .{ .relative = "tree/two/.git", .text = "gitdir: ../one/.git/worktrees/two\n" },
        .{ .relative = "tree/one/.git/worktrees/two/HEAD", .text = "ref: refs/heads/x\n" },
        .{ .relative = "tree/one/.git/worktrees/two/commondir", .text = "../..\n" },
        .{ .relative = "tree/one/.git/info/exclude", .text = "c.py\n" },
        .{ .relative = "tree/two/a.py", .text = "" },
        .{ .relative = "tree/two/c.py", .text = "" },
    });

    var real_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const real = path.real_path(io, root.slice(), &real_buffer).?;
    var home_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const home_length = try path.join(&home_buffer, &.{ .base = real, .relative = "home" });
    const home = home_buffer[0..home_length];

    if (path_platform.platform_native == .windows) std.mem.replaceScalar(u8, home, '\\', '/');

    var text_buffer: [2 * path_platform.path_bytes_max]u8 = undefined;

    const text = try std.mem.print(
        &text_buffer,
        "[core]\n\texcludesfile = {s}/first\n[includeIf \"onbranch:dev\"]\n\tpath = dev.cfg\n",
        .{home},
    );

    try temporary.dir.writeFile(io, .{ .sub_path = "home/.gitconfig", .data = text });

    var dev_buffer: [2 * path_platform.path_bytes_max]u8 = undefined;
    const dev = try std.mem.print(&dev_buffer, "[core]\n\texcludesfile = {s}/second\n", .{home});

    try temporary.dir.writeFile(io, .{ .sub_path = "home/dev.cfg", .data = dev });

    const environment: Environment = .{
        .application_data = null,
        .configuration_home = null,
        .git_config_nosystem = "1",
        .home = home,
        .override = null,
    };

    var ignores = try Ignores.init(gpa, capacity_test, options_default);
    defer ignores.deinit(gpa);

    var buffer: [path_platform.path_bytes_max]u8 = undefined;

    try ignores.excludes_set(Excludes.path_of(io, &environment, &buffer).?);

    var walk = try FileWalk.init(gpa, capacity_walk_test);
    defer walk.deinit(gpa);

    var tree_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const tree_length = try path.join(&tree_buffer, &.{ .base = real, .relative = "tree" });
    const tree = tree_buffer[0..tree_length];

    try walk.run(io, tree, &.{
        .excludes = null,
        .ignores = &ignores,
        .skipped = &.{".git"},
    });

    walk.sort();

    const expected = [_][]const u8{ "one/b.py", "one/inner/a.py" };
    var walked_paths = walk.paths();

    try expectEqual(expected.len, walk.count());

    for (expected) |relative| {
        const walked = walked_paths.next() orelse return error.TestUnexpectedResult;

        try expectEqualStrings(relative, walked[tree.len + 1 ..]);
    }
}

test "a relative global excludes file resolves against the repository root from a subdirectory" {
    var temporary_repository = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_repository.cleanup();

    const repository = try tree_test(&temporary_repository, &.{
        .{ .relative = ".git/HEAD", .text = "ref: refs/heads/main\n" },
        .{ .relative = "rel_ignore", .text = "hidden.py\n" },
        .{ .relative = "sub/hidden.py", .text = "" },
        .{ .relative = "sub/keep.py", .text = "" },
    });

    var sub: [path_platform.path_bytes_max]u8 = undefined;
    const sub_length = try path.join(&sub, &.{ .base = repository.slice(), .relative = "sub" });

    try expect_walked_from(
        sub[0..sub_length],
        &.{ .excludes = "rel_ignore", .options = options_default },
        &.{"keep.py"},
    );
}

test "gitignore dialect follows git wildmatch rather than config globs" {
    var temporary_braces = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_braces.cleanup();

    const braces = try tree_test(&temporary_braces, &.{
        .{ .relative = ".gitignore", .text = "{a,b}.py\n" },
        .{ .relative = "a.py", .text = "" },
        .{ .relative = "b.py", .text = "" },
        .{ .relative = "{a,b}.py", .text = "" },
        .{ .relative = "sub/{a,b}.py", .text = "" },
    });

    try expect_walked(braces.slice(), &.{ ".gitignore", "a.py", "b.py" });

    var temporary_stars = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_stars.cleanup();

    const stars = try tree_test(&temporary_stars, &.{
        .{ .relative = ".gitignore", .text = "a**b.py\nfoo**\na/***/c.py\n" },
        .{ .relative = "ab.py", .text = "" },
        .{ .relative = "aXb.py", .text = "" },
        .{ .relative = "foo.py", .text = "" },
        .{ .relative = "foo/bar.py", .text = "" },
        .{ .relative = "a/c.py", .text = "" },
        .{ .relative = "a/x/y/c.py", .text = "" },
        .{ .relative = "keep.py", .text = "" },
    });

    try expect_walked(stars.slice(), &.{ ".gitignore", "keep.py" });

    var temporary_dotslash = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_dotslash.cleanup();

    const dotslash = try tree_test(&temporary_dotslash, &.{
        .{ .relative = ".gitignore", .text = "./a.py\n" },
        .{ .relative = "a.py", .text = "" },
        .{ .relative = "sub/a.py", .text = "" },
    });

    try expect_walked(dotslash.slice(), &.{ ".gitignore", "a.py", "sub/a.py" });

    var temporary_posix = std.testing.tmpDir(.{ .iterate = false });
    defer temporary_posix.cleanup();

    const posix = try tree_test(&temporary_posix, &.{
        .{ .relative = ".gitignore", .text = "[[:upper:]]b.py\n[[:digit:]]d.py\n" },
        .{ .relative = "Ab.py", .text = "" },
        .{ .relative = "cb.py", .text = "" },
        .{ .relative = "0d.py", .text = "" },
        .{ .relative = "xd.py", .text = "" },
    });

    try expect_walked(posix.slice(), &.{ ".gitignore", "cb.py", "xd.py" });
}

test "gitignore keeps leading spaces and trailing tabs and trims unescaped spaces" {
    if (builtin.target.os.tag == .windows) return;

    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const rules =
        " lead.py\n" ++
        "a.py\t\n" ++
        "b.py   \r\n" ++
        "c.py\\ \n" ++
        "d.py\\\\ \n" ++
        "e.py\\  \n" ++
        "\\#hash.py\n" ++
        "\\!bang.py\n";

    const root = try tree_test(&temporary, &.{
        .{ .relative = ".gitignore", .text = rules },
        .{ .relative = " lead.py", .text = "" },
        .{ .relative = "lead.py", .text = "" },
        .{ .relative = "a.py", .text = "" },
        .{ .relative = "a.py\t", .text = "" },
        .{ .relative = "b.py", .text = "" },
        .{ .relative = "c.py", .text = "" },
        .{ .relative = "c.py ", .text = "" },
        .{ .relative = "d.py\\", .text = "" },
        .{ .relative = "e.py ", .text = "" },
        .{ .relative = "#hash.py", .text = "" },
        .{ .relative = "!bang.py", .text = "" },
    });

    try expect_walked(root.slice(), &.{ ".gitignore", "a.py", "c.py", "lead.py" });
}

const OracleCase = struct {
    gitignore: []const u8,
    kind: Kind,
    subject: []const u8,
};

fn git_check_ignored(
    gpa: std.mem.Allocator,
    io: std.Io,
    options: *const struct { directory: []const u8, subject: []const u8 },
    kind: Kind,
) !bool {
    assert(options.directory.len > 0);
    assert(options.subject.len > 0);

    var path_buffer: [path_platform.path_bytes_max]u8 = undefined;

    const argument = if (kind == .directory)
        try std.mem.print(&path_buffer, "{s}/", .{options.subject})
    else
        options.subject;

    const done = try std.process.run(gpa, io, .{
        .argv = &.{
            "git",
            "-C",
            options.directory,
            "-c",
            "core.excludesFile=/dev/null",
            "check-ignore",
            "--no-index",
            "--",
            argument,
        },
    });

    defer gpa.free(done.stderr);
    defer gpa.free(done.stdout);

    return switch (done.term) {
        .exited => |code| switch (code) {
            0 => true,
            1 => false,
            else => error.TestUnexpectedResult,
        },
        else => error.TestUnexpectedResult,
    };
}

test "gitignore dialect matches git check-ignore oracle" {
    if (builtin.target.os.tag == .windows) return;

    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    var root_buffer: [path_platform.path_bytes_max]u8 = undefined;
    const root = root_buffer[0..try temporary.dir.realPath(io, &root_buffer)];

    const init_done = try std.process.run(gpa, io, .{
        .argv = &.{ "git", "-C", root, "init", "-q" },
    });

    defer gpa.free(init_done.stderr);
    defer gpa.free(init_done.stdout);

    switch (init_done.term) {
        .exited => |code| try expectEqual(0, code),
        else => return error.TestUnexpectedResult,
    }

    const cases = [_]OracleCase{
        .{ .gitignore = "{a,b}.py\n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "{a,b}.py\n", .kind = .file, .subject = "b.py" },
        .{ .gitignore = "{a,b}.py\n", .kind = .file, .subject = "{a,b}.py" },
        .{ .gitignore = "{a,b}.py\n", .kind = .file, .subject = "sub/{a,b}.py" },
        .{ .gitignore = "a**b.py\n", .kind = .file, .subject = "ab.py" },
        .{ .gitignore = "a**b.py\n", .kind = .file, .subject = "aXb.py" },
        .{ .gitignore = "a**b.py\n", .kind = .file, .subject = "a/b.py" },
        .{ .gitignore = "foo**\n", .kind = .file, .subject = "foo.py" },
        .{ .gitignore = "foo**\n", .kind = .directory, .subject = "foo" },
        .{ .gitignore = "./a.py\n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "./a.py\n", .kind = .file, .subject = "sub/a.py" },
        .{ .gitignore = "[[:upper:]]b.py\n", .kind = .file, .subject = "Ab.py" },
        .{ .gitignore = "[[:upper:]]b.py\n", .kind = .file, .subject = "ab.py" },
        .{ .gitignore = "[[:xdigit:]]h.py\n", .kind = .file, .subject = "Fh.py" },
        .{ .gitignore = "[[:xdigit:]]h.py\n", .kind = .file, .subject = "gh.py" },
        .{ .gitignore = "[a[:digit:]z]x\n", .kind = .file, .subject = "5x" },
        .{ .gitignore = "[a[:bad:]]x\n", .kind = .file, .subject = "ax" },
        .{ .gitignore = " lead.py\n", .kind = .file, .subject = " lead.py" },
        .{ .gitignore = " lead.py\n", .kind = .file, .subject = "lead.py" },
        .{ .gitignore = "a.py\t\n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "a.py\t\n", .kind = .file, .subject = "a.py\t" },
        .{ .gitignore = "a.py   \n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "a.py\\ \n", .kind = .file, .subject = "a.py " },
        .{ .gitignore = "a.py\\ \n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "a.py\\\\ \n", .kind = .file, .subject = "a.py\\" },
        .{ .gitignore = "a.py\\  \n", .kind = .file, .subject = "a.py " },
        .{ .gitignore = "a.py\r\n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "a.py\r\r\n", .kind = .file, .subject = "a.py" },
        .{ .gitignore = "a.py\r\r\n", .kind = .file, .subject = "a.py\r" },
        .{ .gitignore = "   \n", .kind = .file, .subject = "   " },
        .{ .gitignore = "\t\n", .kind = .file, .subject = "\t" },
        .{ .gitignore = "\\#foo\n", .kind = .file, .subject = "#foo" },
        .{ .gitignore = "\\!foo\n", .kind = .file, .subject = "!foo" },
        .{ .gitignore = " #foo\n", .kind = .file, .subject = " #foo" },
        .{ .gitignore = " !foo\n", .kind = .file, .subject = " !foo" },
        .{ .gitignore = "foo/   \n", .kind = .directory, .subject = "foo" },
        .{ .gitignore = "foo/   \n", .kind = .file, .subject = "foo" },
        .{ .gitignore = "foo/**\n", .kind = .file, .subject = "foo/a" },
        .{ .gitignore = "foo/**\n", .kind = .file, .subject = "foo" },
        .{ .gitignore = "**/foo\n", .kind = .file, .subject = "foo" },
        .{ .gitignore = "**/foo\n", .kind = .file, .subject = "a/b/foo" },
        .{ .gitignore = "a/**/b\n", .kind = .file, .subject = "a/b" },
        .{ .gitignore = "a/**/b\n", .kind = .file, .subject = "a/x/y/b" },
        .{ .gitignore = "a/***/b\n", .kind = .file, .subject = "a/x/y/b" },
        .{ .gitignore = "a/**b\n", .kind = .file, .subject = "a/xb" },
        .{ .gitignore = "a/**b\n", .kind = .file, .subject = "a/x/b" },
        .{ .gitignore = "a**/b\n", .kind = .file, .subject = "ax/b" },
        .{ .gitignore = "a**/b\n", .kind = .file, .subject = "a/x/b" },
        .{ .gitignore = "[c-a]x\n", .kind = .file, .subject = "cx" },
        .{ .gitignore = "[c-a]x\n", .kind = .file, .subject = "bx" },
        .{ .gitignore = "[a-c-e]x\n", .kind = .file, .subject = "-x" },
        .{ .gitignore = "[a-c-e]x\n", .kind = .file, .subject = "dx" },
        .{ .gitignore = "[\\]]a\n", .kind = .file, .subject = "]a" },
        .{ .gitignore = "a\\*b\n", .kind = .file, .subject = "a*b" },
        .{ .gitignore = "a\\*b\n", .kind = .file, .subject = "axb" },
    };

    var detached = options_default;

    detached.parents = false;

    var ignores = try Ignores.init(gpa, capacity_test, detached);
    defer ignores.deinit(gpa);

    var full_buffer: [path_platform.path_bytes_max]u8 = undefined;

    for (cases) |case| {
        try temporary.dir.writeFile(io, .{ .sub_path = ".gitignore", .data = case.gitignore });

        ignores.clear();
        try ignores.read(io, root);

        const full_length = try path.join(&full_buffer, &.{
            .base = root,
            .relative = case.subject,
        });

        const ours = ignores.covers(full_buffer[0..full_length], case.kind);

        const expected = try git_check_ignored(
            gpa,
            io,
            &.{ .directory = root, .subject = case.subject },
            case.kind,
        );

        try expectEqual(expected, ours);
    }
}

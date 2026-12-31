const std = @import("std");
const assert = std.debug.assert;
const Body = literal.Body;
const Checker = @import("checker.zig").Checker;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const Scanner = scanner_module.Scanner;
const cpython = @import("../cpython.zig");
const identifier = @import("../identifier.zig");
const literal = cpython.literal;
const scanner_module = cpython.scanner;

pub const Jobs = struct {
    count: u32,
    items: [jobs_max]Job,

    pub fn reset(jobs: *Jobs) void {
        jobs.count = 0;
    }
};

const Job = struct {
    anchor: u32,
    is_bytes: bool,
    is_first: bool,
    is_scanning: bool,
    scanner: Scanner,
    string: u32,
};

pub const Shift = struct {
    columns: u32,
    lines: u32,
};

const blanks = " \t\r\n\x0c";
const format_ascii = literal.format_bytes ++ ".";
const jobs_max: u32 = 16;
const version: PythonVersion = .py38;

pub fn proceed(c: *Checker) void {
    assert(c.jobs.count > 0);

    const job = &c.jobs.items[c.jobs.count - 1];

    for (0..c.source.len + 2) |_| {
        const is_open = if (job.is_scanning) field_next(c, job) else string_next(c, job);

        if (!is_open) return;
    }

    unreachable;
}

pub fn measure(text: []const u8) Shift {
    assert(text.len <= std.math.maxInt(u32));

    const ending = std.mem.findLastAny(u8, text, "\r\n") orelse 0;
    const pairs = std.mem.count(u8, text, "\r\n");
    const breaks = std.mem.count(u8, text, "\n") + std.mem.count(u8, text, "\r");

    return .{ .columns = @intCast(text.len - ending), .lines = @intCast(breaks - pairs) };
}

pub fn shift_of(options: *const struct { field: []const u8, text: []const u8 }) Shift {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.field.len > 1);

    const offset = field_find(&.{
        .field = options.field,
        .text = options.text,
    }) orelse return .{ .columns = 0, .lines = 0 };

    return measure(options.text[0..offset]);
}

pub fn start(c: *Checker, anchor: u32) void {
    assert(anchor < c.tree.count);

    const node = c.tree.at(anchor);
    const first = if (node.rule == .token) anchor else node.first;

    assert(c.tree.takes(first, .string));

    if (c.jobs.count == jobs_max) {
        c.is_exhausted = true;

        return;
    }

    c.jobs.items[c.jobs.count] = .{
        .anchor = anchor,
        .is_bytes = false,
        .is_first = true,
        .is_scanning = false,
        .scanner = undefined,
        .string = first,
    };

    c.jobs.count += 1;

    proceed(c);
}

fn advance(checker: *Checker, job: *Job) bool {
    const node = checker.tree.at(job.string);
    const is_lone = job.string == job.anchor;

    assert(node.kind == .string);

    job.is_first = false;
    job.string = if (is_lone) 0 else node.next;

    return true;
}

fn field_convert(checker: *Checker, job: *const Job, bounds: scanner_module.Bounds) void {
    assert(bounds.start < bounds.end);

    const text = checker.source[bounds.start + 1 .. bounds.end];

    assert(checker.source[bounds.start] == '{');

    if (std.mem.trimStart(u8, text, blanks).len == 0) {
        return checker.fail(job.anchor, .{ .format = "f-string: empty expression not allowed" });
    }

    const first = checker.tree.count;
    const root = checker.field_parse(.{
        .end = bounds.end + 1,
        .is_field = true,
        .start = bounds.start,
    });

    if (root == 0) return;

    field_shift(checker, job, bounds, first);

    checker.tasks.push(.{ .kind = .expression, .node = root });
    checker.tasks.push(.{ .kind = .strings, .node = job.anchor });
}

fn field_next(checker: *Checker, job: *Job) bool {
    assert(job.is_scanning);

    switch (job.scanner.next()) {
        .failed => |message| checker.fail(job.anchor, message),
        .field => |bounds| field_convert(checker, job, bounds),
        .finished => {
            job.is_scanning = false;

            return advance(checker, job);
        },
        .text => |bounds| {
            const is_raw = job.scanner.body.is_raw;
            const text = checker.source[bounds.start..bounds.end];
            const message = literal.text_message(text, is_raw, version) orelse return true;

            checker.fail(job.anchor, message);
        },
    }

    return false;
}

fn field_shift(checker: *Checker, job: *const Job, bounds: scanner_module.Bounds, first: u32) void {
    assert(bounds.start < bounds.end);
    assert(first < checker.tree.count);

    const anchor = checker.tree.at(job.anchor);
    const string = if (anchor.rule == .token) job.anchor else anchor.first;
    const text = checker.text_of(string);
    const field = checker.source[bounds.start..bounds.end];
    const shift = shift_of(&.{ .field = field, .text = text });
    const columns = anchor.column + @as(i32, @intCast(shift.columns));

    checker.tree.shift(.{ .first = first, .lines = anchor.line - 1 + shift.lines }, columns);
}

fn field_find(options: *const struct { field: []const u8, text: []const u8 }) ?u32 {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.field.len > 1);
    assert(options.field[0] == '{');

    var offset: u32 = 0;

    for (0..options.text.len) |_| {
        const found = std.mem.findPos(u8, options.text, offset, options.field) orelse return null;
        const end = found + options.field.len;
        const is_closed = end < options.text.len and options.text[end] == '}';

        if (is_closed) {
            assert(end <= std.math.maxInt(u32));
            assert(found >= offset);

            return @intCast(found);
        }

        offset = @intCast(found + 1);
    }

    return null;
}

fn string_next(checker: *Checker, job: *Job) bool {
    assert(!job.is_scanning);

    if (job.string == 0) {
        checker.jobs.count -= 1;

        return false;
    }

    const node = checker.tree.at(job.string);
    const body: Body = .of(checker.source, .{ .end = node.end, .start = node.start });

    if (!body.is_format) {
        const text = checker.source[body.start..body.end];
        const has_wide = body.is_bytes and !identifier.is_ascii(text);

        if (has_wide) {
            checker.fail(job.string, .{ .format = format_ascii });

            return false;
        }

        if (literal.body_message(text, &body, version)) |message| {
            checker.fail(job.anchor, message);

            return false;
        }
    }

    const is_mixed = !job.is_first and body.is_bytes != job.is_bytes;

    if (is_mixed) {
        checker.fail(job.anchor, .{ .format = literal.mixed_format });

        return false;
    }

    job.is_bytes = body.is_bytes;

    if (!body.is_format) return advance(checker, job);

    job.is_scanning = true;
    job.scanner = .of(checker.source, body);

    return true;
}

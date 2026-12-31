const std = @import("std");
const assert = std.debug.assert;
const fault_module = @import("fault.zig");
const grammar = @import("grammar.zig");
const literal = @import("literal.zig");
const machine_module = @import("machine.zig");
const raise = @import("raise.zig");
const scanner_module = @import("scanner.zig");
const token_module = @import("token.zig");
const value_module = @import("value.zig");
const Body = literal.Body;
const Bounds = scanner_module.Bounds;
const Machine = machine_module.Machine;
const Scanner = scanner_module.Scanner;
const Token = token_module.Token;
const Value = value_module.Value;

pub const Job = struct {
    index: u32,
    is_bytes: bool,
    is_format: bool,
    is_scanning: bool,
    scanner: Scanner,
    sequence: Value,
};

const Location = struct {
    column: i32,
    lines: u32,
};

const Progress = enum {
    failed,
    pending,
    running,
};

const steps_max: u32 = 1 << 20;

pub fn resume_after(machine: *Machine, is_accepted: bool) void {
    if (!is_accepted) return machine.resolve(.none);

    assert(machine.context().job.is_scanning);

    run(machine);
}

pub fn start(machine: *Machine, sequence: Value) void {
    const job = &machine.context().job;

    assert(!machine.version.at_least(.py312));
    assert(sequence.kind == .sequence);

    job.index = sequence.start;
    job.is_bytes = false;
    job.is_format = false;
    job.is_scanning = false;
    job.sequence = sequence;

    run(machine);
}

fn advance(machine: *Machine, job: *Job) Progress {
    assert(job.is_scanning);

    switch (job.scanner.next()) {
        .failed => |message| return fail(machine, message),
        .field => |bounds| return compile(machine, job, bounds),
        .finished => {
            job.index += 1;
            job.is_scanning = false;
        },
        .text => |bounds| {
            const is_raw = job.scanner.body.is_raw;
            const text = machine.source[bounds.start..bounds.end];

            if (literal.text_message(text, is_raw, machine.version)) |message| {
                return fail(machine, message);
            }
        },
    }

    return .running;
}

fn compile(machine: *Machine, job: *Job, bounds: Bounds) Progress {
    assert(bounds.start <= bounds.end);

    const end = bounds.end;
    const first = bounds.start;
    const source = machine.source;

    assert(source[first] == '{');
    assert(first < end);

    const blanks = std.mem.trimStart(u8, source[first + 1 .. end], " \t\r\n\x0c");

    if (blanks.len == 0) {
        const is_explained = machine.version.at_least(.py311) and source[end] != '}';

        return fail(machine, .{
            .characters = .{ source[end], 0 },
            .format = if (is_explained)
                "f-string: expression required before '%c'"
            else
                "f-string: empty expression not allowed",
        });
    }

    const token = &machine.tokens[job.index];
    const place = location_of(machine, token, first);
    const line = token.line + place.lines;
    const is_relative = !machine.version.at_least(.py310);
    const is_first = place.lines == 0 or is_relative;

    machine.context_open(&.{
        .column_base = if (is_first) token.column + place.column else place.column,
        .is_field = true,
        .line = if (is_relative) 0 else line - 1,
        .line_base = if (is_relative) line - 1 else 0,
        .line_first = if (is_relative) 1 else line,
        .rule = grammar.rule_fstring,
        .window = .{ .end = end + 1, .is_field = true, .start = first },
    });

    return .pending;
}

fn fail(machine: *Machine, message: raise.Message) Progress {
    assert(message.format.len > 0);

    raise.last(machine, &message);

    assert(machine.fault != null);

    return .failed;
}

fn finish(machine: *Machine, job: *Job) void {
    const sequence = job.sequence;
    const end = machine.composites.end_of(sequence);

    assert(job.index == end + 1);

    const kind: grammar.NodeKind = if (job.is_format)
        .joined_string
    else if (job.is_bytes)
        .constant_bytes
    else
        .constant_string;

    machine.resolve(.spanning(kind, .{ .end = end, .start = sequence.start }));
}

fn location_of(machine: *const Machine, token: *const Token, first: u32) Location {
    const source = machine.source;
    var is_blank = true;

    assert(token.start < first);
    assert(source[first] == '{');

    for (source[first + 1 .. token.end]) |byte| {
        switch (byte) {
            '\t', '\x0c', ' ' => {},
            '\n', '\r', '}' => break,
            else => {
                is_blank = false;

                break;
            },
        }
    }

    const text = source[token.start..first];
    const lines = fault_module.line_count(source[token.start..token.end], first - token.start) - 1;

    if (is_blank) return .{ .column = 0, .lines = lines };

    const ending = std.mem.findLastAny(u8, text, "\r\n") orelse {
        return .{ .column = @intCast(text.len), .lines = lines };
    };

    const width: i32 = @intCast(text.len - ending);

    return .{
        .column = if (machine.version.at_least(.py310)) width - 1 else width,
        .lines = lines,
    };
}

fn run(machine: *Machine) void {
    const job = &machine.context().job;

    for (0..steps_max) |_| {
        const progress = if (job.is_scanning)
            advance(machine, job)
        else
            string_begin(machine, job) orelse return finish(machine, job);

        switch (progress) {
            .failed => return machine.resolve(.none),
            .pending => return,
            .running => {},
        }
    }

    machine.exhaust();
}

fn string_begin(machine: *Machine, job: *Job) ?Progress {
    if (job.index > machine.composites.end_of(job.sequence)) return null;

    const token = &machine.tokens[job.index];
    const body: Body = .of(machine.source, .{ .end = token.end, .start = token.start });

    assert(token.kind == .string);

    const is_malformed = !body.is_format and !literal.body_check(machine, &body, job.index);
    if (is_malformed) return .failed;

    const is_mixed = job.index != job.sequence.start and body.is_bytes != job.is_bytes;

    if (is_mixed) {
        return fail(machine, .{ .format = literal.mixed_format });
    }

    job.is_bytes = body.is_bytes;

    if (!body.is_format) {
        job.index += 1;

        return .running;
    }

    job.is_format = true;
    job.is_scanning = true;
    job.scanner = .of(machine.source, body);

    return .running;
}

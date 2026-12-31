const std = @import("std");
const assert = std.debug.assert;
const Checker = @import("pgen.zig").Checker;
const Fault = cpython.Fault;
const Outcome = cpython.Outcome;
const PRNG = @import("../../testing/prng.zig");
const cpython = @import("cpython.zig");
const fuzz = @import("../../testing/fuzz.zig");

const Harness = struct {
    checker: Checker,

    fn accepts(harness: *Harness, source: []const u8) bool {
        return harness.outcome_of(source) == .accepted;
    }

    fn check(harness: *Harness, pair: *const Pair) void {
        assert(pair.joined.len == pair.first.len + separator.len + pair.second.len);

        const alone = harness.outcome_of(pair.second);
        const repeated = harness.outcome_of(pair.second);

        assert(same(.{ .left = &alone, .right = &repeated }, 0));

        if (alone == .exhausted) return;
        if (!harness.accepts(pair.first)) return;

        const lines = std.mem.count(u8, pair.first, "\n") + std.mem.count(u8, separator, "\n");
        const joined = harness.outcome_of(pair.joined);

        if (same(.{ .left = &alone, .right = &joined }, @intCast(lines))) return;

        std.debug.panic("moved fault: {f}\nalone {any}\njoined {any}\n", .{
            std.zig.fmtString(pair.joined),
            alone,
            joined,
        });
    }

    fn outcome_of(harness: *Harness, source: []const u8) Outcome {
        const outcome = harness.checker.check(&.{
            .has_encoding = false,
            .line = 1,
            .source = source,
            .start = 0,
            .version = .py38,
        });

        switch (outcome) {
            .accepted, .exhausted => {},
            .fault => |fault| assert(fault.offset_in(source) <= source.len),
        }

        return outcome;
    }
};

const Pair = struct {
    first: []const u8,
    joined: []const u8,
    second: []const u8,
};

const Plan = struct {
    damage_max: u32,
    start: u32,
};

const atoms = [_][]const u8{
    "(",   "[",    "{",  ")",    "]",      "}",        ",",     ":",    "=",    ":=",
    "*",   "**",   ".",  "+=",   "->",     "<>",       "!=",    "...",  "~",    "@",
    " a ", "b",    "1",  "0x",   "1_",     "None",     "True",  "'s'",  "b's'", "'\\N{x}'",
    "f'{", "}'",   "f'", "!r}",  "f'{a}'", "f'{*a}'",  " for ", " in ", " if ", " else ",
    "\\",  "\n",   "\t", "    ", "#c",     "\xc3\xa9", "$",     "?",    " as ", " lambda ",
    ";",   "\r\n",
};

const statements = [_][]const u8{
    "a = b, *c",
    "a, (b, c.d) = [e, f[1:2, ...]]",
    "(yield)",
    "x: int = 1",
    "del a, (b, c.d)",
    "f(*a, b, **c, d=1)",
    "f'{a!r:>{b}} {(yield)}' 's'",
    "print(a for a in b if c)",
    "x = {**a, 'b': 1}, {*a, b}",
    "x = [(y := 1), *z]",
    "x = lambda a, b=1, /, *c, d, **e: 0",
    "if a: pass\nelif b: pass\nelse: pass",
    "for a, *b in c:\n    pass\nelse:\n\tpass",
    "while a:\n    if b:\n        break\n    continue",
    "try:\n    raise a from b\nexcept (c, d) as e:\n    pass\nfinally:\n    pass",
    "with a as (b, c), d as e.f:\n    pass",
    "@a.b(c)\nclass D(e, f=g):\n    '''h'''\n    i = 1",
    "async def f(a: b, /, *, c: d = 1) -> e:\n    async for x in y: await z",
    "from . import (a, b as c,)",
    "import a.b as c; global d",
    "x = a if b else c or not d < e <= f is not g",
    "x = 0xf_f + 1.5e3j ** -2 @ a // b",
    "assert a, b\n# c\n\nnonlocal_ = '''\n'''",
};

const event_count_default = 4_096;
const separator = "\npass\n";
const separator_bytes: u32 = separator.len;
const source_bytes_max = 1 << 12;
const statement_count_max = 6;

comptime {
    const joined_max = 2 * statement_count_max * 128 + separator.len;

    assert(joined_max <= source_bytes_max);
    for (statements) |statement| assert(statement.len < 128);
}

pub fn main(gpa: std.mem.Allocator, arguments: fuzz.Arguments) !void {
    assert((arguments.events_max orelse 1) > 0);

    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    const harness = try gpa.create(Harness);
    defer gpa.destroy(harness);

    var prng: PRNG = .init(arguments.seed);

    for (0..arguments.events_max orelse event_count_default) |_| {
        const end_first = program_write(&prng, buffer, .{ .damage_max = 0, .start = 0 });

        @memcpy(buffer[end_first..][0..separator.len], separator);

        const second_start: u32 = end_first + separator_bytes;
        const second_end = program_write(&prng, buffer, .{
            .damage_max = 3,
            .start = second_start,
        });

        harness.check(&.{
            .first = buffer[0..end_first],
            .joined = buffer[0..second_end],
            .second = buffer[second_start..second_end],
        });
    }
}

fn program_write(prng: *PRNG, buffer: []u8, plan: Plan) u32 {
    assert(plan.start < buffer.len);
    assert(plan.damage_max <= 3);

    const count = prng.int_inclusive(u32, statement_count_max - 1) + 1;
    var damage = prng.int_inclusive(u32, plan.damage_max);
    var end = plan.start;

    for (0..count) |_| {
        const statement = statements[prng.index(statements.len)];
        const cut = prng.index(@intCast(statement.len));
        const is_damaged = damage > 0;
        const atom = if (is_damaged) atoms[prng.index(atoms.len)] else "";
        const is_dropped = is_damaged and prng.int_inclusive(u32, 1) == 0;
        const resumed = cut + @as(u32, @intFromBool(is_dropped));

        for ([_][]const u8{ statement[0..cut], atom, statement[resumed..], "\n" }) |piece| {
            @memcpy(buffer[end..][0..piece.len], piece);
            end += @intCast(piece.len);
        }

        damage -|= 1;
    }

    assert(end > plan.start);

    return end;
}

fn same(pair: struct { left: *const Outcome, right: *const Outcome }, lines: u32) bool {
    assert(lines <= source_bytes_max);

    if (@as(std.meta.Tag(Outcome), pair.left.*) != pair.right.*) return false;

    const fault_left: *const Fault = switch (pair.left.*) {
        .accepted, .exhausted => return true,
        .fault => |*fault| fault,
    };
    const fault_right = &pair.right.fault;
    const is_field = fault_left.line == 1 and fault_right.line == 1;
    const is_moved = fault_left.line + lines == fault_right.line;

    return (is_field or is_moved) and
        fault_left.column == fault_right.column and
        std.mem.eql(u8, fault_left.format, fault_right.format);
}

test "an accepted program before another moves its fault by whole lines" {
    try main(std.testing.allocator, .{ .seed = 38, .events_max = 512 });
}

const std = @import("std");
const assert = std.debug.assert;
const Front = @import("front.zig").Front;
const Language = @import("language.zig").Language;

const Fixture = struct {
    directory: []const u8,
    extension: []const u8,
    language: Language,
};

const Machine = struct {
    front: Front,
    prng: std.Random.DefaultPrng,
    scratch: Front.Scratch,

    fn init(machine: *Machine, gpa: std.mem.Allocator, language: Language) !void {
        assert(language != .markup);
        assert(capacity_test.semantic == null);

        try machine.scratch.init(gpa, &capacity_test, .initOne(language));
        errdefer machine.scratch.deinit(gpa);

        try machine.front.init(gpa, &capacity_test, language);
        machine.prng = .init(std.testing.random_seed);
    }

    fn deinit(machine: *Machine, gpa: std.mem.Allocator) void {
        machine.front.deinit(gpa);
        machine.scratch.deinit(gpa);
        machine.* = undefined;
    }

    fn event_count_min(
        machine: *Machine,
        comptime language: Language,
        source: []const u8,
    ) !u32 {
        assert(source.len <= source_bytes_max);

        var complete = capacity_test.event_count_max;
        var exhausted: u32 = 0;

        for (0..@bitSizeOf(u32)) |_| {
            if (complete - exhausted == 1) break;

            const middle = exhausted + @divFloor(complete - exhausted, 2);

            if (machine.node_count(language, source, middle)) |_| {
                complete = middle;
            } else |failure| {
                switch (failure) {
                    error.EventsExhausted => exhausted = middle,
                    else => return failure,
                }
            }
        }

        assert(complete - exhausted == 1);

        return complete;
    }

    fn node_count(
        machine: *Machine,
        comptime language: Language,
        source: []const u8,
        capacity: u32,
    ) !u32 {
        assert(capacity > 0);
        assert(source.len <= source_bytes_max);

        const items = &held_of(&machine.scratch, language).events.items;
        const whole = items.buffer;
        defer items.buffer = whole;

        items.clear();
        items.buffer = whole[0..capacity];
        machine.front.clear();

        try machine.front.parse(&machine.scratch, .of(language), source, &.{});

        const count = machine.front.node_count();

        assert(count <= capacity_test.node_count_max);

        return count;
    }
};

const Sample = struct {
    language: Language,
    source: []const u8,
};

const capacity_count: u32 = 16;
const complete_count: u32 = 16;
const directory_entries_max: u32 = 1 << 12;
const source_bytes_max: u32 = 1 << 14;

const capacity_test: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 16,
    .node_count_max = 1 << 14,
    .semantic = null,
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 14,
};

const fixtures = [_]Fixture{
    .{ .directory = "tests/fixtures/css", .extension = ".css", .language = .css },
    .{ .directory = "tests/fixtures/go", .extension = ".go", .language = .go },
    .{ .directory = "tests/fixtures/javascript", .extension = ".js", .language = .javascript },
    .{ .directory = "tests/fixtures/odin", .extension = ".odin", .language = .odin },
    .{ .directory = "tests/fixtures/python", .extension = ".py", .language = .python },
    .{ .directory = "tests/fixtures/rust", .extension = ".rs", .language = .rust },
    .{ .directory = "tests/fixtures/typescript", .extension = ".ts", .language = .typescript },
    .{ .directory = "tests/fixtures/zig", .extension = ".zig", .language = .zig },
};

const samples = [_]Sample{
    .{ .language = .css, .source = "@media (a: 1px) { a:b, .c > d { e: f(1, 2); } }\n" },
    .{ .language = .go, .source = "package a\nfunc b(c []int) { for d := range c { e(c[d]) } }\n" },
    .{ .language = .javascript, .source = "const a = (b, { c }) => (b ? c[0] : [c, ...b]);\n" },
    .{ .language = .odin, .source = "package a\nb :: proc(c: []int) { for d in c { e(c[d]) } }\n" },
    .{ .language = .python, .source = "def a(b, *c):\n    return [d(e) for d, e in b if e]\n" },
    .{ .language = .python, .source = "a = [b, c d, e for f in g]\nh(i=1 j=2)\n" },
    .{ .language = .rust, .source = "fn a() { match b { c => &d.e(), f => g::<h>(i)?[0], } }\n" },
    .{ .language = .rust, .source = "fn a(b: &C + D) -> E<F + G> { if h { i } else { j } }\n" },
    .{ .language = .typescript, .source = "type A<B> = B extends (infer C)[] ? { d: C } : B[];\n" },
    .{ .language = .zig, .source = "fn a(b: []u8) !c { for (b) |*d| d.* = e(b[0]) orelse 1; }\n" },
};

fn expect_capacities(
    machine: *Machine,
    comptime language: Language,
    source: []const u8,
    count: ?u32,
) !void {
    assert(source.len <= source_bytes_max);
    if (count) |held| assert(held > 0);

    const least = try machine.event_count_min(language, source);
    const wanted = try machine.node_count(language, source, least);
    const limit = least + complete_count;
    const random = machine.prng.random();

    for (1..if (count) |held| held + 1 else limit) |step| {
        const capacity: u32 = if (count) |_|
            random.intRangeLessThan(u32, 1, limit)
        else
            @intCast(step);

        const found = machine.node_count(language, source, capacity);

        if (capacity < least) {
            try std.testing.expectError(error.EventsExhausted, found);
        } else {
            try std.testing.expectEqual(wanted, try found);
        }
    }
}

fn expect_fixtures(comptime fixture: Fixture) !u32 {
    comptime assert(fixture.extension.len > 1);

    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const machine = try gpa.create(Machine);
    defer gpa.destroy(machine);

    try machine.init(gpa, fixture.language);
    defer machine.deinit(gpa);

    var directory = try std.Io.Dir.cwd().openDir(io, fixture.directory, .{ .iterate = true });
    defer directory.close(io);

    var walker = try directory.walk(gpa);
    defer walker.deinit();

    var found: u32 = 0;

    for (0..directory_entries_max) |_| {
        const entry = try walker.next(io) orelse break;
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.basename, fixture.extension)) continue;

        const source = try directory.readFileAlloc(io, entry.path, gpa, .limited(source_bytes_max));
        defer gpa.free(source);

        found += 1;

        try expect_capacities(machine, fixture.language, source, capacity_count);
    }

    assert(found < directory_entries_max);

    return found;
}

fn HeldType(comptime language: Language) type {
    const field = switch (language) {
        .javascript, .typescript => "javascript",
        else => @tagName(language),
    };

    comptime assert(@hasField(Front.Scratch, field));

    return @typeInfo(@FieldType(Front.Scratch, field)).optional.child;
}

fn held_of(scratch: *Front.Scratch, comptime language: Language) HeldType(language) {
    comptime assert(language != .markup);

    return switch (language) {
        .javascript, .typescript => scratch.javascript.?,
        else => @field(scratch, @tagName(language)).?,
    };
}

test "a fixture that runs out of events says so at random capacities" {
    inline for (fixtures) |fixture| {
        const found = try expect_fixtures(fixture);

        try std.testing.expect(found > 0);
    }
}

test "a small parse that runs out of events says so at every capacity" {
    const gpa = std.testing.allocator;
    const machine = try gpa.create(Machine);
    defer gpa.destroy(machine);

    inline for (samples) |sample| {
        try machine.init(gpa, sample.language);
        defer machine.deinit(gpa);

        try expect_capacities(machine, sample.language, sample.source, null);
    }
}

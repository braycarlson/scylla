const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;

const Class = struct {
    base: ?u32,
    lines_call: [names.len]u32,
    lines_method: [names.len]?u32,
};

const Lines = struct {
    count: u32 = 0,
    held: [lines_max][2]u32 = undefined,

    fn add(lines: *Lines, options: struct { call: u32, target: u32 }) void {
        assert(options.call > 0);
        assert(options.target > 0);

        lines.held[lines.count] = .{ options.call, options.target };
        lines.count += 1;
    }

    fn sorted(lines: *Lines) []const [2]u32 {
        assert(lines.count <= lines_max);

        std.sort.pdq([2]u32, lines.held[0..lines.count], {}, line_before);

        return lines.held[0..lines.count];
    }
};

const Program = struct {
    classes: [class_count_max]Class = undefined,
    count: u32,

    fn is_below(program: *const Program, options: struct { ancestor: u32, class: u32 }) bool {
        assert(options.class < program.count);
        assert(options.ancestor < program.count);

        if (options.class == options.ancestor) return false;

        var current = options.class;

        for (0..program.count) |_| {
            current = program.classes[current].base orelse return false;

            if (current == options.ancestor) return true;
        }

        return false;
    }

    fn inherited(program: *const Program, class: u32, name: usize) ?u32 {
        assert(class < program.count);
        assert(name < names.len);

        var current = class;

        for (0..program.count) |_| {
            const held = &program.classes[current];
            if (held.lines_method[name]) |line| return line;

            current = held.base orelse return null;
        }

        return null;
    }

    fn write(program: *Program, writer: *std.Io.Writer, random: std.Random) !void {
        assert(program.count > 0);
        assert(program.count <= class_count_max);

        const density = random.intRangeAtMost(u8, 1, 9);
        var line: u32 = 1;

        for (program.classes[0..program.count], 0..) |*class, index| {
            class.base = if (random.uintLessThan(u8, 4) == 0)
                null
            else
                random.uintLessThan(u32, program.count);

            try writer.print("class C{d}", .{index});
            if (class.base) |base| try writer.print(" extends C{d}", .{base});
            try writer.writeAll(" {\n");

            line += 1;

            for (names, &class.lines_method) |name, *held| {
                held.* = null;

                if (random.uintLessThan(u8, 10) >= density) continue;

                try writer.print("    {s}() {{ return 1; }}\n", .{name});

                held.* = line;
                line += 1;
            }

            try writer.print("    go{d}() {{\n", .{index});

            line += 1;

            for (names, &class.lines_call) |name, *held| {
                try writer.print("        this.{s}();\n", .{name});

                held.* = line;
                line += 1;
            }

            try writer.writeAll("    }\n}\n");

            line += 2;
        }
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 14,
    .node_count_max = 1 << 12,
    .semantic = .{
        .binding_count_max = 1 << 10,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 10,
        .scope_count_max = 1 << 10,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 12,
};

const class_count_max: u32 = 24;
const lines_max: u32 = class_count_max * class_count_max * names.len;
const names = [_][]const u8{ "alpha", "beta" };
const program_count: u32 = 128;

const returns: Calls.Returns = .{
    .nothing_words = &.{"void"},
    .optional_markers = &.{},
    .spelled = false,
};

const source_bytes_max: u32 = 1 << 13;

fn line_before(_: void, left: [2]u32, right: [2]u32) bool {
    if (left[0] != right[0]) return left[0] < right[0];
    return left[1] < right[1];
}

fn line_of(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);

    return @intCast(1 + std.mem.countScalar(u8, source[0..offset], '\n'));
}

fn lines_expected(program: *const Program, lines: *Lines) void {
    assert(program.count > 0);
    assert(lines.count == 0);

    for (0..program.count) |index| {
        const class: u32 = @intCast(index);
        const held = &program.classes[class];

        for (held.lines_call, 0..) |call, name| {
            if (program.inherited(class, name)) |target| {
                lines.add(.{ .call = call, .target = target });
            }

            for (0..program.count) |other| {
                if (!program.is_below(.{ .ancestor = class, .class = @intCast(other) })) continue;

                const target = program.classes[other].lines_method[name] orelse continue;
                if (target == program.inherited(class, name)) continue;

                lines.add(.{ .call = call, .target = target });
            }
        }
    }
}

test "a call on this reaches the inherited method and every override below the class" {
    const gpa = std.testing.allocator;
    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var override_count: u32 = 0;

    for ([_]Language{ .javascript, .typescript }) |language| {
        var calls: Calls = undefined;
        var front: Front = undefined;
        var scratch: Front.Scratch = undefined;

        try scratch.init(gpa, &capacity, .initOne(language));
        defer scratch.deinit(gpa);

        try front.init(gpa, &capacity, language);
        defer front.deinit(gpa);

        try calls.init(gpa, .{
            .edge_count_max = 1 << 12,
            .function_count_max = 1 << 10,
            .node_count_max = capacity.node_count_max,
        });

        defer calls.deinit(gpa);

        for (0..program_count) |_| {
            var bytes: [source_bytes_max]u8 = undefined;
            var writer: std.Io.Writer = .fixed(&bytes);

            var program: Program = .{
                .count = random.random().intRangeAtMost(u32, 1, class_count_max),
            };

            try program.write(&writer, random.random());

            const source = writer.buffered();

            errdefer std.debug.print("{s}\n", .{source});

            try front.parse(&scratch, .of(language), source, &.{});

            calls.build(&front, &returns);

            var expected: Lines = .{};
            var found: Lines = .{};

            lines_expected(&program, &expected);

            for (calls.edges.const_slice()) |edge| {
                const target = calls.functions()[edge.target].name.offset;

                found.add(.{
                    .call = line_of(source, edge.call.offset),
                    .target = line_of(source, target),
                });
            }

            try std.testing.expectEqualSlices([2]u32, expected.sorted(), found.sorted());

            override_count += expected.count;
        }
    }

    try std.testing.expect(override_count > program_count);
}

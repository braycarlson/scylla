const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const View = @import("../view.zig").View;

const Program = struct {
    calls: Calls,
    front: Front,
    scratch: Front.Scratch,

    fn init(program: *Program, language: Language) !void {
        const gpa = std.testing.allocator;

        assert(language != .css);
        assert(language != .markup);

        try program.scratch.init(gpa, &capacity, .initOne(language));
        errdefer program.scratch.deinit(gpa);

        try program.front.init(gpa, &capacity, language);
        errdefer program.front.deinit(gpa);

        try program.calls.init(gpa, .{
            .edge_count_max = 1 << 8,
            .function_count_max = 1 << 8,
            .node_count_max = capacity.node_count_max,
        });
    }

    fn deinit(program: *Program) void {
        const gpa = std.testing.allocator;

        program.calls.deinit(gpa);
        program.front.deinit(gpa);
        program.scratch.deinit(gpa);
        program.* = undefined;
    }

    fn build(program: *Program, source: []const u8) Front.CapacityError!void {
        const front = &program.front;

        assert(source.len > 0);

        const parsed = front.parse(&program.scratch, .of(front.language), source, &.{});

        program.calls.build(front, &.{
            .nothing_words = &.{},
            .optional_markers = &.{},
            .spelled = false,
        });

        return parsed;
    }
};

const Sample = struct {
    language: Language,
    source: []const u8,
};

const Surroundings = struct {
    call: ?u32 = null,
    owner: ?u32 = null,
    row: ?u32 = null,

    fn of(calls: *const Calls, node: View) Surroundings {
        assert(node.index() < node.node_count());

        var around: Surroundings = .{};
        var current: ?View = node;

        for (0..node.node_count()) |_| {
            const held = current orelse break;

            switch (held.category()) {
                .call => around.call = around.call orelse held.index(),
                .function, .lambda => around.owner = around.owner orelse held.index(),
                else => {},
            }

            around.row = around.row orelse calls.row_of_node(held.index());
            current = held.parent();
        }

        return around;
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 17,
    .node_count_max = 1 << 15,
    .semantic = .{
        .binding_count_max = 1 << 12,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 13,
        .scope_count_max = 1 << 12,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 15,
};

const samples = [_]Sample{
    .{ .language = .javascript, .source =
    \\const held = (x) => x + inner(x);
    \\function outer(x, y = held(x)) {
    \\    const inner = function named(z) { return held(z)(() => outer(z)); };
    \\    return class { run() { return inner(x) + this.run(y).map((each) => held(each)); } };
    \\}
    \\outer(held(1));
    \\
    },
    .{ .language = .rust, .source =
    \\fn held(x: u32) -> u32 { x + inner(x) }
    \\fn outer(x: u32) -> u32 {
    \\    fn inner(z: u32) -> u32 { held(z) + { held(held(z)) } }
    \\    [1].iter().map(|each| held(*each + inner(x))).sum::<u32>() + vec![held(x)][0]
    \\}
    \\struct P;
    \\impl P { fn run(&self) -> P { println!("{}", held(1)); self.run().run() } }
    \\
    },
    .{ .language = .typescript, .source =
    \\namespace N { export function held(x: number): number { return x + N.held(x); } }
    \\class P<T extends { f(): void }> {
    \\    field = (x: number) => N.held(x);
    \\    @N.held(1) run(x: number = N.held(2)): P<T> { return this.run(this.field(x)); }
    \\}
    \\
    },
    .{ .language = .zig, .source =
    \\fn held(x: u32) u32 {
    \\    return if (x > 0) held(x - 1) else inner(held(x));
    \\}
    \\const P = struct {
    \\    fn run(p: P, x: [held(3)]u8) P {
    \\        const Inner = struct { fn go() u32 { return held(x[0]); } };
    \\        return p.run(held(Inner.go()));
    \\    }
    \\};
    \\
    },
};

test "the call, the function and the row around a node are those that a climb finds" {
    for (samples) |sample| {
        var program: Program = undefined;

        try program.init(sample.language);
        defer program.deinit();

        try program.build(sample.source);

        const calls = &program.calls;
        const front = &program.front;

        try std.testing.expect(calls.functions().len > 1);

        for (0..front.node_count()) |index| {
            const node: u32 = @intCast(index);
            const climbed: Surroundings = .of(calls, front.view(node).?);

            const looked: Surroundings = .{
                .call = calls.enclosures.call_at(node),
                .owner = calls.enclosures.owner_at(node),
                .row = calls.enclosures.row_at(node),
            };

            try std.testing.expectEqual(climbed, looked);
        }
    }
}

test "a rust file that nests too deep gets an empty call table" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "fn f(x: u32) -> u32 { if x == 0 { f(x) }");

    for (0..1 << 10) |_| try source.appendSlice(gpa, " else if x == 1 { f(x) }");

    try source.appendSlice(gpa, " else { 0 } }\n");

    var program: Program = undefined;

    try program.init(.rust);
    defer program.deinit();

    try std.testing.expectError(error.DepthExceeded, program.build(source.items));
    try std.testing.expectEqual(0, program.calls.functions().len);
    try std.testing.expectEqual(0, program.calls.edges.count());
}

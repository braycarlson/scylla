const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;
const SourceType = @import("../language.zig").SourceType;

const Program = struct {
    bytes: [program_bytes_max]u8 = undefined,
    count: u32 = 0,
    random: std.Random,

    fn chain(program: *Program) void {
        assert(program.count < program_bytes_max);

        program.write(bases[program.random.uintLessThan(u32, bases.len)]);

        for (0..program.random.uintLessThan(u32, 4)) |_| {
            program.write(".");
            program.write(names[program.random.uintLessThan(u32, names.len)]);
        }
    }

    fn statement(program: *Program) void {
        assert(program.count < program_bytes_max);

        const form = statements[program.random.uintLessThan(u32, statements.len)];
        var pieces = std.mem.splitScalar(u8, form, '#');

        program.write(pieces.first());

        for (0..form.len) |_| {
            const piece = pieces.next() orelse break;

            program.chain();
            program.write(piece);
        }

        program.write("\n");
    }

    fn text(program: *const Program) []const u8 {
        assert(program.count > 0);

        return program.bytes[0..program.count];
    }

    fn write(program: *Program, piece: []const u8) void {
        assert(piece.len <= program_bytes_max);

        const end: u32 = program.count + @as(u32, @intCast(piece.len));

        assert(end <= program_bytes_max);

        @memcpy(program.bytes[program.count..end], piece);

        program.count = end;
    }
};

const bases = [_][]const u8{
    "Ant",
    "Bee",
    "exports",
    "held",
    "module.exports",
    "this",
};

const names = [_][]const u8{ "alpha", "beta", "prototype" };

const statements = [_][]const u8{
    "# = # = { alpha() {}, beta: class { alpha() {} } };",
    "# = (function () { return this.alpha(); });",
    "# = class { alpha() { return this.beta(); } beta() {} };",
    "# = function () { return #(); };",
    "# = { alpha: { beta() {} }, beta: function () { return this.alpha; } };",
    "(#) = { alpha: function () {} };",
    "(#).alpha = function () { return #(); };",
    "(function () { this.alpha = function () {}; }).call(#);",
    "Ant.prototype = { alpha() { return #(); } };",
    "const kept = #;",
    "function run() { return #(); }",
    "new #().alpha();",
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 16,
    .node_count_max = 1 << 14,
    .semantic = .{
        .binding_count_max = 1 << 10,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 12,
        .scope_count_max = 1 << 10,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 14,
};

const program_bytes_max: u32 = 1 << 14;
const program_count: u32 = 64;
const statement_count_max: u32 = 24;

const start =
    \\function Ant() {}
    \\class Bee { alpha() {} }
    \\const held = { beta: { alpha() {} } };
    \\
;

const returns: Calls.Returns = .{
    .nothing_words = &.{"void"},
    .optional_markers = &.{},
    .spelled = false,
};

fn expect_same(gpa: std.mem.Allocator, source: []const u8) !u32 {
    assert(source.len > 0);

    var scratch: Front.Scratch = undefined;
    var front: Front = undefined;

    try scratch.init(gpa, &capacity, .initOne(.javascript));
    defer scratch.deinit(gpa);

    try front.init(gpa, &capacity, .javascript);
    defer front.deinit(gpa);

    var indexed: Calls = undefined;
    var scanned: Calls = undefined;

    for ([_]*Calls{ &indexed, &scanned }) |calls| {
        try calls.init(gpa, .{
            .edge_count_max = 1 << 12,
            .function_count_max = 1 << 10,
            .node_count_max = capacity.node_count_max,
        });
    }

    defer for ([_]*Calls{ &indexed, &scanned }) |calls| calls.deinit(gpa);

    try front.parse(&scratch, .of(.javascript), source, &.{});
    try std.testing.expectEqual(.complete, front.member_chains.?.state);

    indexed.build(&front, &returns);

    front.member_chains.?.clear();

    scanned.build(&front, &returns);

    try std.testing.expectEqualDeep(scanned.functions(), indexed.functions());
    try std.testing.expectEqualDeep(scanned.edges.const_slice(), indexed.edges.const_slice());
    try std.testing.expectEqualDeep(scanned.fields.const_slice(), indexed.fields.const_slice());

    var contained: u32 = 0;

    for (indexed.functions()) |*function| contained += @intFromBool(function.container != null);

    assert(contained <= indexed.functions().len);

    return contained;
}

test "the member chain index gives the answers of a scan over the tree" {
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var contained: u32 = 0;

    for (0..program_count) |_| {
        var program: Program = .{ .random = prng.random() };

        program.write(start);

        for (0..statement_count_max) |_| program.statement();

        errdefer std.debug.print("{s}\n", .{program.text()});

        contained += try expect_same(std.testing.allocator, program.text());
    }

    try std.testing.expect(contained > program_count);
}

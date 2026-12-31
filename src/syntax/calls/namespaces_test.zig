const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;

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

const returns: Calls.Returns = .{
    .nothing_words = &.{"void"},
    .optional_markers = &.{},
    .spelled = false,
};

fn call_before(_: void, left: Calls.Edge, right: Calls.Edge) bool {
    if (left.call.offset != right.call.offset) return left.call.offset < right.call.offset;
    return left.target < right.target;
}

fn line_of(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);

    return @intCast(1 + std.mem.countScalar(u8, source[0..offset], '\n'));
}

fn targets_expect(source: []const u8, expected: []const [2]u32) !void {
    assert(source.len > 0);
    assert(expected.len > 0);

    const gpa = std.testing.allocator;
    var calls: Calls = undefined;
    var front: Front = undefined;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.typescript));
    defer scratch.deinit(gpa);

    try front.init(gpa, &capacity, .typescript);
    defer front.deinit(gpa);

    try calls.init(gpa, .{
        .edge_count_max = 1 << 10,
        .function_count_max = 1 << 10,
        .node_count_max = capacity.node_count_max,
    });

    defer calls.deinit(gpa);

    try front.parse(&scratch, .of(.typescript), source, &.{});
    try std.testing.expectEqual(0, front.diagnostics().len);

    calls.build(&front, &returns);

    const edges = calls.edges.const_slice();
    const sorted = try gpa.dupe(Calls.Edge, edges);
    defer gpa.free(sorted);

    std.sort.pdq(Calls.Edge, sorted, {}, call_before);

    const found = try gpa.alloc([2]u32, sorted.len);
    defer gpa.free(found);

    for (sorted, found) |edge, *lines| {
        lines.* = .{
            line_of(source, edge.call.offset),
            line_of(source, calls.functions()[edge.target].name.offset),
        };
    }

    try std.testing.expectEqualSlices([2]u32, expected, found);
}

test "a typescript type name is looked up through the namespaces around it" {
    const source =
        \\class P { run(): number { return 1; } }
        \\interface Q { run(): number; }
        \\namespace A {
        \\    class P { run(): number { return 1; } }
        \\    export function f1(held: P): number { return held.run(); }
        \\    export namespace B.C {
        \\        export function f2(held: P): number { return held.run(); }
        \\    }
        \\    export namespace D {
        \\        export function f3(held: P): number { return held.run(); }
        \\    }
        \\}
        \\namespace A {
        \\    export function f4(held: P): number { return held.run(); }
        \\    export class S { run(): number { return 1; } }
        \\}
        \\namespace A {
        \\    export function f5(held: S): number { return held.run(); }
        \\    export namespace B {
        \\        class S { run(): number { return 1; } }
        \\        export function f6(held: S): number { return held.run(); }
        \\    }
        \\}
        \\namespace A.B {
        \\    export function f7(held: S): number { return held.run(); }
        \\    export class T { run(): number { return 1; } }
        \\}
        \\namespace E {
        \\    export function f8(held: Q): number { return held.run(); }
        \\    class Q { run(): number { return 1; } }
        \\    export function f9(held: A.B.T): number { return held.run(); }
        \\}
        \\function f10(): void {
        \\    class Q { run(): number { return 1; } }
        \\    function f11(held: Q): number { return held.run(); }
        \\}
        \\
    ;

    try targets_expect(source, &.{
        .{ 5, 4 },
        .{ 7, 4 },
        .{ 10, 4 },
        .{ 14, 1 },
        .{ 18, 15 },
        .{ 21, 20 },
        .{ 25, 15 },
        .{ 29, 30 },
        .{ 31, 26 },
        .{ 35, 34 },
    });
}

test "a typescript value name is looked up through the namespaces around it" {
    const source =
        \\function f(): number { return 1; }
        \\namespace A {
        \\    function f(): number { return 2; }
        \\    export function u1(): number { return f(); }
        \\    export namespace B { export function g(): number { return 3; } }
        \\}
        \\namespace A {
        \\    export function u2(): number { return f(); }
        \\    export namespace B { export function u3(): number { return g(); } }
        \\    export function u4(): number { return B.g(); }
        \\}
        \\namespace A.B {
        \\    export function u5(): number { return g(); }
        \\    export namespace C {
        \\        export function u6(): number { return B.g(); }
        \\        export function u7(): number { return A.B.g(); }
        \\    }
        \\}
        \\namespace D {
        \\    namespace B { export function g(): number { return 4; } }
        \\    export function u8(): number { return B.g(); }
        \\    export function u9(): number { return A.B.g(); }
        \\}
        \\namespace D {
        \\    export function v1(): number { return A.u1(); }
        \\    export function v2(): number { return u8(); }
        \\    export function v3(): number { return D.v1(); }
        \\}
        \\namespace F {}
        \\namespace F.G {
        \\    export function v4(n: number): number { return F.G.v4(n - 1); }
        \\}
        \\namespace F.G.H {
        \\    export function v5(n: number): number { return G.H.v5(n - 1); }
        \\    export function v6(n: number): number { return H.v6(n - 1); }
        \\    export class K { static make(n: number): number { return F.G.H.K.make(n - 1); } }
        \\    export class L { run(n: number): number { return new G.H.L().run(n - 1); } }
        \\}
        \\declare namespace M {
        \\    function one(): number;
        \\    namespace N { function two(): number; }
        \\}
        \\namespace M.N {
        \\    export function v7(): number { return one(); }
        \\    export function v8(): number { return two(); }
        \\}
        \\
    ;

    try targets_expect(source, &.{
        .{ 4, 3 },
        .{ 8, 1 },
        .{ 9, 5 },
        .{ 10, 5 },
        .{ 13, 5 },
        .{ 15, 5 },
        .{ 16, 5 },
        .{ 21, 20 },
        .{ 22, 5 },
        .{ 25, 4 },
        .{ 26, 21 },
        .{ 27, 25 },
        .{ 31, 31 },
        .{ 34, 34 },
        .{ 35, 35 },
        .{ 36, 36 },
        .{ 37, 37 },
        .{ 44, 40 },
        .{ 45, 41 },
    });
}

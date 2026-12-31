const std = @import("std");
const assert = std.debug.assert;
const Clock = @import("../../stdx.zig").timing.Clock;
const Front = @import("../front.zig").Front;
const SourceType = @import("../language.zig").SourceType;

const Shape = struct {
    copies: []const u32 = &.{ 400, 600, 5000 },
    copies_timed: u32 = copies_large,
    divisor: u32 = 1,
    diagnostics_each: u32 = 0,
    flavor: SourceType.Flavor = .plain,
    foot: []const u8,
    head: []const u8,
    middle: []const u8 = "",
    name: []const u8,
    row: []const u8,
    row_closing: []const u8 = "",
};

const Source = struct {
    copies: u32,
    marked: ?u32,
    text: []const u8,
};

const SourceWriter = struct {
    bytes: std.ArrayList(u8) = .empty,
    gpa: std.mem.Allocator,
    marked: ?u32 = null,

    fn append(writer: *SourceWriter, copy: u32, text: []const u8) !void {
        assert(copy <= copies_max);
        assert(text.len <= std.math.maxInt(u32));

        for (text) |byte| {
            switch (byte) {
                '#' => try writer.bytes.print(writer.gpa, "{d}", .{copy}),
                '%' => try writer.bytes.print(writer.gpa, "{d}", .{copy + 1}),
                '$' => try writer.bytes.append(writer.gpa, '#'),
                '^' => writer.marked = @intCast(writer.bytes.items.len),
                else => try writer.bytes.append(writer.gpa, byte),
            }
        }
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 15,
    .event_count_max = 1 << 20,
    .node_count_max = 1 << 18,
    .semantic = .{
        .binding_count_max = 1 << 14,
        .fact_count_max = 1 << 14,
        .reference_count_max = 1 << 16,
        .scope_count_max = 1 << 14,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 18,
};

const attempt_count_max: u32 = 64;
const copies_large: u32 = 1600;
const copies_max: u32 = 32_000;
const copies_ratio: u32 = 8;
const copies_scarce: u32 = 40;
const ratio_max: u32 = 14;
const run_count: u32 = 8;
const scarce_events_min: u32 = 1 << 6;
const scarce_events_step: u32 = 1 << 6;
const scarce_step_count: u32 = 48;

const shapes = [_]Shape{
    .{
        .diagnostics_each = 1,
        .foot = "",
        .head = "declare let a: any;\n",
        .name = "assignments to optional chains",
        .row = "a?.b# = 1;\n",
    },
    .{
        .diagnostics_each = 2,
        .foot = "",
        .head = "",
        .name = "elements without a comma",
        .row = "[1 2];\n",
    },
    .{
        .diagnostics_each = 1,
        .foot = "",
        .head = "",
        .name = "members of one interface declared twice",
        .row = "interface I# { a: 1; a: 2 }\n",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "",
        .name = "names in nested blocks",
        .row = "{ let a#: any, b#: any, c#: any, d#: any; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "",
        .name = "reads of block variables in nested blocks",
        .row = "{ let a#: any; a#; a#; a#; a#; a#; a#; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "",
        .name = "reads of a class in nested blocks",
        .row = "{ class A# {} A#; A#; A#; A#; A#; A#; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .diagnostics_each = 1,
        .foot = "\n",
        .head = "",
        .name = "reads in nested blocks before the declaration",
        .row = "{ a#; let a#: any; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 16, 24, 1920 },
        .copies_timed = 1920,
        .diagnostics_each = 2,
        .foot = "}\n",
        .head = "declare namespace C {\n",
        .name = "export specifiers of an interface with many declarations",
        .row = "interface D {} interface D {} interface D {} interface D {} " ++
            "export interface A# {} export interface B# {} " ++
            "export { D as A#, D as B# };\n",
    },
    .{
        .copies = &.{ 400, 600, 32_000 },
        .copies_timed = 32_000,
        .diagnostics_each = 1,
        .foot = "",
        .head = "",
        .name = "return statements outside a function",
        .row = "return;\n",
    },
    .{
        .diagnostics_each = 1,
        .foot = "",
        .head = "",
        .name = "names that two declarations share",
        .row = "let a#: any; let a#: any;\n",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "D;\n",
        .head = "type A<T> = ",
        .name = "conditional types in the false branch",
        .row = "T extends B# ? C# : ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "D;\n",
        .head = "type A<T> = ",
        .name = "conditional types that infer a name",
        .row = "T extends (infer U)[] ? U : ",
    },
    .{
        .foot = "];\n",
        .head = "type A = [",
        .name = "names in one tuple type",
        .row = "B#, ",
    },
    .{
        .foot = "] ? 1 : 2;\n",
        .head = "type A = [",
        .middle = "] extends [",
        .name = "names in two compared tuple types",
        .row = "B#, ",
        .row_closing = "C#, ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = ";\n",
        .head = "type A = ",
        .middle = "E",
        .name = "object types in object types",
        .row = "{ a: ",
        .row_closing = " }",
    },
    .{
        .foot = "^p } = this; } }",
        .head = "abstract class A { abstract p: any; ",
        .middle = "constructor() { const { ",
        .name = "abstract properties in a pattern",
        .row = "b#: any; ",
        .row_closing = "b#, ",
    },
    .{
        .foot = "this.^p; } }",
        .head = "abstract class A { abstract p: number; constructor() { ",
        .name = "abstract properties in statements",
        .row = "1; ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = ") {}",
        .head = "try {} catch (e: ^",
        .middle = "string",
        .name = "catch types in nested unions",
        .row = "string | (",
        .row_closing = ")",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = ") {}",
        .head = "try {} catch (e: ",
        .middle = "any",
        .name = "catch types in nested unions with any",
        .row = "string | (",
        .row_closing = ")",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "string) {}",
        .head = "try {} catch (e: ^",
        .name = "catch types in one union",
        .row = "string | ",
    },
    .{
        .foot = "x: any) {} }",
        .head = "declare const d: any;\nclass A { m(",
        .name = "decorators of one parameter",
        .row = "@d ",
    },
    .{
        .foot = "this.^b]; b = 1; }",
        .head = "class A { a = [",
        .name = "elements before a field that is read early",
        .row = "1, ",
    },
    .{
        .foot = "m() { this.^$a = 2; } }",
        .head = "class A { get $a() { return 1; } ",
        .name = "getters and the fields around them",
        .row = "f# = 1; ",
    },
    .{
        .copies = &.{ 100, 400, 600 },
        .foot = "import ^string = a#;\n",
        .head = "class N {} namespace N { export const x = 1; }\nimport a0 = N;\n",
        .name = "import aliases of a class",
        .row = "import a% = a#;\n",
    },
    .{
        .copies = &.{ 40, 300 },
        .foot = "import ^string = a#.I;\n",
        .head = "namespace M { export import q = M; export class I {} }\nimport a0 = M;\n",
        .name = "import aliases through a namespace",
        .row = "import a% = a#.q;\n",
    },
    .{
        .flavor = .tsx,
        .foot = "^b />;\n",
        .head = "declare const D: any;\nconst x = <D b ",
        .name = "jsx attributes",
        .row = "a# ",
    },
    .{
        .copies = &.{ 65, 200 },
        .foot = "]: any }",
        .head = "interface I { [^x: ",
        .middle = "\"a\"",
        .name = "keys in nested unions",
        .row = "\"a\" | (",
        .row_closing = ")",
    },
    .{
        .foot = "^globalThis }: any = 1;\n",
        .head = "var { ",
        .name = "names in a pattern of a script",
        .row = "x#, ",
    },
    .{
        .foot = "^a }: any) => void;\n",
        .head = "type F = (a: any, { ",
        .name = "names in a pattern of a signature",
        .row = "x#, ",
    },
    .{
        .foot = "y: any, ^y: any) => void;\n",
        .head = "type F = (",
        .name = "names in a signature",
        .row = "x#: any, ",
    },
    .{
        .copies = &.{ 400, 600, 1000 },
        .foot = ", c);\n",
        .head = "declare const c: any;\nconst x = (^",
        .middle = "1",
        .name = "operands in nested sums",
        .row = "1 + (",
        .row_closing = ")",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "1, c);\n",
        .head = "declare const c: any;\nconst x = (^",
        .name = "operands in one conditional",
        .row = "c ? 1 : ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "[]) ?? 1;\n",
        .head = "declare const c: any;\nconst x = (^",
        .name = "operands that are never nullish",
        .row = "c ? [] : ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "[]) {}\n",
        .head = "declare const c: any;\nif (^",
        .name = "operands that are truthy",
        .row = "c ? [] : ",
    },
    .{
        .foot = "var ^globalThis: any; }\n",
        .head = "{ ",
        .name = "statements before a hoisted name",
        .row = "1; ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "{ x; } }\n",
        .head = "function f(x: any): ^number { ",
        .name = "statements in one chain of conditions",
        .row = "if (x) { x; } else ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = " { }\n",
        .head = "function f(): ",
        .middle = "void",
        .name = "unions that allow no value",
        .row = "string | (",
        .row_closing = ")",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "type A# = string;\n",
        .head = "type A<^in T> = A0;\n",
        .name = "aliases of a type parameter",
        .row = "type A# = A%;\n",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "interface I { [^x: A#]: any }\n",
        .head = "type A0 = \"a\";\n",
        .name = "aliases of an index key",
        .row = "type A% = A#;\n",
    },
    .{
        .copies = &.{ 400, 600, 1000 },
        .foot = "\n",
        .head = "",
        .middle = "var a = 1; ",
        .name = "blocks around a variable",
        .row = "{ let a# = 1; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "const o = { a: 1, ^[c#]: 2 };\n",
        .head = "const c0 = \"a\";\n",
        .name = "constants of a computed key",
        .row = "const c% = c#;\n",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "const enum E { a = ^c# }\n",
        .head = "const c0 = 1 / 0;\n",
        .name = "constants of an enum member",
        .row = "const c% = c#;\n",
    },
    .{
        .copies = &.{ 400, 600, 5000 },
        .foot = "a);\n",
        .head = "declare let a: any;\n// @ts-ignore\na = (",
        .name = "diagnostics on one silenced line",
        .row = "1, ",
    },
    .{
        .copies = &.{ 400, 600, 1000 },
        .foot = "\n",
        .head = "type T = 1;\n",
        .middle = "1; ",
        .name = "functions around the uses of a type",
        .row = "function f#(a#: T) { ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "import ^string = a#.I;\n",
        .head = "namespace M { export import q = M; export class I {} }\nimport a0 = M;\n",
        .name = "import aliases of a namespace that holds itself",
        .row = "import a% = a#.q;\n",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "import ^string = a#;\n",
        .head = "class N {} namespace N { export const x = 1; }\nimport a0 = N;\n",
        .name = "import aliases of import aliases",
        .row = "import a% = a#;\n",
    },
    .{
        .copies = &.{ 400, 600, 1000 },
        .foot = "\n",
        .head = "",
        .middle = "for (;;) { continue a0; }",
        .name = "labels of one statement",
        .row = "a#: ",
    },
    .{
        .foot = "\"b\";\ninterface I { [^x: A]: any }\n",
        .head = "type A = ",
        .name = "literals of an index key",
        .row = "\"a#\" | ",
    },
    .{
        .copies = &.{ 400, 600, 1000 },
        .foot = ";\n",
        .head = "type T = \"a\";\ntype A = ",
        .middle = "T",
        .name = "mapped types in mapped types",
        .row = "{ [K# in T]: ",
        .row_closing = "}",
    },
    .{
        .copies = &.{ 400, 600, 800 },
        .divisor = 2,
        .foot = "\n",
        .head = "",
        .name = "classes in static blocks",
        .row = "class C# { static { ",
        .row_closing = "} } ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "",
        .middle = "export let x = 1; ",
        .name = "namespaces in one another around a value",
        .row = "namespace N# { ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "",
        .name = "namespaces in one another that hold constant enums",
        .row = "namespace N# { export const enum E { a } ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "",
        .name = "namespaces in one another that hold types",
        .row = "namespace N# { export type T = 1; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\nnamespace N0 { export type S = 1; }\n",
        .head = "",
        .name = "namespaces in one another with several bodies",
        .row = "namespace N# { export type T = 1; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 800 },
        .divisor = 2,
        .foot = "} }\n",
        .head = "class A { $a; m() { ",
        .name = "private names of an outer class",
        .row = "class C# { $b#; m() { this.$a; this.$a; this.$a; this.$a; this.$a; this.$a; ",
        .row_closing = "} } ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "\n",
        .head = "declare ",
        .name = "variables in ambient namespaces in one another",
        .row = "namespace N# { let x: any; ",
        .row_closing = "} ",
    },
    .{
        .copies = &.{ 400, 600, 1000 },
        .foot = "1) ? 1 : 2;\n",
        .head = "type A<T> = T extends (",
        .name = "names inferred in a chain of conditions",
        .row = "T extends # ? infer U# : ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "n { export const x = 1; }\n",
        .head = "namespace ",
        .name = "parts of a namespace name",
        .row = "n#.",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = "n { export const y = 1; }\n",
        .head = "namespace ",
        .middle = "n { export const x = 1; }\nnamespace ",
        .name = "parts of a namespace name with two bodies",
        .row = "n#.",
        .row_closing = "n#.",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = " = a);\n",
        .head = "declare let a: any;\n(",
        .middle = "a",
        .name = "patterns in patterns",
        .row = "[",
        .row_closing = "]",
    },
    .{
        .foot = "\n",
        .head = "",
        .name = "bodies of one namespace",
        .row = "namespace C { export let a#: any; export interface I { b#: 1; } }\n",
    },
    .{
        .foot = "a: \"a\" }\ninterface I { [^x: S[\"a\"]]: any }\n",
        .head = "interface S { ",
        .name = "properties beside an index key",
        .row = "p#: 1; ",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = ";\n",
        .head = "type A = ",
        .middle = "1",
        .name = "tuple types in tuple types",
        .row = "[1, ",
        .row_closing = "]",
    },
    .{
        .copies = &.{ 400, 600, 2000 },
        .foot = ";\n",
        .head = "type A = ",
        .middle = "1",
        .name = "type arguments in type arguments",
        .row = "Array<",
        .row_closing = ">",
    },
};

fn source_of(gpa: std.mem.Allocator, shape: *const Shape, copies: u32) !Source {
    assert(copies > 0);
    assert(shape.row.len > 0);

    var writer: SourceWriter = .{ .gpa = gpa };
    errdefer writer.bytes.deinit(gpa);

    try writer.append(0, shape.head);

    for (0..copies) |copy| {
        try writer.append(@intCast(copy), shape.row);
    }

    try writer.append(0, shape.middle);

    for (0..copies) |copy| {
        try writer.append(@intCast(copy), shape.row_closing);
    }

    try writer.append(copies, shape.foot);

    return .{
        .copies = copies,
        .marked = writer.marked,
        .text = try writer.bytes.toOwnedSlice(gpa),
    };
}

fn front_parse(
    front: *Front,
    scratch: *Front.Scratch,
    shape: *const Shape,
    source: *const Source,
) !void {
    assert(source.text.len > 0);
    assert(source.text.len <= std.math.maxInt(u32));

    const kind: SourceType = .{ .flavor = shape.flavor, .language = .typescript };

    try front.parse(scratch, kind, source.text, &.{});
    try std.testing.expectEqual(.complete, front.outcome.?);

    const diagnostics = front.diagnostics();

    if (source.marked) |offset| {
        try std.testing.expectEqual(1, diagnostics.len);
        try std.testing.expectEqual(offset, diagnostics[0].span.offset);
    } else if (shape.diagnostics_each > 0) {
        try std.testing.expectEqual(source.copies * shape.diagnostics_each, diagnostics.len);
    } else {
        try std.testing.expectEqual(0, diagnostics.len);
    }
}

fn elapsed_of(
    front: *Front,
    scratch: *Front.Scratch,
    shape: *const Shape,
    source: *const Source,
) !u64 {
    assert(source.text.len > 0);
    assert(source.text.len <= std.math.maxInt(u32));

    const clock: Clock = .fine(std.testing.io);

    try front_parse(front, scratch, shape, source);

    return clock.nanoseconds();
}

fn copies_last(shape: *const Shape) u32 {
    assert(shape.copies.len > 0);
    assert(shape.copies[0] > 0);

    return shape.copies[shape.copies.len - 1];
}

test "the typescript checks report the same whatever the number of parts" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.typescript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .typescript);
    defer front.deinit(gpa);

    for (&shapes) |*shape| {
        for (shape.copies) |copies| {
            errdefer std.debug.print("{s}, {d} copies\n", .{ shape.name, copies });

            const source = try source_of(gpa, shape, copies);
            defer gpa.free(source.text);

            try front_parse(&front, &scratch, shape, &source);
        }
    }
}

test "the typescript checks run in time that grows with the file" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.typescript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .typescript);
    defer front.deinit(gpa);

    for (&shapes) |*shape| {
        const copies = @divExact(shape.copies_timed, shape.divisor);
        if (copies_last(shape) < copies) continue;

        errdefer std.debug.print("{s}\n", .{shape.name});

        const large = try source_of(gpa, shape, copies);
        defer gpa.free(large.text);

        const small = try source_of(gpa, shape, @divExact(copies, copies_ratio));
        defer gpa.free(small.text);

        var least: u64 = std.math.maxInt(u64);

        for (0..run_count) |_| {
            least = @min(least, try elapsed_of(&front, &scratch, shape, &small));
        }

        for (0..attempt_count_max) |_| {
            const elapsed = try elapsed_of(&front, &scratch, shape, &large);
            if (elapsed <= least * ratio_max) break;
        } else {
            return error.TestUnexpectedGrowth;
        }
    }
}

test "a check that runs out of memory is truncated and never silent" {
    const gpa = std.testing.allocator;
    var limits: Front.Capacity = .{
        .diagnostic_count_max = 1 << 4,
        .event_count_max = scarce_events_min,
        .node_count_max = 1 << 12,
        .semantic = .{
            .binding_count_max = 1 << 10,
            .fact_count_max = 1 << 10,
            .reference_count_max = 1 << 10,
            .scope_count_max = 1 << 10,
        },
        .tag_count_max = 1 << 4,
        .token_count_max = 1 << 12,
    };

    var complete: u32 = 0;
    var truncated: u32 = 0;

    for (&shapes) |*shape| {
        const source = try source_of(gpa, shape, copies_scarce);
        defer gpa.free(source.text);

        const offset = source.marked orelse continue;

        errdefer std.debug.print("{s}\n", .{shape.name});

        for (0..scarce_step_count) |step| {
            const added = @as(u32, @intCast(step)) * scarce_events_step;

            limits.event_count_max = scarce_events_min + added;

            errdefer std.debug.print("{d} events\n", .{limits.event_count_max});

            var scratch: Front.Scratch = undefined;

            try scratch.init(gpa, &limits, .initOne(.typescript));
            defer scratch.deinit(gpa);

            var front: Front = undefined;

            try front.init(gpa, &limits, .typescript);
            defer front.deinit(gpa);

            const kind: SourceType = .{ .flavor = shape.flavor, .language = .typescript };

            front.parse(&scratch, kind, source.text, &.{}) catch |failure| {
                try std.testing.expectEqual(error.EventsExhausted, failure);

                truncated += 1;

                continue;
            };

            try std.testing.expectEqual(.complete, front.outcome.?);
            try std.testing.expectEqual(1, front.diagnostics().len);
            try std.testing.expectEqual(offset, front.diagnostics()[0].span.offset);

            complete += 1;
        }
    }

    try std.testing.expect(complete > shapes.len);
    try std.testing.expect(truncated > shapes.len);
}

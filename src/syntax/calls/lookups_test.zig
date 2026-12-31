const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const names_equal = @import("../front.zig").names_equal;

const Aliased = struct {
    absent: []const u8,
    language: Language,
    source: []const u8,
    targets: []const [2][]const u8,
};

const Program = struct {
    language: Language,
    names: []const []const u8,
    source: []const u8,
};

const Scan = struct {
    calls: *const Calls,
    language: Language,

    fn bindings_agree(scan: *const Scan, binding_count: u32) !u32 {
        assert(binding_count > 0);

        var found: u32 = 0;

        for (0..binding_count) |index| {
            const binding: u32 = @intCast(index);
            const bound = scan.calls.rows_bound(binding);

            for (scan.calls.functions(), 0..) |*function, row| {
                const inside = row >= bound.first and row < bound.end;

                try std.testing.expectEqual(function.binding == binding, inside);
            }

            found += bound.end - bound.first;
        }

        assert(found <= scan.calls.functions().len);

        return found;
    }

    fn methods_agree(scan: *const Scan, owner: Calls.Methods.Owner, name: []const u8) !u32 {
        assert(name.len > 0);

        var found: u32 = 0;
        var methods = scan.calls.methods_in(&owner, name);

        for (scan.calls.functions(), 0..) |*function, index| {
            const row: u32 = @intCast(index);
            if (function.overload) continue;
            if (!scan.is_named(function, name)) continue;
            if (!scan.is_owned(function, owner)) continue;

            const listed = methods.next();

            try std.testing.expectEqual(row, listed);

            found += 1;
        }

        const rest = methods.next();

        try std.testing.expectEqual(null, rest);

        assert(found <= scan.calls.functions().len);

        return found;
    }

    fn rows_agree(scan: *const Scan, name: []const u8) !u32 {
        assert(name.len > 0);

        const rows = scan.calls.rows_named(name);
        var found: u32 = 0;

        for (scan.calls.functions(), 0..) |*function, index| {
            const row: u32 = @intCast(index);
            const listed = std.mem.findScalar(u32, rows, row) != null;

            try std.testing.expectEqual(scan.is_named(function, name), listed);

            found += @intFromBool(listed);
        }

        try std.testing.expectEqual(found, rows.len);

        return found;
    }

    fn is_named(scan: *const Scan, function: *const Calls.Function, name: []const u8) bool {
        assert(name.len > 0);
        assert(function.name.end() <= scan.calls.source.len);

        const own = function.name.text(scan.calls.source);

        return names_equal(scan.language, &.{ .first = own, .second = name });
    }

    fn is_owned(
        scan: *const Scan,
        function: *const Calls.Function,
        owner: Calls.Methods.Owner,
    ) bool {
        switch (owner) {
            .container => |node| return function.container_node == node,
            .name => |name| {
                const container = function.container orelse return false;

                return std.mem.eql(u8, container.text(scan.calls.source), name);
            },
        }
    }
};

const aliased = [_]Aliased{
    .{
        .absent = "count",
        .language = .javascript,
        .source =
        \\var count = 1;
        \\var held = os.first;
        \\var held = os.second;
        \\var h\u0065lp = os.third;
        \\
        ,
        .targets = &.{
            .{ "h\\u0065ld", "os.first" },
            .{ "held", "os.first" },
            .{ "help", "os.third" },
        },
    },
    .{
        .absent = "held.first",
        .language = .odin,
        .source =
        \\package held
        \\
        \\first :: other.one
        \\second :: other.two
        \\
        ,
        .targets = &.{ .{ "first", "other.one" }, .{ "second", "other.two" } },
    },
    .{
        .absent = "third",
        .language = .python,
        .source =
        \\first = os.one
        \\second = first
        \\first = os.two
        \\third = os.three()
        \\
        ,
        .targets = &.{ .{ "first", "os.one" }, .{ "second", "first" } },
    },
    .{
        .absent = "",
        .language = .zig,
        .source =
        \\const held = std.first;
        \\const @"other" = std.second;
        \\
        ,
        .targets = &.{
            .{ "@\"held\"", "std.first" },
            .{ "held", "std.first" },
            .{ "other", "std.second" },
        },
    },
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

const programs = [_]Program{
    .{
        .language = .go,
        .names = &.{ "less", "run", "size" },
        .source =
        \\package held
        \\
        \\type Ant struct{}
        \\type Bee struct{}
        \\
        \\func (a *Ant) size() int { return 1 }
        \\func (b Bee) size() int { return 2 }
        \\func (b *Bee) run() int { return b.size() }
        \\func size() int { return 3 }
        \\func run() int { size := func() int { return 4 }; return size() }
        \\
        ,
    },
    .{
        .language = .javascript,
        .names = &.{ "'size'", "less", "run", "s\\u0069ze", "size" },
        .source =
        \\class Ant { size() { return 1; } "run"() { return 2; } }
        \\class Bee { size() { return 3; } static size() { return 4; } }
        \\const held = { "size"() { return 5; }, run: function () { return 6; } };
        \\function size() { return 7; }
        \\function run() { function size() { return 8; } return size(); }
        \\var again = function () { return 9; };
        \\function again() { return 10; }
        \\
        ,
    },
    .{
        .language = .odin,
        .names = &.{ "less", "run", "size" },
        .source =
        \\package held
        \\
        \\size :: proc() -> int { return 1 }
        \\run :: proc() -> int { size :: proc() -> int { return 2 }; return size() }
        \\
        ,
    },
    .{
        .language = .python,
        .names = &.{ "less", "run", "size" },
        .source =
        \\class Ant:
        \\    def size(self): return 1
        \\    def size(self): return 2
        \\class Bee:
        \\    class Ant:
        \\        def size(self): return 3
        \\    def run(self): return 4
        \\def size(): return 5
        \\def run():
        \\    def size(): return 6
        \\    return size()
        \\
        ,
    },
    .{
        .language = .rust,
        .names = &.{ "less", "r#size", "run", "size" },
        .source =
        \\struct Ant;
        \\struct Bee;
        \\impl Ant { fn size(&self) -> u32 { 1 } fn r#run(&self) -> u32 { 2 } }
        \\impl Bee { fn r#size(&self) -> u32 { 3 } }
        \\impl Bee { fn run(&self) -> u32 { 4 } }
        \\fn size() -> u32 { 5 }
        \\mod held { fn size() -> u32 { 6 } }
        \\
        ,
    },
    .{
        .language = .typescript,
        .names = &.{ "\"size\"", "less", "run", "size" },
        .source =
        \\class Ant { size(): number; size(at?: number): number { return 1; } }
        \\interface Bee { size(): number; run(): number; }
        \\namespace held { export class Ant { size(): number { return 2; } } }
        \\function run(): number;
        \\function run(at?: number): number { return 3; }
        \\const size = () => run();
        \\
        ,
    },
    .{
        .language = .zig,
        .names = &.{ "@\"size\"", "less", "run", "size" },
        .source =
        \\const Ant = struct {
        \\    const Bee = struct {
        \\        fn size() u32 { return 1; }
        \\    };
        \\    fn size() u32 { return Bee.size(); }
        \\    fn @"run"() u32 { return 2; }
        \\};
        \\fn size() u32 { return 3; }
        \\fn run() u32 { return Ant.@"size"(); }
        \\
        ,
    },
};

const returns: Calls.Returns = .{
    .nothing_words = &.{"void"},
    .optional_markers = &.{},
    .spelled = false,
};

test "the rows of a name, a binding, and a container are those of a scan over every function" {
    const gpa = std.testing.allocator;

    for (&programs) |*program| {
        errdefer std.debug.print("{t}\n", .{program.language});

        var calls: Calls = undefined;
        var front: Front = undefined;
        var scratch: Front.Scratch = undefined;

        try scratch.init(gpa, &capacity, .initOne(program.language));
        defer scratch.deinit(gpa);

        try front.init(gpa, &capacity, program.language);
        defer front.deinit(gpa);

        try calls.init(gpa, .{
            .edge_count_max = 1 << 10,
            .function_count_max = 1 << 10,
            .node_count_max = capacity.node_count_max,
        });

        defer calls.deinit(gpa);

        try front.parse(&scratch, .of(program.language), program.source, &.{});
        try std.testing.expectEqual(0, front.diagnostics().len);

        calls.build(&front, &returns);

        const scan: Scan = .{ .calls = &calls, .language = program.language };
        var method_count: u32 = 0;
        var named_count: u32 = 0;

        for (program.names) |name| {
            named_count += try scan.rows_agree(name);

            for (calls.functions()) |*function| {
                const container = function.container orelse continue;
                const held = container.text(program.source);

                method_count += try scan.methods_agree(.{ .name = held }, name);

                const node = function.container_node orelse continue;

                method_count += try scan.methods_agree(.{ .container = node }, name);
            }
        }

        try std.testing.expect(try scan.bindings_agree(front.bindings().count()) > 1);
        try std.testing.expect(named_count > 2);
        try std.testing.expect(method_count > 2 or program.language == .odin);
    }
}

test "an alias lookup gives the target of the first alias with the name" {
    const gpa = std.testing.allocator;

    for (&aliased) |*program| {
        errdefer std.debug.print("{t}\n", .{program.language});

        var calls: Calls = undefined;
        var front: Front = undefined;
        var scratch: Front.Scratch = undefined;

        try scratch.init(gpa, &capacity, .initOne(program.language));
        defer scratch.deinit(gpa);

        try front.init(gpa, &capacity, program.language);
        defer front.deinit(gpa);

        try calls.init(gpa, .{
            .edge_count_max = 1 << 10,
            .function_count_max = 1 << 10,
            .node_count_max = capacity.node_count_max,
        });

        defer calls.deinit(gpa);

        for (0..2) |_| {
            try front.parse(&scratch, .of(program.language), program.source, &.{});
            try std.testing.expectEqual(0, front.diagnostics().len);

            calls.build(&front, &returns);

            for (program.targets) |pair| {
                const name, const expected = pair;
                const target = calls.alias_of(name) orelse return error.TestExpectedAlias;

                try std.testing.expectEqualStrings(expected, target.text(program.source));
            }

            try std.testing.expectEqual(null, calls.alias_of(program.absent));
        }
    }
}

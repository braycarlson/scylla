const std = @import("std");
const assert = std.debug.assert;
const Built = @import("identifier_test.zig").Built;
const Semantic = @import("semantic.zig").Semantic;

const Sample = struct {
    rows: []const u8,
    source: []const u8,
};

const rows_bytes_max: u32 = 1 << 12;

const nonlocal_samples = [_]Sample{
    .{
        .rows =
        \\assignment 2 in 1
        \\nonlocal 5 in 2
        \\store 6 in 2 to 2
        \\load 6 in 2 to 2
        \\load 8 in 2 to 2
        \\load 12 in 1 to 2
        \\
        ,
        .source =
        \\def outer():
        \\    held = 1
        \\
        \\    def inner():
        \\        nonlocal held
        \\        held += 1
        \\
        \\        return held
        \\
        \\    inner()
        \\
        \\    return held
        \\
        ,
    },
    .{
        .rows =
        \\nonlocal 3 in 2
        \\assignment 6 in 1
        \\store 4 in 2 to 6
        \\load 9 in 1 to 6
        \\
        ,
        .source =
        \\def outer():
        \\    def inner():
        \\        nonlocal held
        \\        held = 2
        \\
        \\    held = 1
        \\    inner()
        \\
        \\    return held
        \\
        ,
    },
    .{
        .rows =
        \\assignment 2 in 1
        \\nonlocal 6 in 3
        \\assignment 9 in 2
        \\store 7 in 3 to 9
        \\load 12 in 2 to 9
        \\load 16 in 1 to 2
        \\
        ,
        .source =
        \\def first():
        \\    held = 1
        \\
        \\    def second():
        \\        def third():
        \\            nonlocal held
        \\            held = 3
        \\
        \\        held = 2
        \\        third()
        \\
        \\        return held
        \\
        \\    second()
        \\
        \\    return held
        \\
        ,
    },
    .{
        .rows =
        \\assignment 2 in 1
        \\nonlocal 5 in 2
        \\nonlocal 8 in 3
        \\store 9 in 3 to 2
        \\store 11 in 2 to 2
        \\load 16 in 1 to 2
        \\
        ,
        .source =
        \\def first():
        \\    held = 1
        \\
        \\    def second():
        \\        nonlocal held
        \\
        \\        def third():
        \\            nonlocal held
        \\            held = 3
        \\
        \\        held = 2
        \\        third()
        \\
        \\    second()
        \\
        \\    return held
        \\
        ,
    },
    .{
        .rows =
        \\nonlocal 3 in 2
        \\assignment 4 in 1
        \\deletion 7 in 1
        \\delete 7 in 1 to 4
        \\
        ,
        .source =
        \\def outer():
        \\    def inner():
        \\        nonlocal held
        \\        held = 1
        \\
        \\    inner()
        \\    del held
        \\
        ,
    },
    .{
        .rows =
        \\parameter 1 in 1
        \\nonlocal 3 in 2
        \\store 4 in 2 to 1
        \\load 4 in 2 to 1
        \\load 6 in 3 to 1
        \\
        ,
        .source =
        \\def outer(held):
        \\    class Inner:
        \\        nonlocal held
        \\        held = held + 1
        \\
        \\    return lambda: held
        \\
        ,
    },
};

const global_samples = [_]Sample{
    .{
        .rows =
        \\assignment 1 in 0
        \\global 5 in 1
        \\global 10 in 2
        \\store 6 in 1 to 1
        \\store 11 in 2 to 1
        \\load 11 in 2 to 1
        \\
        ,
        .source =
        \\held = 1
        \\
        \\
        \\def first():
        \\    global held
        \\    held = 2
        \\
        \\
        \\def second():
        \\    global held
        \\    held += 1
        \\
        ,
    },
    .{
        .rows =
        \\global 2 in 1
        \\assignment 8 in 0
        \\store 3 in 1 to 8
        \\load 7 in 0 to 8
        \\
        ,
        .source =
        \\def first():
        \\    global held
        \\    held = 2
        \\
        \\
        \\first()
        \\print(held)
        \\held = 1
        \\
        ,
    },
    .{
        .rows =
        \\global 2 in 1
        \\assignment 3 in 0
        \\global 7 in 2
        \\store 8 in 2 to 3
        \\load 12 in 3 to 3
        \\
        ,
        .source =
        \\def first():
        \\    global held
        \\    held = 2
        \\
        \\
        \\class Second:
        \\    global held
        \\    held = 3
        \\
        \\
        \\def third():
        \\    return held
        \\
        ,
    },
    .{
        .rows =
        \\assignment 2 in 1
        \\global 5 in 2
        \\assignment 6 in 0
        \\load 9 in 3 to 6
        \\load 11 in 1 to 2
        \\
        ,
        .source =
        \\def outer():
        \\    held = 1
        \\
        \\    def inner():
        \\        global held
        \\        held = 2
        \\
        \\        def last():
        \\            return held
        \\
        \\    return held
        \\
        ,
    },
};

const statement_samples = [_]Sample{
    .{
        .rows =
        \\assignment 1 in 0
        \\global 5 in 1
        \\function_definition 7 in 0
        \\global 12 in 3
        \\class_definition 14 in 0
        \\global 19 in 5
        \\import 20 in 0
        \\global 24 in 6
        \\type_alias 25 in 0
        \\
        ,
        .source =
        \\held = 1
        \\
        \\
        \\def first():
        \\    global held
        \\
        \\    def held():
        \\        pass
        \\
        \\
        \\def second():
        \\    global held
        \\
        \\    class held:
        \\        pass
        \\
        \\
        \\def third():
        \\    global held
        \\    import held
        \\
        \\
        \\def fourth():
        \\    global held
        \\    type held = int
        \\
        ,
    },
    .{
        .rows =
        \\global 2 in 1
        \\global 7 in 2
        \\import 8 in 0
        \\store 3 in 1 to 8
        \\
        ,
        .source =
        \\def first():
        \\    global held
        \\    held = None
        \\
        \\
        \\def second():
        \\    global held
        \\    import held
        \\
        ,
    },
};

const form_samples = [_]Sample{
    .{
        .rows =
        \\assignment 1 in 0
        \\global 5 in 1
        \\store 6 in 1 to 1
        \\store 7 in 1 to 1
        \\store 8 in 1 to 1
        \\store 9 in 1 to 1
        \\load 9 in 1 to 1
        \\store 10 in 1 to 1
        \\store 12 in 1 to 1
        \\store 16 in 1 to 1
        \\store 18 in 1 to 1
        \\store 19 in 1 to 1
        \\store 21 in 1 to 1
        \\store 23 in 1 to 1
        \\store 25 in 1 to 1
        \\store 27 in 1 to 1
        \\
        ,
        .source =
        \\held = None
        \\
        \\
        \\def outer(item):
        \\    global held
        \\    held = 1
        \\    held, other = 1, 2
        \\    [*held, other] = item
        \\    held += 1
        \\    for held in item:
        \\        pass
        \\    with item as held:
        \\        pass
        \\    try:
        \\        pass
        \\    except OSError as held:
        \\        pass
        \\    print(held := 1)
        \\    print([held := one for one in item])
        \\    match item:
        \\        case [1, *held]:
        \\            pass
        \\        case {"key": 1, **held}:
        \\            pass
        \\        case int() as held:
        \\            pass
        \\        case held:
        \\            pass
        \\
        ,
    },
};

const unbound_samples = [_]Sample{
    .{
        .rows =
        \\assignment 2 in 1
        \\nonlocal 5 in 2
        \\delete 6 in 2 to 2
        \\load 7 in 2 to 2
        \\store 8 in 2 to 2
        \\load 9 in 2 to 2
        \\
        ,
        .source =
        \\def outer():
        \\    held = 1
        \\
        \\    def inner():
        \\        nonlocal held
        \\        del held
        \\        print(held)
        \\        held = 2
        \\        print(held)
        \\
        \\    return inner
        \\
        ,
    },
};

const missing_samples = [_]Sample{
    .{
        .rows =
        \\nonlocal 3 in 2
        \\assignment 4 in 2
        \\load 6 in 2 to 4
        \\
        ,
        .source =
        \\def outer():
        \\    def inner():
        \\        nonlocal held
        \\        held = 1
        \\
        \\        return held
        \\
        \\    return inner
        \\
        ,
    },
};

const exports_source =
    \\def first():
    \\    global held
    \\    held = 2
    \\
    \\
    \\held = 1
    \\last = 3
    \\__all__ = ["last"]
    \\
;

fn line_of(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);
    assert(source.len > 0);

    return @intCast(std.mem.countScalar(u8, source[0..offset], '\n') + 1);
}

fn rows_of(semantic: *const Semantic, source: []const u8, buffer: []u8) ![]const u8 {
    assert(buffer.len > 0);
    assert(source.len > 0);

    var writer: std.Io.Writer = .fixed(buffer);

    for (semantic.binding_slice()) |held| {
        if (!std.mem.eql(u8, held.name.text(source), "held")) continue;

        try writer.print("{s} {d} in {d}\n", .{
            @tagName(held.kind),
            line_of(source, held.name.offset),
            held.scope,
        });
    }

    for (semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, held.name.text(source), "held")) continue;

        try writer.print("{s} {d} in {d}", .{
            @tagName(held.context),
            line_of(source, held.name.offset),
            held.scope,
        });

        switch (held.resolution) {
            .bound => |index| try writer.print(" to {d}\n", .{
                line_of(source, semantic.at(index).name.offset),
            }),
            else => try writer.print(" {s}\n", .{@tagName(held.resolution)}),
        }
    }

    return writer.buffered();
}

fn samples_expect(samples: []const Sample) !void {
    assert(samples.len > 0);
    assert(samples.len <= std.math.maxInt(u32));

    var built: Built = undefined;
    var buffer: [rows_bytes_max]u8 = undefined;

    try built.init();
    defer built.deinit();

    for (samples) |sample| {
        const semantic = try built.build(sample.source, .py314);
        const rows = try rows_of(semantic, sample.source, &buffer);

        try std.testing.expectEqualStrings(sample.rows, rows);
    }
}

test "a definition under global stays a binding of the module" {
    try samples_expect(&statement_samples);
}

test "a nonlocal without an enclosing binding leaves the assignment a binding" {
    try samples_expect(&missing_samples);
}

test "a deletion under nonlocal keeps later reads bound to the enclosing variable" {
    try samples_expect(&unbound_samples);
}

test "an assignment under global stores to the binding of the module" {
    try samples_expect(&global_samples);
}

test "an assignment under nonlocal stores to the binding of the enclosing function" {
    try samples_expect(&nonlocal_samples);
}

test "an export keeps its binding when a store under global drops one before it" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const semantic = try built.build(exports_source, .py314);
    var exported_count: u32 = 0;

    for (built.front.facts()) |fact| {
        if (fact.kind != .export_named) continue;

        const binding = semantic.at(fact.binding.unwrap().?);

        try std.testing.expectEqualStrings("last", binding.name.text(exports_source));
        exported_count += 1;
    }

    try std.testing.expectEqual(1, exported_count);
}

test "every assignment form under global stores to the binding of the module" {
    try samples_expect(&form_samples);
}

test "an import before global binds the module variable and its fact" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const global_fn =
        \\def g():
        \\    import os as c
        \\    global c
        \\    return c
        \\
        \\
        \\g()
        \\print(c)
        \\
    ;

    const sem_fn = try built.build(global_fn, .py314);
    const facts_fn = built.front.facts();
    const bound_fn = facts_fn[0].binding.unwrap().?;

    try std.testing.expectEqual(1, facts_fn.len);
    try std.testing.expectEqual(0, sem_fn.at(bound_fn).scope);
    try std.testing.expectEqual(.import, sem_fn.at(bound_fn).kind);

    var fn_reads: u32 = 0;

    for (sem_fn.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(global_fn), "c")) continue;

        try std.testing.expectEqual(bound_fn, reference.resolution.bound);

        fn_reads += 1;
    }

    try std.testing.expectEqual(2, fn_reads);

    const global_class = "class B:\n    import os as c\n    global c\n\n\nprint(c)\n";
    const sem_cls = try built.build(global_class, .py314);
    const bound_cls = built.front.facts()[0].binding.unwrap().?;

    try std.testing.expectEqual(0, sem_cls.at(bound_cls).scope);
}

test "an import before nonlocal binds the enclosing function variable and its fact" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const nonlocal_fn =
        \\def f():
        \\    c = 1
        \\
        \\    def g():
        \\        import os as c
        \\        nonlocal c
        \\
        \\    g()
        \\    return c
        \\
    ;

    const sem_nl = try built.build(nonlocal_fn, .py314);
    const bound_nl = built.front.facts()[0].binding.unwrap().?;

    try std.testing.expectEqual(1, sem_nl.at(bound_nl).scope);
    try std.testing.expectEqual(.import, sem_nl.at(bound_nl).kind);

    var nl_reads: u32 = 0;

    for (sem_nl.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(nonlocal_fn), "c")) continue;

        try std.testing.expectEqual(bound_nl, reference.resolution.bound);

        nl_reads += 1;
    }

    try std.testing.expectEqual(1, nl_reads);
}

test "a deletion under global or nonlocal drops its local deletion binding" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const except_global =
        \\def run(limit):
        \\    global run
        \\    try:
        \\        pass
        \\    except ValueError as run:
        \\        pass
        \\    return run(limit - 1)
        \\
    ;

    const sem_global = try built.build(except_global, .py314);

    for (sem_global.binding_slice()) |held| {
        try std.testing.expect(held.kind != .deletion);
    }

    const global_last = sem_global.reference_at(sem_global.reference_count() - 2);

    try std.testing.expectEqual(0, sem_global.at(global_last.resolution.bound).scope);

    const nonlocal_del =
        \\def f():
        \\    x = 1
        \\
        \\    def g():
        \\        nonlocal x
        \\        del x
        \\        return lambda: x
        \\
    ;

    const sem_nonlocal = try built.build(nonlocal_del, .py314);

    for (sem_nonlocal.binding_slice()) |held| {
        try std.testing.expect(held.kind != .deletion);
    }

    const nonlocal_last = sem_nonlocal.reference_at(sem_nonlocal.reference_count() - 1);

    try std.testing.expectEqual(1, sem_nonlocal.at(nonlocal_last.resolution.bound).scope);

    const class_del =
        \\x = 1
        \\
        \\
        \\class C:
        \\    global x
        \\    del x
        \\    y = x
        \\
    ;

    const sem_class = try built.build(class_del, .py314);

    for (sem_class.binding_slice()) |held| {
        try std.testing.expect(held.kind != .deletion);
    }

    const class_last = sem_class.reference_at(sem_class.reference_count() - 1);

    try std.testing.expectEqual(0, sem_class.at(class_last.resolution.bound).scope);
}

test "a read sees the def and the global store another function makes" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const source =
        \\def f(n):
        \\    return g(n)
        \\
        \\
        \\def install():
        \\    global g
        \\    g = f
        \\
        \\
        \\def g(n):
        \\    return n
        \\
    ;

    const semantic = try built.build(source, .py314);
    const flow = &built.front.tables.python.flow.?;
    var buffer: [8]u32 = undefined;
    var found: ?u32 = null;

    for (semantic.reference_slice(), 0..) |reference, index| {
        if (reference.context != .load) continue;
        if (!std.mem.eql(u8, reference.name.text(source), "g")) continue;

        found = @intCast(index);

        break;
    }

    const sites = flow.sites_reaching(semantic, found.?, &buffer);
    var names: [2][]const u8 = undefined;

    try std.testing.expectEqual(2, sites.len);

    for (sites, &names) |site, *name| {
        const text = built.front.view(flow.sites.get(site).node).?.span().text(source);

        name.* = text[0 .. std.mem.findScalar(u8, text, '\n') orelse text.len];
    }

    std.mem.sortUnstable([]const u8, &names, {}, text_before);

    try std.testing.expectEqualStrings("def g(n):", names[0]);
    try std.testing.expectEqualStrings("g", names[1]);
}

test "a call between two definitions keeps the first one live when it can reach the reader" {
    const Case = struct { between: []const u8, count: u32 };

    for ([_]Case{
        .{ .between = "f(3)", .count = 2 },
        .{ .between = "h()", .count = 2 },
        .{ .between = "print(f(3))", .count = 2 },
        .{ .between = "list(map(f, [1]))", .count = 2 },
        .{ .between = "(lambda: f(3))()", .count = 2 },
        .{ .between = "run = f\nrun(3)", .count = 2 },
        .{ .between = "C(f)", .count = 2 },
        .{ .between = "c = C()\nc.start()", .count = 2 },
        .{ .between = "class D:\n    value = f(3)", .count = 2 },
        .{ .between = "@(lambda held: f(3) or held)\ndef e(): pass", .count = 2 },
        .{ .between = "@h\ndef e(): pass", .count = 2 },
        .{ .between = "@functools.cache\ndef e(): pass", .count = 1 },
        .{ .between = "print('loading')", .count = 1 },
        .{ .between = "log = logging.getLogger('x')\nlog.info('y')", .count = 1 },
        .{ .between = "rows = C.objects.all()\nrows = rows.filter(a=1)", .count = 1 },
        .{ .between = "limit = 3", .count = 1 },
    }) |case| {
        var built: Built = undefined;

        try built.init();
        defer built.deinit();

        var source_buffer: [512]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&source_buffer);

        try writer.print(
            "import functools, logging\nclass C: pass\ndef f(n): return g(n)\n" ++
                "def h(): return f(3)\ndef g(n): return f(n)\n{s}\ndef g(n): return n\n",
            .{case.between},
        );

        const source = writer.buffered();
        const semantic = try built.build(source, .py314);
        const flow = &built.front.tables.python.flow.?;
        const offset: u32 = @intCast(std.mem.find(u8, source, "g(n)").?);
        const reference = semantic.reference_bound_named(.{ .offset = offset, .length = 1 }).?;
        var buffer: [8]u32 = undefined;
        const sites = flow.sites_reaching(semantic, reference, &buffer);

        errdefer std.debug.print("between: {s}\n", .{case.between});

        try std.testing.expectEqual(case.count, sites.len);
    }
}

test "a read is deferred only inside a body that runs after its scope moved on" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const source =
        \\def main(y):
        \\    f = 1
        \\    f(0)
        \\    [f(1) for x in y]
        \\    g = lambda x=f(2): f(3)
        \\    def h(x=f(4)): return f(5)
        \\    f = 2
        \\    return g, h
        \\
    ;

    const semantic = try built.build(source, .py314);
    const flow = &built.front.tables.python.flow.?;

    for ("012345") |digit| {
        const call = [_]u8{ 'f', '(', digit, ')' };
        const offset: u32 = @intCast(std.mem.find(u8, source, &call).?);
        const reference = semantic.reference_bound_named(.{ .offset = offset, .length = 1 }).?;
        const is_later = digit == '3' or digit == '5';

        try std.testing.expectEqual(is_later, flow.is_deferred(semantic, reference));
    }
}

fn text_before(_: void, left: []const u8, right: []const u8) bool {
    assert(left.len > 0);
    assert(right.len > 0);

    return std.mem.lessThan(u8, left, right);
}

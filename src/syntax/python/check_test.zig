const std = @import("std");
const assert = std.debug.assert;
const AnnotationScratch = @import("semantic.zig").AnnotationScratch;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CheckError = @import("check.zig").CheckError;
const CheckInput = @import("check.zig").Input;
const CheckKind = @import("check.zig").CheckKind;
const CheckOutcome = @import("check.zig").CheckOutcome;
const CheckWarning = @import("check.zig").CheckWarning;
const Completion = @import("check.zig").Completion;
const EventsType = @import("../tree.zig").EventsType;
const Feature = @import("check.zig").Feature;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const ScopeUse = @import("check.zig").ScopeUse;
const Semantic = @import("semantic.zig").Semantic;
const SemanticInput = @import("semantic.zig").SemanticInput;
const Span = @import("../../stdx.zig").bounded.Span;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const WarningCategory = @import("check.zig").WarningCategory;
const WarningCompletion = @import("check.zig").WarningCompletion;
const WarningKind = @import("check.zig").WarningKind;
const check = @import("check.zig").check;
const check_order = @import("check_order.zig");
const check_warnings = @import("check.zig").check_warnings;
const check_with_warnings = @import("check.zig").check_with_warnings;
const error_count_max_default = @import("check.zig").error_count_max_default;
const identifier = @import("identifier.zig");
const lex = @import("lex.zig");
const lex_for = @import("lex.zig").lex_for;
const raw_of = @import("../raw.zig").raw_of;
const warning_count_max_default = @import("check.zig").warning_count_max_default;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

const Fixture = struct {
    errors: ArrayType(CheckError),
    events: Events,
    gpa: std.mem.Allocator,
    names: ArrayType(Span),
    parser: *Parser,
    raw: ArrayType(Kind),
    scratch: *AnnotationScratch,
    semantic: Semantic,
    source: []const u8,
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture, gpa: std.mem.Allocator, error_count_max: u32) !void {
        assert(error_count_max > 0);
        assert(error_count_max <= error_count_max_default);

        fixture.gpa = gpa;
        fixture.source = "";

        fixture.errors = try .init(gpa, error_count_max);
        errdefer fixture.errors.deinit(gpa);

        try fixture.events.init(gpa, fixture_event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.names = try .init(gpa, error_count_max_default);
        errdefer fixture.names.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, fixture_token_count_max);
        errdefer fixture.raw.deinit(gpa);

        fixture.scratch = try gpa.create(AnnotationScratch);
        errdefer gpa.destroy(fixture.scratch);

        try fixture.scratch.init(gpa, &.{
            .node_count_max = 1 << 8,
            .token_count_max = 1 << 8,
            .tree_node_count_max = fixture_token_count_max,
        });

        errdefer fixture.scratch.deinit(gpa);

        try fixture.semantic.init(gpa, &.{
            .binding_count_max = 1 << 10,
            .fact_count_max = 1 << 8,
            .reference_count_max = 1 << 12,
            .scope_count_max = 1 << 8,
        });

        errdefer fixture.semantic.deinit(gpa);

        fixture.tokens = try .init(gpa, fixture_token_count_max);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = fixture_tree_error_count_max,
            .node_count_max = fixture_token_count_max,
        });

        assert(fixture.errors.capacity() == error_count_max);
        assert(fixture.raw.capacity() == fixture_token_count_max);
        assert(fixture.tree.count() == 0);
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = fixture.gpa;

        assert(fixture.raw.capacity() == fixture_token_count_max);
        assert(fixture.errors.count() <= fixture.errors.capacity());

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.semantic.deinit(gpa);
        fixture.scratch.deinit(gpa);
        gpa.destroy(fixture.scratch);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.names.deinit(gpa);
        fixture.events.deinit(gpa);
        fixture.errors.deinit(gpa);
        fixture.* = undefined;
    }

    fn prepare(fixture: *Fixture, source: []const u8, version: PythonVersion) !void {
        assert(source.len > 0);
        assert(source.len < fixture_token_count_max);

        fixture.source = source;
        fixture.tokens.clear();

        try lex_for(source, &fixture.tokens, version);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const structure = fixture.parser.build_for(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
            version,
        );

        try std.testing.expectEqual(.complete, structure);

        const semantic_input: SemanticInput = .{
            .builtins = &.{},
            .raw = fixture.raw.const_slice(),
            .source = source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
            .version = version,
        };

        const model = fixture.semantic.build(&semantic_input, fixture.scratch);

        try std.testing.expectEqual(.complete, model);
        assert(fixture.tokens.slice().len == fixture.raw.count());
        assert(fixture.tree.count() > 0);
        assert(fixture.semantic.scope_count() > 0);
    }

    fn completion_of(fixture: *Fixture, source: []const u8, version: PythonVersion) !Completion {
        assert(source.len > 0);
        assert(source.len < fixture_token_count_max);

        try fixture.prepare(source, version);

        const input: CheckInput = .{
            .raw = fixture.raw.const_slice(),
            .semantic = &fixture.semantic,
            .source = source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
            .version = version,
        };

        const completion = check(&input, &fixture.errors, &fixture.names);

        assert(fixture.errors.count() <= fixture.errors.capacity());

        return completion;
    }

    fn reconciled_offset(fixture: *Fixture, source: []const u8, version: PythonVersion) !u32 {
        assert(source.len > 0);
        assert(source.len < fixture_token_count_max);

        const completion = try fixture.completion_of(source, version);

        try std.testing.expectEqual(.complete, completion);

        fixture.parser.confirmation.reconcile(
            &.{
                .raw = fixture.raw.const_slice(),
                .source = source,
                .tokens = fixture.tokens.slice(),
                .version = version,
            },
            &fixture.tree.diagnostics,
            &fixture.errors,
        );

        const diagnostics = fixture.tree.diagnostic_slice();

        if (diagnostics.len > 0) {
            var best = diagnostics[0].span.offset;

            for (diagnostics[1..]) |diag| best = @min(best, diag.span.offset);

            return best;
        }

        const errors = fixture.errors.const_slice();
        if (errors.len > 0) return errors[0].span.offset;
        return reconciled_none;
    }

    fn kinds_compare(fixture: *const Fixture, expected: []const CheckKind) !void {
        const errors = fixture.errors.const_slice();

        assert(fixture.source.len > 0);
        assert(expected.len <= error_count_max_default);

        try std.testing.expectEqual(expected.len, errors.len);

        for (errors, expected) |held, kind| {
            assert(held.span.offset + held.span.length <= fixture.source.len);
            assert(held.kind.code().len > 0);
            assert(held.kind.message().len > 0);

            try std.testing.expectEqual(kind, held.kind);
        }
    }

    fn rows_compare(fixture: *const Fixture, expected: []const Row) !void {
        const errors = fixture.errors.const_slice();

        assert(fixture.source.len > 0);
        assert(expected.len <= error_count_max_default);

        try std.testing.expectEqual(expected.len, errors.len);

        for (errors, expected) |held, row| {
            assert(held.span.offset + held.span.length <= fixture.source.len);
            assert(held.kind.code().len > 0);
            assert(held.kind.message().len > 0);

            try std.testing.expectEqual(row.kind, held.kind);
            try std.testing.expectEqualStrings(row.text, held.span.text(fixture.source));
        }
    }
};

const Managers = struct {
    count: u32,
    header: []const u8,
    tail: []const u8,
};

const Nest = struct {
    count: u32,
    head: []const u8,
    header: []const u8,
    tail: []const u8,
};

const Row = struct {
    kind: CheckKind,
    text: []const u8,
};

const StarList = struct {
    after: u32,
    before: u32,
    prefix: []const u8,
    suffix: []const u8,
};

const TryHandlerNest = struct {
    count: u32,
    final: []const u8,
    handler: []const u8,
};

const TryNest = struct {
    count: u32,
    head: []const u8,
    inner: []const u8,
    tail: []const u8,
};

const WarningRow = struct {
    category: WarningCategory,
    kind: WarningKind,
    text: []const u8,
};

const fixture_event_count_max: u32 = 1 << 16;
const fixture_token_count_max: u32 = 1 << 14;
const fixture_tree_error_count_max: u32 = 1 << 8;
const gated_source = "try:\n    pass\nexcept* ValueError:\n    pass\n";
const nest_count_max: u32 = 1 << 5;
const nest_source_bytes_max: u32 = 1 << 13;

fn kinds_expect(source: []const u8, version: PythonVersion, expected: []const CheckKind) !void {
    var fixture: Fixture = undefined;

    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const completion = try fixture.completion_of(source, version);

    try std.testing.expectEqual(.complete, completion);
    try fixture.kinds_compare(expected);
}

fn lines_into(out: *ArrayType(u8), text: []const u8, depth: u32) void {
    assert(text.len > 0);
    assert(depth <= nest_count_max + 1);

    var lines = std.mem.splitScalar(u8, text, '\n');

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;

        for (0..depth) |_| out.push_slice("    ");

        out.push_slice(line);
        out.push('\n');
    }

    assert(out.count() > 0);
}

fn managers_into(out: *ArrayType(u8), managers: *const Managers) void {
    assert(managers.header.len < nest_source_bytes_max);
    assert(managers.count > 1);
    assert(managers.count <= nest_count_max);
    assert(managers.tail.len > 0);

    const base: u32 = @intFromBool(managers.header.len > 0);

    out.push_slice(managers.header);
    lines_into(out, "with (", base);

    for (0..managers.count) |_| lines_into(out, "    manager as held,", base);

    lines_into(out, "):", base);
    lines_into(out, managers.tail, base + 1);

    assert(out.count() > managers.header.len);
}

fn nest_into(out: *ArrayType(u8), nest: *const Nest) void {
    assert(nest.header.len < nest_source_bytes_max);
    assert(nest.head.len > 0);
    assert(nest.count <= nest_count_max);
    assert(nest.tail.len > 0);

    const base: u32 = @intFromBool(nest.header.len > 0);

    out.push_slice(nest.header);

    for (0..nest.count) |depth| lines_into(out, nest.head, base + @as(u32, @intCast(depth)));

    lines_into(out, nest.tail, base + nest.count);

    assert(out.count() > nest.header.len);
}

fn nesting_expect(source: *const ArrayType(u8), text: []const u8) !void {
    assert(source.count() > 0);
    assert(text.len > 0);

    try rows_expect(source.const_slice(), .py314, &.{
        .{ .kind = .blocks_nested_too_deep, .text = text },
    });
}

fn rows_expect(source: []const u8, version: PythonVersion, expected: []const Row) !void {
    var fixture: Fixture = undefined;

    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const completion = try fixture.completion_of(source, version);

    try std.testing.expectEqual(.complete, completion);
    try fixture.rows_compare(expected);
}

fn offsets_expect(
    source: []const u8,
    version: PythonVersion,
    expected: []const struct { kind: CheckKind, offset: u32 },
) !void {
    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const completion = try fixture.completion_of(source, version);

    try std.testing.expectEqual(.complete, completion);

    const errors = fixture.errors.const_slice();

    try std.testing.expectEqual(expected.len, errors.len);

    for (errors, expected) |held, item| {
        assert(held.span.offset + held.span.length <= source.len);
        assert(held.kind.code().len > 0);

        try std.testing.expectEqual(item.kind, held.kind);
        try std.testing.expectEqual(item.offset, held.span.offset);
    }
}

fn warnings_compare(
    source: []const u8,
    warnings: []const CheckWarning,
    expected: []const WarningRow,
) !void {
    assert(source.len > 0);
    assert(expected.len <= warning_count_max_default);

    try std.testing.expectEqual(expected.len, warnings.len);

    for (warnings, expected) |held, row| {
        assert(held.span.offset + held.span.length <= source.len);
        assert(held.kind.code().len > 0);
        assert(held.kind.message().len > 0);

        try std.testing.expectEqual(row.category, held.category);
        try std.testing.expectEqual(row.kind, held.kind);
        try std.testing.expectEqualStrings(row.text, held.span.text(source));
    }
}

fn warnings_expect(
    source: []const u8,
    version: PythonVersion,
    expected: []const WarningRow,
) !void {
    assert(source.len > 0);
    assert(expected.len <= warning_count_max_default);

    try with_warnings_expect(source, version, &.{}, expected);
}

fn with_warnings_expect(
    source: []const u8,
    version: PythonVersion,
    expected_errors: []const CheckKind,
    expected_warnings: []const WarningRow,
) !void {
    assert(source.len > 0);
    assert(expected_errors.len <= error_count_max_default);
    assert(expected_warnings.len <= warning_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var warnings_one = try ArrayType(CheckWarning).init(
        std.testing.allocator,
        warning_count_max_default,
    );

    defer warnings_one.deinit(std.testing.allocator);

    var warnings_two = try ArrayType(CheckWarning).init(
        std.testing.allocator,
        warning_count_max_default,
    );

    defer warnings_two.deinit(std.testing.allocator);

    try fixture.prepare(source, version);

    const input: CheckInput = .{
        .raw = fixture.raw.const_slice(),
        .semantic = &fixture.semantic,
        .source = source,
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
        .version = version,
    };

    const outcome: CheckOutcome = check_with_warnings(
        &input,
        &fixture.errors,
        &warnings_one,
        &fixture.names,
    );

    try std.testing.expectEqual(.complete, outcome.completion);
    try std.testing.expectEqual(.complete, outcome.warnings);
    try fixture.kinds_compare(expected_errors);
    try warnings_compare(source, warnings_one.const_slice(), expected_warnings);

    const alone: WarningCompletion = check_warnings(&input, &warnings_two);

    try std.testing.expectEqual(.complete, alone);
    assert(warnings_one.count() == warnings_two.count());
    try warnings_compare(source, warnings_two.const_slice(), expected_warnings);
}

fn star_list_into(out: *ArrayType(u8), list: *const StarList) void {
    assert(list.prefix.len <= 64);
    assert(list.suffix.len <= 64);
    assert(list.before <= 300);
    assert(list.after <= 300);

    var number_buffer: [16]u8 = undefined;

    out.push_slice(list.prefix);

    for (0..list.before) |index| {
        const name = std.mem.print(&number_buffer, "a{d}, ", .{index}) catch unreachable;

        out.push_slice(name);
    }

    out.push_slice("*star");

    for (0..list.after) |index| {
        const name = std.mem.print(&number_buffer, ", c{d}", .{index}) catch unreachable;

        out.push_slice(name);
    }

    out.push_slice(list.suffix);

    assert(out.count() >= list.prefix.len + list.suffix.len + 5);
}

fn try_nest_into(out: *ArrayType(u8), nest: *const TryNest) void {
    assert(nest.head.len > 0);
    assert(nest.tail.len > 0);
    assert(nest.count <= nest_count_max);
    assert(nest.inner.len > 0);

    for (0..nest.count) |depth| lines_into(out, nest.head, @intCast(depth));

    lines_into(out, nest.inner, nest.count);

    var remaining = nest.count;

    while (remaining > 0) {
        remaining -= 1;

        lines_into(out, nest.tail, remaining);
    }

    assert(out.count() > nest.inner.len);
}

fn try_handler_nest_into(out: *ArrayType(u8), nest: *const TryHandlerNest) void {
    assert(nest.handler.len > 0);
    assert(nest.final.len <= 64);
    assert(nest.count <= nest_count_max);

    for (0..nest.count) |depth| {
        const indent: u32 = @intCast(depth);

        lines_into(out, "try:", indent);
        lines_into(out, "pass", indent + 1);
        lines_into(out, nest.handler, indent);
    }

    lines_into(out, "pass", nest.count);

    assert(out.count() > 0);

    if (nest.final.len == 0) return;

    var remaining = nest.count;

    while (remaining > 0) {
        remaining -= 1;

        lines_into(out, nest.final, remaining);
    }
}

test "features and check kinds carry codes, messages, and release versions" {
    const kind: CheckKind = .{ .unsupported = .match_statement };
    const late: CheckKind = .future_import_late;
    const yielded: CheckKind = .yield_outside_function;

    try std.testing.expectEqualStrings("Cannot use `match` statement", kind.message());
    try std.testing.expectEqualStrings("invalid-syntax", kind.code());
    try std.testing.expectEqual(PythonVersion.py310, Feature.match_statement.since());
    try std.testing.expectEqualStrings("`except*`", Feature.except_star.name());
    try std.testing.expectEqualStrings("F404", late.code());
    try std.testing.expectEqualStrings("F704", yielded.code());

    try std.testing.expectEqualStrings(
        "`yield` statement outside of a function",
        yielded.message(),
    );
}

test "return, yield, and await obey function, async, and header scope boundaries" {
    try rows_expect("value = 1\nreturn value\n", .py310, &.{
        .{ .kind = .return_outside_function, .text = "return value" },
    });

    try kinds_expect("def read():\n    return 1\n", .py310, &.{});
    try kinds_expect("class Holder:\n    yield 1\n", .py310, &.{.yield_outside_function});
    try kinds_expect("def read(value):\n    return await value\n", .py310, &.{
        .await_outside_async,
    });

    try kinds_expect(
        "async def read(values):\n    return [await item for item in values]\n",
        .py310,
        &.{},
    );

    try kinds_expect("async def read(value):\n    return lambda: (await value)\n", .py310, &.{
        .await_outside_async,
    });

    try kinds_expect("def read(value=(yield)):\n    pass\n", .py310, &.{.yield_outside_function});
    try kinds_expect("read = lambda value=(yield): 0\n", .py310, &.{.yield_outside_function});
    try kinds_expect("class Holder(key=(yield)):\n    pass\n", .py310, &.{.yield_outside_function});
    try kinds_expect("async def read(value=await other):\n    pass\n", .py310, &.{
        .await_outside_function,
        .await_outside_async,
    });

    try kinds_expect(
        "class Holder:\n    def read[Held](self, value: Held = (yield)):\n        pass\n",
        .py314,
        &.{.yield_outside_function},
    );

    try kinds_expect("def outer():\n    class Holder(key=(yield)):\n        pass\n", .py310, &.{});
    try kinds_expect("def outer():\n    return lambda value=(yield): 0\n", .py310, &.{});
    try kinds_expect(
        "async def outer():\n    def read(value=await other):\n        pass\n",
        .py310,
        &.{},
    );
}

test "bare except ordering, duplicate parameters, and future import placement" {
    try kinds_expect(
        "try:\n    pass\nexcept:\n    pass\nexcept ValueError:\n    pass\n",
        .py310,
        &.{.except_not_last},
    );

    try kinds_expect(
        "try:\n    pass\nexcept ValueError:\n    pass\nexcept:\n    pass\n",
        .py310,
        &.{},
    );

    const source = "def read(value, value):\n    pass\n";
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const completion = try fixture.completion_of(source, .py310);

    try std.testing.expectEqual(.complete, completion);
    try fixture.rows_compare(&.{.{ .kind = .duplicate_parameter, .text = "value" }});
    try std.testing.expectEqual(16, fixture.errors.get(0).span.offset);
    try kinds_expect("read = lambda value, value: 0\n", .py310, &.{.duplicate_parameter});
    try kinds_expect("import os\nfrom __future__ import annotations\n", .py310, &.{
        .future_import_late,
    });

    try kinds_expect(
        "\"doc\"\nfrom __future__ import annotations\nfrom __future__ import division\n",
        .py310,
        &.{},
    );
}

test "global and nonlocal declarations validate ordering, enclosing bindings, and conflicts" {
    const after_read =
        \\counter = 0
        \\def read():
        \\    print(counter)
        \\    global counter
        \\    counter = 1
        \\
    ;

    try rows_expect(after_read, .py310, &.{
        .{ .kind = .global_after_use, .text = "global counter" },
    });

    const before_read =
        \\counter = 0
        \\def read():
        \\    global counter
        \\    print(counter)
        \\
    ;

    try kinds_expect(before_read, .py310, &.{});
    try kinds_expect("held = 1\nnonlocal held\n", .py310, &.{.nonlocal_after_assign});
    try kinds_expect("nonlocal held\n", .py310, &.{.nonlocal_at_module});

    const missing_binding =
        \\def outer():
        \\    def inner():
        \\        nonlocal missing
        \\        missing = 1
        \\
    ;

    try rows_expect(missing_binding, .py310, &.{
        .{ .kind = .nonlocal_without_binding, .text = "nonlocal missing" },
    });

    const past_class =
        \\class Holder:
        \\    held = 1
        \\
        \\    def read(self):
        \\        nonlocal held
        \\
    ;

    try kinds_expect(past_class, .py310, &.{.nonlocal_without_binding});

    const two_scopes_out =
        \\def outer():
        \\    def middle():
        \\        def inner():
        \\            nonlocal held
        \\            held = 1
        \\    held = 2
        \\
    ;

    try kinds_expect(two_scopes_out, .py310, &.{});

    try rows_expect(
        "def outer():\n    held = 1\n    def inner():\n" ++
            "        global held\n        nonlocal held\n",
        .py310,
        &.{.{ .kind = .nonlocal_and_global, .text = "global held" }},
    );

    try rows_expect(
        "def outer():\n    held = 1\n    def inner():\n" ++
            "        nonlocal held\n        global held\n",
        .py310,
        &.{.{ .kind = .nonlocal_and_global, .text = "nonlocal held" }},
    );
}

test "annotated names and comprehension walrus declarations obey global and nonlocal rules" {
    try rows_expect("def read():\n    global held\n    held: int\n", .py310, &.{
        .{ .kind = .annotated_global, .text = "held: int" },
    });

    try rows_expect("def read():\n    held: int = 1\n    global held\n", .py310, &.{
        .{ .kind = .global_after_use, .text = "global held" },
        .{ .kind = .annotated_global, .text = "global held" },
    });

    try kinds_expect("class Holder:\n    global held\n    held: int\n", .py310, &.{
        .annotated_global,
    });

    try rows_expect(
        "def outer():\n    held = 1\n    def inner():\n        held: int\n        nonlocal held\n",
        .py310,
        &.{.{ .kind = .annotated_nonlocal, .text = "nonlocal held" }},
    );

    try kinds_expect(
        "def outer():\n    held = 1\n    def inner():\n        nonlocal held\n        held: int\n",
        .py310,
        &.{.annotated_nonlocal},
    );

    try kinds_expect("global held\nheld: int\n", .py310, &.{});
    try kinds_expect("def read():\n    global held\n    (held): int\n", .py310, &.{});

    try rows_expect("held = 1\ndef read():\n    global held\n    held: int = 2\n", .py310, &.{
        .{ .kind = .annotated_global, .text = "held: int = 2" },
    });

    try kinds_expect("def read():\n    global held\n    held: int = 2\n", .py310, &.{
        .annotated_global,
    });

    try rows_expect(
        "def outer():\n    held = 1\n    def inner():\n        nonlocal held\n" ++
            "        held: int = 2\n",
        .py310,
        &.{.{ .kind = .annotated_nonlocal, .text = "held: int = 2" }},
    );

    try kinds_expect("held = 1\ndef read():\n    global held\n    (held): int = 2\n", .py310, &.{});

    for ([_][]const u8{ "held: int = 1\nglobal held\n", "held: int\nglobal held\n" }) |source| {
        try rows_expect(source, .py310, &.{.{ .kind = .annotated_global, .text = "global held" }});
    }

    try kinds_expect("global held\nheld: int = 1\n", .py310, &.{});

    const head = "def outer():\n    held = 1\n    def inner():\n";

    try kinds_expect(
        head ++ "        nonlocal held\n        held: int = 1\n        global held\n",
        .py310,
        &.{ .annotated_nonlocal, .global_after_use, .nonlocal_and_global },
    );

    try kinds_expect(
        head ++ "        nonlocal held\n        global held\n        held: int = 1\n",
        .py310,
        &.{ .annotated_global, .nonlocal_and_global },
    );

    try kinds_expect("[held := one for one in ()]\nglobal held\n", .py310, &.{});

    try rows_expect("(held := 1)\nglobal held\n", .py310, &.{
        .{ .kind = .global_after_use, .text = "global held" },
    });

    try rows_expect(
        "def read():\n    [held := one for one in ()]\n    global held\n",
        .py310,
        &.{.{ .kind = .global_after_use, .text = "global held" }},
    );
}

test "a name bound or read before its nonlocal declaration names the binding or the read" {
    const assigned = [_][]const u8{
        "        held = 2\n",
        "        held += 2\n",
        "        del held\n",
        "        for held in []:\n            pass\n",
        "        def held():\n            pass\n",
        "        try:\n            pass\n        except ValueError as held:\n            pass\n",
    };

    var buffer: [256]u8 = undefined;

    for (assigned) |line| {
        const source = try std.mem.print(
            &buffer,
            "def outer():\n    held = 1\n    def inner():\n{s}        nonlocal held\n",
            .{line},
        );

        try rows_expect(source, .py310, &.{
            .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        });
    }

    try rows_expect(
        "def outer():\n    held = 1\n    def inner():\n" ++
            "        print(held)\n        nonlocal held\n",
        .py310,
        &.{.{ .kind = .nonlocal_after_use, .text = "nonlocal held" }},
    );

    const accepted = [_][]const u8{
        "        import held\n",
        "        lambda: held\n",
        "        [held for item in []]\n",
    };

    for (accepted) |line| {
        const source = try std.mem.print(
            &buffer,
            "def outer():\n    held = 1\n    def inner():\n{s}        nonlocal held\n",
            .{line},
        );

        try kinds_expect(source, .py310, &.{});
    }
}

test "a name bound or read between two declarations names the binding or the read" {
    const assigned = [_][]const u8{
        "        held = 2\n",
        "        held += 2\n",
        "        del held\n",
        "        for held in []:\n            pass\n",
        "        def held():\n            pass\n",
        "        class held:\n            pass\n",
        "        [held := 1 for item in []]\n",
        "        try:\n            pass\n        except ValueError as held:\n            pass\n",
    };

    var buffer: [256]u8 = undefined;

    for (assigned) |line| {
        for ([_][]const u8{ "held = 1", "pass" }) |first| {
            const source = try std.mem.print(
                &buffer,
                "def outer():\n    {s}\n    def inner():\n        global held\n" ++
                    "{s}        global held\n",
                .{ first, line },
            );

            try rows_expect(source, .py310, &.{
                .{ .kind = .global_after_use, .text = "global held" },
            });
        }

        const source = try std.mem.print(
            &buffer,
            "def outer():\n    held = 1\n    def inner():\n        nonlocal held\n" ++
                "{s}        nonlocal held\n",
            .{line},
        );

        try rows_expect(source, .py310, &.{
            .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        });
    }

    for ([_][]const u8{ "global", "nonlocal" }) |word| {
        const read = try std.mem.print(
            &buffer,
            "def outer():\n    held = 1\n    def inner():\n        {s} held\n" ++
                "        print(held)\n        {s} held\n",
            .{ word, word },
        );

        const kind: CheckKind = if (word.len == 6) .global_after_use else .nonlocal_after_use;
        const text = if (word.len == 6) "global held" else "nonlocal held";

        try rows_expect(read, .py310, &.{.{ .kind = kind, .text = text }});

        const imported = try std.mem.print(
            &buffer,
            "def outer():\n    held = 1\n    def inner():\n        {s} held\n" ++
                "        import held\n        {s} held\n",
            .{ word, word },
        );

        try kinds_expect(imported, .py310, &.{});
    }
}

test "parameter declarations, type parameters, and imports obey global and nonlocal rules" {
    try rows_expect("def read(held):\n    global held\n", .py310, &.{
        .{ .kind = .parameter_global, .text = "global held" },
    });

    try rows_expect(
        "def outer():\n    held = 1\n    def inner(held):\n        nonlocal held\n",
        .py310,
        &.{.{ .kind = .parameter_nonlocal, .text = "nonlocal held" }},
    );

    const head = "def outer[held]():\n    class Holder:\n";
    const tail = "        class Inner:\n            nonlocal held\n";

    try kinds_expect(head ++ "        held = 1\n" ++ tail, .py314, &.{});
    try kinds_expect(head ++ tail, .py314, &.{.nonlocal_type_parameter});

    try kinds_expect(
        head ++ "        global held\n" ++ tail,
        .py314,
        &.{.nonlocal_type_parameter},
    );

    const sources = [_][]const u8{
        "def outer():\n    held = 1\n    def inner[held]():\n" ++
            "        nonlocal held\n    return held\n",
        "def outer[held]():\n    def inner():\n        nonlocal held\n",
        "def outer():\n    held = 1\n    class Holder[held]:\n        def read(self):\n" ++
            "            nonlocal held\n",
    };

    for (sources) |source| {
        try rows_expect(source, .py314, &.{
            .{ .kind = .nonlocal_type_parameter, .text = "nonlocal held" },
        });
    }

    try kinds_expect(
        "def outer():\n    held = 1\n    type Alias[held] = int\n    def inner():\n" ++
            "        nonlocal held\n",
        .py314,
        &.{},
    );

    try kinds_expect("def read():\n    import held\n    global held\n", .py310, &.{});
    try kinds_expect("def read():\n    from module import held\n    global held\n", .py310, &.{});
}

test "a nonlocal class cell inside a class reads as nothing" {
    const class_sources = [_][]const u8{
        "class Holder:\n    def read(self):\n        nonlocal __class__\n",
        "class Holder:\n    def read(self):\n" ++
            "        def inner():\n            nonlocal __class__\n",
        "class Holder:\n    class Inner:\n        nonlocal __class__\n",
        "class Holder:\n    async def read(self):\n        nonlocal __class__\n",
        "class Holder:\n    def read(self):\n        nonlocal __\u{ff43}lass__\n",
    };
    const classdict_sources = [_][]const u8{
        "class Holder:\n    def read(self):\n        nonlocal __classdict__\n",
        "class Holder:\n    async def read(self):\n        nonlocal __classdict__\n",
        "class Holder:\n    class Inner:\n        nonlocal __classdict__\n",
        "class Holder:\n    def read(self):\n        nonlocal __\u{ff43}lassdict__\n",
        "class Holder:\n    def read(self):\n        nonlocal __class__, __classdict__\n",
    };
    const conditional_sources = [_][]const u8{
        "class Holder:\n    def read(self):\n        nonlocal __conditional_annotations__\n",
        "class Holder:\n    async def read(self):\n        nonlocal __conditional_annotations__\n",
        "class Holder:\n    class Inner:\n        nonlocal __conditional_annotations__\n",
        "class Holder:\n    def read(self):\n        nonlocal __conditional_\u{ff41}nnotations__\n",
    };

    for (class_sources) |source| {
        try kinds_expect(source, .py38, &.{});
        try kinds_expect(source, .py310, &.{});
        try kinds_expect(source, .py314, &.{});
    }

    for (classdict_sources) |source| {
        try kinds_expect(source, .py310, &.{.nonlocal_without_binding});
        try kinds_expect(source, .py311, &.{.nonlocal_without_binding});
        try kinds_expect(source, .py312, &.{});
        try kinds_expect(source, .py314, &.{});
    }

    for (conditional_sources) |source| {
        try kinds_expect(source, .py310, &.{.nonlocal_without_binding});
        try kinds_expect(source, .py312, &.{.nonlocal_without_binding});
        try kinds_expect(source, .py313, &.{.nonlocal_without_binding});
        try kinds_expect(source, .py314, &.{});
        try kinds_expect(source, .py315, &.{});
    }

    try kinds_expect(
        "def read():\n    nonlocal __class__\n",
        .py310,
        &.{.nonlocal_without_binding},
    );

    try kinds_expect(
        "class Holder:\n    def read(self):\n        nonlocal __classdictcell__\n",
        .py314,
        &.{.nonlocal_without_binding},
    );

    try kinds_expect(
        "class Holder:\n    def read(self):\n        nonlocal __\u{ff43}lasses__\n",
        .py314,
        &.{.nonlocal_without_binding},
    );
}

test "a class cell that a statement stores before its nonlocal declaration is reported" {
    const stores = [_][]const u8{
        "        __class__ = 1\n",
        "        async def __class__(): pass\n",
        "        class __class__: pass\n",
        "        def __class__(): pass\n",
        "        match a:\n            case 1 as __class__: pass\n",
        "        match a:\n            case [*__class__]: pass\n",
        "        match a:\n            case __class__: pass\n",
        "        match a:\n            case {**__class__}: pass\n",
        "        try: pass\n        except E as __class__: pass\n",
    };

    const head = "class Holder:\n    def read(self):\n";
    const declaration = "        nonlocal __class__\n";
    const reported = [_]Row{.{ .kind = .nonlocal_after_assign, .text = "nonlocal __class__" }};
    var buffer: [256]u8 = undefined;

    for (stores) |store| {
        for ([_]PythonVersion{ .py310, .py312, .py315 }) |version| {
            const above = try std.mem.print(&buffer, "{s}{s}{s}", .{ head, store, declaration });

            try rows_expect(above, version, &reported);

            const below = try std.mem.print(&buffer, "{s}{s}{s}", .{ head, declaration, store });

            try kinds_expect(below, version, &.{});
        }
    }

    const alias = head ++ "        type __class__ = 1\n" ++ declaration;
    const imported = head ++ "        import a as __class__\n" ++ declaration;

    const cells = head ++ "        def __classdict__(): pass\n        nonlocal __classdict__\n" ++
        "        def __conditional_annotations__(): pass\n" ++
        "        nonlocal __conditional_annotations__\n";

    try rows_expect(alias, .py312, &reported);
    try kinds_expect(imported, .py310, &.{});
    try kinds_expect(imported, .py315, &.{});

    try rows_expect(cells, .py315, &.{
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal __classdict__" },
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal __conditional_annotations__" },
    });
}

test "a definition between two nonlocal declarations of a comprehension variable is reported" {
    const source =
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (1,)]
        \\        def read():
        \\            nonlocal value
        \\            def value(): pass
        \\            nonlocal value
        \\
    ;

    for ([_]PythonVersion{ .py310, .py311, .py312, .py313, .py314, .py315 }) |version| {
        try rows_expect(source, version, &.{
            .{ .kind = .nonlocal_after_assign, .text = "nonlocal value" },
        });
    }
}

test "an annotated store in an else clause precedes the declarations in the handlers before 3.13" {
    const head =
        "def outer():\n    held = 1\n    def inner():\n" ++
        "        try:\n            held = 1\n";

    const declared = "        except E:\n            nonlocal held\n";
    const foot = "        else:\n            held: int = 1\n";

    try rows_expect(head ++ declared ++ foot, .py312, &.{
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        .{ .kind = .annotated_nonlocal, .text = "nonlocal held" },
    });

    try rows_expect(head ++ declared ++ foot, .py313, &.{
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        .{ .kind = .annotated_nonlocal, .text = "held: int = 1" },
    });

    const both = head ++ declared ++ "        except F:\n            global held\n" ++ foot;

    try rows_expect(both, .py312, &.{
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        .{ .kind = .nonlocal_after_assign, .text = "nonlocal held" },
        .{ .kind = .annotated_nonlocal, .text = "nonlocal held" },
        .{ .kind = .global_after_use, .text = "global held" },
        .{ .kind = .global_after_use, .text = "global held" },
        .{ .kind = .nonlocal_and_global, .text = "nonlocal held" },
    });
}

test "a nonlocal declaration of a module conflicts with global declarations of its name" {
    const conflicts = [_][]const u8{
        "[(held := one) for one in ()]\nnonlocal held\n",
        "class Holder:\n    global held\nnonlocal held\n",
        "def read():\n    global held\nnonlocal held\n",
        "nonlocal held\n[(held := one) for one in ()]\n",
        "nonlocal held\ndef read():\n    global held\n",
    };

    for (conflicts) |source| {
        for ([_]PythonVersion{ .py310, .py315 }) |version| {
            try rows_expect(source, version, &.{
                .{ .kind = .nonlocal_and_global, .text = "nonlocal held" },
            });
        }
    }

    try rows_expect("def read():\n    global other\nnonlocal held\n", .py310, &.{
        .{ .kind = .nonlocal_at_module, .text = "nonlocal held" },
    });

    try rows_expect("nonlocal held, other\n", .py310, &.{
        .{ .kind = .nonlocal_at_module, .text = "nonlocal held, other" },
    });
}

test "a walrus in an annotation scope beside a class dictionary variable is reported once" {
    const head = "class Holder:\n    __classdict__ = 1\n";
    const alias = head ++ "    type Held = (value := 1) + value\n";
    const method = head ++ "    def read[T](self: (value := 1)) -> value: pass\n";
    const aliased: ScopeUse = .{ .expression = .named_expression, .scope = .type_alias };
    const annotated: ScopeUse = .{ .expression = .named_expression, .scope = .annotation };
    const generic: ScopeUse = .{ .expression = .named_expression, .scope = .generic };

    for ([_]PythonVersion{ .py312, .py313, .py314, .py315 }) |version| {
        const scope = if (version.at_least(.py314)) annotated else generic;

        try kinds_expect(alias, version, &.{.{ .expression_in_type_scope = aliased }});
        try kinds_expect(method, version, &.{.{ .expression_in_type_scope = scope }});
    }
}

test "a type parameter below a walrus that stores to the class cell name is only unsupported" {
    const source =
        \\[(__class__ := held) for held in (1,)]
        \\held = 1
        \\class held(metaclass=held):
        \\    class Inner[held](metaclass=held):
        \\        print(other, held)
        \\
    ;

    for ([_]PythonVersion{ .py38, .py310, .py311 }) |version| {
        try kinds_expect(source, version, &.{.{ .unsupported = .type_parameters }});
    }

    try kinds_expect(source, .py312, &.{});
    try kinds_expect(source, .py315, &.{});
}

test "nonlocal bindings find annotated, deleted, and class-mangled enclosing names" {
    const sources = [_][]const u8{
        "def outer():\n    held: int\n    def inner():\n        nonlocal held\n",
        "def outer():\n    held = 2\n    def inner():\n        nonlocal held\n    held: int\n",
        "def outer():\n    held = 1\n    del held\n    def inner():\n        nonlocal held\n",
        "def outer(other):\n    if other:\n        del held\n" ++
            "    def inner():\n        nonlocal held\n",
    };

    for (sources) |source| try kinds_expect(source, .py310, &.{});

    try kinds_expect(
        "def outer():\n    global held\n    def inner():\n        nonlocal held\n",
        .py310,
        &.{.nonlocal_without_binding},
    );

    const found =
        \\def outer():
        \\    _A__held = 1
        \\
        \\    class A:
        \\        def read(self):
        \\            nonlocal __held
        \\
    ;
    const missing =
        \\def outer():
        \\    __held = 1
        \\
        \\    class A:
        \\        def read(self):
        \\            nonlocal __held
        \\
    ;

    try kinds_expect(found, .py310, &.{});
    try rows_expect(missing, .py310, &.{
        .{ .kind = .nonlocal_without_binding, .text = "nonlocal __held" },
    });

    try rows_expect("class A:\n    def read(self, __held):\n        global _A__held\n", .py310, &.{
        .{ .kind = .parameter_global, .text = "global _A__held" },
    });

    try rows_expect("class A:\n    def read(self, _A__held):\n        global __held\n", .py310, &.{
        .{ .kind = .parameter_global, .text = "global __held" },
    });

    try rows_expect("class A:\n    global __held\n    _A__held: int\n", .py310, &.{
        .{ .kind = .annotated_global, .text = "_A__held: int" },
    });

    try rows_expect("class A:\n    global _A__held\n    __held: int\n", .py310, &.{
        .{ .kind = .annotated_global, .text = "__held: int" },
    });

    try kinds_expect("class A:\n    global __held\n    __other: int\n", .py310, &.{});
}

test "assignment, delete, and starred targets enforce target grammar rules" {
    try rows_expect("values = [1]\n*first, *second = values\n", .py310, &.{
        .{ .kind = .starred_multiple, .text = "*first, *second" },
    });

    try rows_expect("values = [1]\nfirst, (second, *third, *fourth) = values\n", .py310, &.{
        .{ .kind = .starred_multiple, .text = "(second, *third, *fourth)" },
    });

    try kinds_expect("values = [1]\nfirst = *values, *values\n", .py310, &.{});
    try rows_expect("def read():\n    pass\nfor read() in [1]:\n    pass\n", .py310, &.{
        .{ .kind = .target_assign_invalid, .text = "read()" },
    });

    try rows_expect("def read():\n    pass\nwith read as read():\n    pass\n", .py310, &.{
        .{ .kind = .target_assign_invalid, .text = "read()" },
    });

    try rows_expect("def read():\n    pass\nheld = [1 for read() in [1]]\n", .py310, &.{
        .{ .kind = .target_assign_invalid, .text = "read()" },
    });

    try rows_expect("for *first, *second in [1]:\n    pass\n", .py310, &.{
        .{ .kind = .starred_multiple, .text = "*first, *second" },
    });

    try rows_expect("def read():\n    pass\nread() = 1\n", .py310, &.{
        .{ .kind = .target_assign_invalid, .text = "read()" },
    });

    try rows_expect("def read():\n    pass\nheld, read() = 1, 2\n", .py310, &.{
        .{ .kind = .target_assign_invalid, .text = "read()" },
    });

    try rows_expect("*held = [1]\n", .py310, &.{
        .{ .kind = .starred_target_alone, .text = "*held" },
    });

    try kinds_expect("*held, = [1]\n[*held] = [1]\n", .py310, &.{});
    try rows_expect("def read():\n    pass\ndel read()\n", .py310, &.{
        .{ .kind = .target_delete_invalid, .text = "read()" },
    });

    try rows_expect("held = [1]\ndel [held, *held]\n", .py310, &.{
        .{ .kind = .target_delete_invalid, .text = "*held" },
    });

    try kinds_expect(
        "held = [0]\nheld[0] = 1\nheld.first = 2\ndel held[0], held.first\n",
        .py310,
        &.{},
    );
}

test "match case irrefutability and string pattern validation" {
    const irrefutable =
        \\def read(value):
        \\    match value:
        \\        case _:
        \\            return 0
        \\        case 1:
        \\            return 1
        \\
    ;

    try rows_expect(irrefutable, .py310, &.{.{ .kind = .irrefutable_case_not_last, .text = "_" }});

    const format_values =
        \\match value:
        \\    case f"":
        \\        pass
        \\    case f"{value}":
        \\        pass
        \\    case "a" f"b":
        \\        pass
        \\    case t"x":
        \\        pass
        \\    case Holder(f"c", key=f"d"):
        \\        pass
        \\    case [f"e" | "g"]:
        \\        pass
        \\
    ;

    try rows_expect(format_values, .py314, &.{
        .{ .kind = .pattern_value_invalid, .text = "f\"\"" },
        .{ .kind = .pattern_value_invalid, .text = "f\"{value}\"" },
        .{ .kind = .pattern_value_invalid, .text = "\"a\" f\"b\"" },
        .{ .kind = .pattern_value_invalid, .text = "t\"x\"" },
        .{ .kind = .pattern_value_invalid, .text = "f\"c\"" },
        .{ .kind = .pattern_value_invalid, .text = "f\"d\"" },
        .{ .kind = .pattern_value_invalid, .text = "f\"e\"" },
    });

    const format_key =
        \\match value:
        \\    case {f"": _, "a": f"b"}:
        \\        pass
        \\
    ;

    try rows_expect(format_key, .py314, &.{
        .{ .kind = .pattern_key_invalid, .text = "{f\"\": _, \"a\": f\"b\"}" },
        .{ .kind = .pattern_value_invalid, .text = "f\"b\"" },
    });

    const plain_strings =
        \\match value:
        \\    case "a" "b":
        \\        pass
        \\    case {"a": b"c"}:
        \\        pass
        \\
    ;

    try kinds_expect(plain_strings, .py314, &.{});

    const guarded =
        \\def read(value, other):
        \\    match value:
        \\        case _ if other:
        \\            return 0
        \\        case 1:
        \\            return 1
        \\
    ;

    try kinds_expect(guarded, .py310, &.{});
}

test "walrus expressions in comprehensions validate iterables, rebinding, and enclosing scopes" {
    try rows_expect("values = [1]\nfound = [item for item in (other := values)]\n", .py310, &.{
        .{ .kind = .walrus_in_comprehension_iterable, .text = "other := values" },
    });

    try kinds_expect("values = [1]\nfound = [item for item in values if (item := 0)]\n", .py310, &.{
        .walrus_rebinds_comprehension_variable,
    });

    try kinds_expect("values = [1]\nfound = [(item := 2) for item in values]\n", .py310, &.{
        .walrus_rebinds_comprehension_variable,
    });

    try kinds_expect(
        "values = [1]\nfound = [item for item in values if (other := item)]\n",
        .py310,
        &.{},
    );

    const class_body = [_][]const u8{
        "class Holder:\n    [(held := item) for item in items]\n",
        "class Holder:\n    [[(held := 1) for item in items] for other in others]\n",
        "class Holder:\n    def read(self, value=[(held := 1) for item in items]):\n        pass\n",
        "class Holder:\n    read = lambda value=[(held := 1) for item in items]: 0\n",
        "class Holder:\n    def read(self) -> [(held := 1) for item in items]:\n        pass\n",
        "class Holder[Held]:\n    [(held := 1) for item in items]\n",
        "def outer():\n    class Holder:\n        [(held := 1) for item in items]\n",
    };

    for (class_body) |source| {
        try kinds_expect(source, .py314, &.{.walrus_comprehension_in_class});
    }

    const alias = [_][]const u8{
        "class Holder:\n    type Alias = [(held := 1) for item in items]\n",
        "type Alias = [(held := 1) for item in items]\n",
        "type Alias[Held] = [(Held := 1) for item in items]\n",
        "def outer():\n    type Alias = [(held := 1) for item in items]\n",
    };

    for (alias) |source| try kinds_expect(source, .py314, &.{.walrus_comprehension_in_type_alias});

    const generic = [_][]const u8{
        "class Holder[Held]([(held := 3) for item in range(2)] and Base):\n    pass\n",
        "class Holder[Held](key=[(held := 3) for item in range(2)]):\n    pass\n",
        "def read[Held](value: [(held := 1) for item in items]):\n    pass\n",
        "def read[Held]() -> [(held := 3) for item in range(2)]:\n    pass\n",
    };

    for (generic) |source| try kinds_expect(source, .py314, &.{.walrus_comprehension_in_generic});

    const bound = [_][]const u8{
        "def read[Held: [(held := 3) for item in range(2)]]():\n    pass\n",
        "def read[Held = [(held := 3) for item in range(2)]]():\n    pass\n",
        "class Holder[Held: [(held := 3) for item in range(2)]]:\n    pass\n",
        "type Alias[Held: [(held := 3) for item in range(2)]] = int\n",
    };

    for (bound) |source| try kinds_expect(source, .py314, &.{.walrus_comprehension_in_type_bound});

    try rows_expect("class Holder:\n    [(held := item) for item in items]\n", .py314, &.{
        .{ .kind = .walrus_comprehension_in_class, .text = "held" },
    });
}

test "walrus expressions in lambdas, plain headers, and attribute or subscript targets" {
    const sources = [_][]const u8{
        "class Holder:\n    def read(self):\n        [(held := 1) for item in items]\n",
        "class Holder:\n    [lambda: (held := 1) for item in items]\n",
        "class Holder:\n    [(lambda: [(held := 1) for item in items]) for other in others]\n",
        "def read[Held](value=[(held := 1) for item in items]):\n    pass\n",
        "class Holder(key=[(held := 3) for item in range(2)]):\n    pass\n",
        "held: [(other := 1) for item in items]\n",
        "read = lambda: [(held := 1) for item in items]\n",
    };

    for (sources) |source| try kinds_expect(source, .py314, &.{});

    try kinds_expect("class Holder:\n    [item for item in (other := items)]\n", .py314, &.{
        .walrus_in_comprehension_iterable,
    });

    try kinds_expect(
        "def read():\n    [(lambda: (item := 0)) for item in range(3)]\n",
        .py310,
        &.{},
    );

    try kinds_expect(
        "def read():\n    [[(lambda: (item := 0)) for other in items] for item in range(3)]\n",
        .py310,
        &.{},
    );

    try kinds_expect(
        "def read():\n    [(lambda value=(item := 0): value) for item in items]\n",
        .py310,
        &.{.walrus_rebinds_comprehension_variable},
    );

    try kinds_expect("found = [item for item in (lambda: (other := 1))()]\n", .py310, &.{
        .walrus_in_comprehension_iterable,
    });

    try kinds_expect("found = [(held := 1) for held.field in values]\n", .py312, &.{});
    try kinds_expect("found = [(held := 1) for held[0] in values]\n", .py312, &.{});

    try kinds_expect("found = [(held := 1) for held.field in values]\n", .py311, &.{
        .walrus_rebinds_comprehension_variable,
    });

    try kinds_expect("found = [(held := 1) for held[0] in values]\n", .py311, &.{
        .walrus_rebinds_comprehension_variable,
    });

    try kinds_expect("found = [(held := 1) for (held, *other) in values]\n", .py312, &.{
        .walrus_rebinds_comprehension_variable,
    });
}

test "syntax features are gated by the python release that introduced them" {
    const match_source =
        "def read(value):\n    match value:\n        case 1:\n            return 1\n";

    const alias_source = "type Held = int\n";
    const type_parameters_source = "def read[Held](value: Held) -> Held:\n    return value\n";
    const default_source = "def read[Held = int]() -> Held:\n    return Held()\n";

    try kinds_expect(match_source, .py39, &.{.{ .unsupported = .match_statement }});
    try kinds_expect(match_source, .py310, &.{});
    try kinds_expect(alias_source, .py311, &.{.{ .unsupported = .type_alias_statement }});
    try kinds_expect(alias_source, .py312, &.{});
    try kinds_expect(type_parameters_source, .py311, &.{.{ .unsupported = .type_parameters }});
    try kinds_expect(type_parameters_source, .py312, &.{});

    try rows_expect(default_source, .py312, &.{
        .{ .kind = .{ .unsupported = .type_parameter_defaults }, .text = "[" },
    });

    try kinds_expect(default_source, .py313, &.{});

    const except_tuple = "try:\n    pass\nexcept ValueError, TypeError:\n    pass\n";
    const parenthesized = "try:\n    pass\nexcept (ValueError, TypeError):\n    pass\n";

    try rows_expect(except_tuple, .py313, &.{
        .{
            .kind = .{ .unsupported = .unparenthesized_except_tuple },
            .text = "ValueError, TypeError",
        },
    });

    try kinds_expect(except_tuple, .py314, &.{});
    try kinds_expect(parenthesized, .py313, &.{});
    try kinds_expect(gated_source, .py310, &.{.{ .unsupported = .except_star }});
    try kinds_expect(gated_source, .py311, &.{});

    const with_items =
        \\def read(first, second):
        \\    with (first as one, second as two):
        \\        return one, two
        \\
    ;

    try kinds_expect(with_items, .py38, &.{.{ .unsupported = .parenthesized_with_items }});
    try kinds_expect(with_items, .py39, &.{});

    const single_with = "def read(first):\n    with (first as one):\n        return one\n";

    try rows_expect(single_with, .py38, &.{
        .{ .kind = .{ .unsupported = .parenthesized_with_items }, .text = "as" },
    });

    try kinds_expect(single_with, .py39, &.{});

    const template_source = "held = t\"text\"\n";
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    try fixture.prepare(template_source, .py313);

    try std.testing.expectEqual(1, fixture.tree.diagnostic_slice().len);
    try std.testing.expectEqual(8, fixture.tree.diagnostic_slice()[0].span.offset);
    try kinds_expect(template_source, .py314, &.{});
    try kinds_expect("held = \"text\"\nother = rb\"text\"\nthird = f\"{held}\"\n", .py38, &.{});

    for (std.enums.values(Feature)) |feature| {
        try std.testing.expect(feature.name().len > 0);
        try std.testing.expect(feature.message().len > feature.name().len);
        try std.testing.expect(feature.since().at_least(.py39));
    }
}

test "an error table that fills reports the pass incomplete" {
    const source = "return 1\n" ++ "return 2\n";
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, 1);
    defer fixture.deinit();

    const completion = try fixture.completion_of(source, .py310);

    try std.testing.expectEqual(.errors_full, completion);
    try std.testing.expectEqual(1, fixture.errors.count());
}

test "type parameter lists reject empty, starred bounds, duplicates, reserved, and misordered" {
    try rows_expect("def read[](): pass\n", .py314, &.{
        .{ .kind = .type_parameters_empty, .text = "]" },
    });

    try rows_expect("class Holder[](): pass\n", .py314, &.{
        .{ .kind = .type_parameters_empty, .text = "]" },
    });

    try rows_expect("type Alias[] = int\n", .py314, &.{
        .{ .kind = .type_parameters_empty, .text = "]" },
    });

    const bounds =
        \\def read[*Shape: int](): pass
        \\def read[**Params: int](): pass
        \\def read[*Shape: (int, str)](): pass
        \\def read[**Params: (int, str)](): pass
        \\def read[Held: int, Other: (int, str)](): pass
        \\
    ;

    try rows_expect(bounds, .py314, &.{
        .{ .kind = .{ .type_parameter_bound = .type_variable_tuple_bound }, .text = ":" },
        .{ .kind = .{ .type_parameter_bound = .parameter_specification_bound }, .text = ":" },
        .{ .kind = .{ .type_parameter_bound = .type_variable_tuple_constraints }, .text = ":" },
        .{
            .kind = .{ .type_parameter_bound = .parameter_specification_constraints },
            .text = ":",
        },
    });

    const invalid =
        \\def read[Held, Held](): pass
        \\type Alias[Held, *Held] = int
        \\class Holder[Held, Other, **Held]: pass
        \\class Holder[__classdict__]: pass
        \\def read[*__classdict__](): pass
        \\def read[Held = int, Other](): pass
        \\def read[*Shape = *tuple[int], Other](): pass
        \\def read[Held = int, **Params](): pass
        \\def read[Held = int, Other = str](): pass
        \\
    ;

    try rows_expect(invalid, .py314, &.{
        .{ .kind = .type_parameter_duplicate, .text = "Held" },
        .{ .kind = .type_parameter_duplicate, .text = "*Held" },
        .{ .kind = .type_parameter_duplicate, .text = "**Held" },
        .{ .kind = .type_parameter_reserved, .text = "__classdict__" },
        .{ .kind = .type_parameter_reserved, .text = "*__classdict__" },
        .{ .kind = .type_parameter_order, .text = "Other" },
        .{ .kind = .type_parameter_order, .text = "Other" },
        .{ .kind = .type_parameter_order, .text = "**Params" },
    });

    const starred_defaults =
        \\type Alias[*Shape = *tuple[int]] = int
        \\def read[*Shape = *tuple[int]](): pass
        \\class Holder[*Shape = *tuple[int]]: pass
        \\
    ;

    try kinds_expect(starred_defaults, .py314, &.{});
    try rows_expect("def read[*Shape = *first, *rest](): pass\n", .py314, &.{
        .{ .kind = .type_parameter_order, .text = "*rest" },
    });
}

test "starred expressions are checked outside displays and accepted inside them" {
    const misplaced =
        \\def read(values, rest):
        \\    held = *values
        \\    print(f"{*values}")
        \\    for item in *values:
        \\        pass
        \\    other = yield *values
        \\    yield *values
        \\    *values
        \\    held += *values
        \\    total: int = *values
        \\    held = *values + rest
        \\    held = *values.field
        \\    return *values
        \\
    ;

    try rows_expect(misplaced, .py314, &.{
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values" },
        .{ .kind = .starred_misplaced, .text = "*values + rest" },
        .{ .kind = .starred_misplaced, .text = "*values.field" },
        .{ .kind = .starred_misplaced, .text = "*values" },
    });

    const grammar_refused =
        \\held = *values < rest
        \\held = *not values
        \\held = *lambda: values
        \\held = *values or rest
        \\held = *values if rest else other
        \\def read(values):
        \\    yield from *values
        \\
    ;

    try kinds_expect(grammar_refused, .py314, &.{});

    const allowed =
        \\class Holder(*bases):
        \\    pass
        \\
        \\
        \\def read(values, *args: *Shape):
        \\    held = *values, *values
        \\    print(*values)
        \\    items = [*values]
        \\    group = {*values}
        \\    entry = values[*values]
        \\    for item in *values, *values:
        \\        pass
        \\    print(f"{*values,}")
        \\    yield *values, *values
        \\    return *values, values
        \\
    ;

    try kinds_expect(allowed, .py314, &.{});
}

test "assignments, definitions, patterns, and attributes reject binding __debug__" {
    const bindings =
        \\__debug__ = 1
        \\__debug__ += 1
        \\__debug__: int
        \\(__debug__ := 1)
        \\del __debug__
        \\for __debug__ in values:
        \\    pass
        \\with manager as __debug__:
        \\    pass
        \\held, [__debug__] = values
        \\import __debug__
        \\import module as __debug__
        \\from module import __debug__
        \\
    ;

    try rows_expect(bindings, .py314, &.{
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_deleted, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "module as __debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
    });

    const definitions =
        \\def __debug__():
        \\    pass
        \\class __debug__:
        \\    pass
        \\def read(__debug__, *, other):
        \\    pass
        \\read(__debug__=1)
        \\class Holder(__debug__=1):
        \\    pass
        \\held = lambda __debug__: 0
        \\def read[__debug__](): pass
        \\type __debug__ = int
        \\try:
        \\    pass
        \\except ValueError as __debug__:
        \\    pass
        \\
    ;

    try rows_expect(definitions, .py314, &.{
        .{ .kind = .debug_assigned, .text = "def __debug__():\n    pass" },
        .{ .kind = .debug_assigned, .text = "class __debug__:\n    pass" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__=1" },
        .{ .kind = .debug_assigned, .text = "__debug__=1" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "__debug__" },
        .{ .kind = .debug_assigned, .text = "except ValueError as __debug__:\n    pass" },
    });

    const patterns =
        \\match value:
        \\    case [*__debug__]:
        \\        pass
        \\    case Holder(__debug__=1):
        \\        pass
        \\    case 1 as __debug__:
        \\        pass
        \\held.__debug__ = 1
        \\del held.__debug__
        \\held.__debug__ += 1
        \\
    ;

    try rows_expect(patterns, .py314, &.{
        .{ .kind = .debug_assigned, .text = "*__debug__" },
        .{ .kind = .debug_assigned, .text = "1" },
        .{ .kind = .debug_assigned, .text = "1 as __debug__" },
        .{ .kind = .debug_assigned, .text = "held.__debug__" },
        .{ .kind = .debug_deleted, .text = "held.__debug__" },
        .{ .kind = .debug_assigned, .text = "held.__debug__" },
    });

    const reads =
        \\global __debug__
        \\print(__debug__, held.__debug__)
        \\import module.__debug__
        \\from __debug__ import name
        \\import __debug__ as name
        \\__debug__[0] = 1
        \\__debug__.field = 1
        \\read(**{"__debug__": 1})
        \\
    ;

    try kinds_expect(reads, .py314, &.{});
}

test "repeated call keywords and differing or deeply nested or-pattern alternatives" {
    const keywords =
        \\read(key=1, key=2)
        \\class Holder(key=1, key=2):
        \\    pass
        \\read(key=1, other=2, key=3, key=4)
        \\read(key=1, **rest, key=2)
        \\read(**first, **first)
        \\read(key=1)(key=2)
        \\
    ;

    try rows_expect(keywords, .py314, &.{
        .{ .kind = .keyword_repeated, .text = "key=2" },
        .{ .kind = .keyword_repeated, .text = "key=2" },
        .{ .kind = .keyword_repeated, .text = "key=3" },
        .{ .kind = .keyword_repeated, .text = "key=4" },
        .{ .kind = .keyword_repeated, .text = "key=2" },
    });

    const alternatives =
        \\match value:
        \\    case 1 | held:
        \\        pass
        \\match value:
        \\    case [first] | [second]:
        \\        pass
        \\match value:
        \\    case (1 as first) | (2 as second):
        \\        pass
        \\match value:
        \\    case (first, second) | (second, first):
        \\        pass
        \\match value:
        \\    case {1: held} | {2: held}:
        \\        pass
        \\
    ;

    try rows_expect(alternatives, .py314, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "1 | held" },
        .{ .kind = .pattern_alternatives_differ, .text = "[first] | [second]" },
        .{ .kind = .pattern_alternatives_differ, .text = "(1 as first) | (2 as second)" },
    });

    var storage: [nest_source_bytes_max]u8 = undefined;
    var source: ArrayType(u8) = .init_storage(&storage);

    source.push_slice("match value:\n    case ");

    for (0..100) |_| source.push_slice("(1 | ");

    source.push_slice("held");

    for (0..100) |_| source.push_slice(")");

    source.push_slice(":\n        pass\nmatch value:\n    case ");

    for (0..100) |_| source.push_slice("(1 | ");

    source.push_slice("(_ | 1)");

    for (0..100) |_| source.push_slice(")");

    source.push_slice(":\n        pass\n");

    try rows_expect(source.const_slice(), .py314, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "1 | held" },
        .{ .kind = .irrefutable_case_not_last, .text = "_" },
    });
}

test "repeated pattern names, stars, attributes, keys, and octal byte keys" {
    const names =
        \\match value:
        \\    case [held, held]:
        \\        pass
        \\match value:
        \\    case held as held:
        \\        pass
        \\match value:
        \\    case [held, other as held]:
        \\        pass
        \\match value:
        \\    case {1: held, **held}:
        \\        pass
        \\match value:
        \\    case Point(held, axis=held):
        \\        pass
        \\match value:
        \\    case [held, (other | other)] if other:
        \\        pass
        \\
    ;

    try rows_expect(names, .py314, &.{
        .{ .kind = .pattern_name_repeated, .text = "held" },
        .{ .kind = .pattern_name_repeated, .text = "held as held" },
        .{ .kind = .pattern_name_repeated, .text = "other as held" },
        .{ .kind = .pattern_name_repeated, .text = "{1: held, **held}" },
        .{ .kind = .pattern_name_repeated, .text = "held" },
        .{ .kind = .irrefutable_capture_not_last, .text = "other" },
    });

    const repeats =
        \\match value:
        \\    case [first, *middle, *rest]:
        \\        pass
        \\    case [*_, *_]:
        \\        pass
        \\    case Point(axis=1, axis=2):
        \\        pass
        \\    case {1: _, 1.0: _, True: _, "key": _, 'key': _, b"key": _}:
        \\        pass
        \\    case {None: _, None: _, -0: _, 0: _, 1+2j: _, 1+2j: _, 0x10: _, 1_6: _}:
        \\        pass
        \\    case {1: _, 2: _, "key": _, b"key": _, False: _, None: _, -1e400: _, 1e400: _}:
        \\        pass
        \\    case {Color.RED: _, Color.RED: _}:
        \\        pass
        \\    case {0X10: _, 16: _, 0B1: _, 1: _, 1E2: _, 100: _, 1J: _, 1j: _}:
        \\        pass
        \\
    ;
    const map_a = "{1: _, 1.0: _, True: _, \"key\": _, 'key': _, b\"key\": _}";
    const map_b = "{None: _, None: _, -0: _, 0: _, 1+2j: _, 1+2j: _, 0x10: _, 1_6: _}";
    const map_c = "{0X10: _, 16: _, 0B1: _, 1: _, 1E2: _, 100: _, 1J: _, 1j: _}";

    try rows_expect(repeats, .py314, &.{
        .{ .kind = .pattern_star_multiple, .text = "[first, *middle, *rest]" },
        .{ .kind = .pattern_star_multiple, .text = "[*_, *_]" },
        .{ .kind = .pattern_attribute_repeated, .text = "2" },
        .{ .kind = .pattern_key_repeated, .text = map_a },
        .{ .kind = .pattern_key_repeated, .text = map_a },
        .{ .kind = .pattern_key_repeated, .text = map_a },
        .{ .kind = .pattern_key_repeated, .text = map_b },
        .{ .kind = .pattern_key_repeated, .text = map_b },
        .{ .kind = .pattern_key_repeated, .text = map_b },
        .{ .kind = .pattern_key_repeated, .text = map_b },
        .{ .kind = .pattern_key_repeated, .text = map_c },
        .{ .kind = .pattern_key_repeated, .text = map_c },
        .{ .kind = .pattern_key_repeated, .text = map_c },
        .{ .kind = .pattern_key_repeated, .text = map_c },
    });

    const octal_bytes =
        \\match value:
        \\    case {b'\777': _, b'\377': _}:
        \\        pass
        \\    case {b'\400': _, b'\0': _}:
        \\        pass
        \\    case {b'\477': _, b'?': _}:
        \\        pass
        \\    case {'\777': _, '\377': _}:
        \\        pass
        \\    case {'\777': _, '\u01ff': _}:
        \\        pass
        \\
    ;

    try rows_expect(octal_bytes, .py314, &.{
        .{ .kind = .pattern_key_repeated, .text = "{b'\\777': _, b'\\377': _}" },
        .{ .kind = .pattern_key_repeated, .text = "{b'\\400': _, b'\\0': _}" },
        .{ .kind = .pattern_key_repeated, .text = "{b'\\477': _, b'?': _}" },
        .{ .kind = .pattern_key_repeated, .text = "{'\\777': _, '\\u01ff': _}" },
    });
}

test "numeric and complex pattern keys compare by exact value and reject float overflow" {
    const numbers =
        \\match value:
        \\    case {9007199254740992: _, 9007199254740992.0: _}:
        \\        pass
        \\    case {9007199254740993: _, 9007199254740992.0: _}:
        \\        pass
        \\    case {9007199254740993.0: _, 9007199254740992: _}:
        \\        pass
        \\    case {9007199254740993 + 0j: _, 9007199254740993: _}:
        \\        pass
        \\    case {9007199254740993 + 0j: _, 9007199254740992: _}:
        \\        pass
        \\    case {-9007199254740993 - 0j: _, -9007199254740992: _}:
        \\        pass
        \\    case {-0x0: _, 0: _, -0.0: _, 0j: _, 1e-400: _}:
        \\        pass
        \\    case {1e400: _, 1e401: _, -1e400: _, 1e400 + 0j: _}:
        \\        pass
        \\    case {
        \\        10000000000000000000000000000000000000000: _,
        \\        1_0000000000000000000000000000000000000000: _,
        \\        0x1d6329f1c35ca4bfabb9f5610000000000: _,
        \\        1e40: _,
        \\    }:
        \\        pass
        \\    case {
        \\        0x1_0000_0000_0000_0000_0000_0000_0000_0000_0000_0000_0000_0000_00: _,
        \\        1606938044258990275541962092341162602522202993782792835301376: _,
        \\        1606938044258990275541962092341162602522202993782792835301376.0: _,
        \\        0o4000000000000000000000000000000000000000000000000000000000000000000: _,
        \\    }:
        \\        pass
        \\    case {0b_1: _, 0x_1: _, 0o_1: _, 1.0: _, True: _, 1 + 0j: _}:
        \\        pass
        \\
    ;
    const repeated: [20]CheckKind = @splat(.pattern_key_repeated);

    try kinds_expect(numbers, .py314, &repeated);

    const zeros_fraction: [200]u8 = @splat('0');
    const zeros_integer: [150]u8 = @splat('0');
    const fraction = "1." ++ zeros_fraction ++ "1";
    const integer = "1" ++ zeros_integer;
    const spaced = "1_" ++ zeros_integer;

    const long_numbers = "match value:\n" ++
        "    case {" ++ fraction ++ ": _, 1: _}:\n" ++
        "        pass\n" ++
        "    case {" ++ integer ++ ": _, " ++ spaced ++ ": _}:\n" ++
        "        pass\n";

    try rows_expect(long_numbers, .py314, &.{
        .{ .kind = .pattern_key_repeated, .text = "{" ++ fraction ++ ": _, 1: _}" },
        .{ .kind = .pattern_key_repeated, .text = "{" ++ integer ++ ": _, " ++ spaced ++ ": _}" },
    });

    const zeros_power: [256]u8 = @splat('0');
    const zeros_rounded: [242]u8 = @splat('0');
    const effs_rounded: [242]u8 = @splat('f');
    const power = "0x1" ++ zeros_power;
    const rounded_up = "0xfffffffffffffc" ++ zeros_rounded;
    const rounded_down = "0xfffffffffffffb" ++ effs_rounded;

    const overflow = "match value:\n" ++
        "    case {" ++ power ++ " + 1j: _}:\n" ++
        "        pass\n" ++
        "    case {" ++ rounded_up ++ " - 1j: _}:\n" ++
        "        pass\n" ++
        "    case {" ++ rounded_down ++ " + 1j: _, -" ++ power ++ " + 1j: _}:\n" ++
        "        pass\n" ++
        "    case " ++ power ++ " + 1j:\n" ++
        "        pass\n" ++
        "    case [" ++ power ++ " + 1j, 1e400 + 1j]:\n" ++
        "        pass\n" ++
        "    case {1e400 + 1j: _}:\n" ++
        "        pass\n";

    try rows_expect(overflow, .py314, &.{
        .{ .kind = .pattern_key_invalid, .text = "{" ++ power ++ " + 1j: _}" },
        .{ .kind = .pattern_key_invalid, .text = "{" ++ rounded_up ++ " - 1j: _}" },
        .{
            .kind = .pattern_key_invalid,
            .text = "{" ++ rounded_down ++ " + 1j: _, -" ++ power ++ " + 1j: _}",
        },
        .{ .kind = .pattern_value_invalid, .text = power ++ " + 1j" },
        .{ .kind = .pattern_value_invalid, .text = power ++ " + 1j" },
    });
}

test "integer digit limits and decoded string pattern keys" {
    const zeros: [4300]u8 = @splat('0');
    const past = "1" ++ zeros;
    const spaced = "1_" ++ zeros;

    const rejected = [_][]const u8{
        "held = " ++ past ++ "\n",
        "read(key=-" ++ past ++ ")\n",
        "def read(value=" ++ past ++ "):\n    pass\n",
        "held = f\"{1:{" ++ past ++ "}}\"\n",
        "match held:\n    case " ++ past ++ ":\n        pass\n",
        "match held:\n    case -" ++ past ++ ":\n        pass\n",
        "match held:\n    case " ++ past ++ " + 1j:\n        pass\n",
        "match held:\n    case {" ++ past ++ ": _}:\n        pass\n",
    };

    for (rejected) |source| {
        try rows_expect(source, .py314, &.{
            .{ .kind = .integer_digits_exceeded, .text = past },
        });
    }

    try rows_expect("held = " ++ spaced ++ "\n", .py314, &.{
        .{ .kind = .integer_digits_exceeded, .text = spaced },
    });

    const accepted = [_][]const u8{
        "held = " ++ past[0..4300] ++ "\n",
        "held = " ++ spaced[0..4301] ++ "\n",
        "held = 0" ++ zeros ++ "\n",
        "held = 0x1" ++ zeros ++ "\n",
        "held = 0o1" ++ zeros ++ "\n",
        "held = 0b1" ++ zeros ++ "\n",
        "held = " ++ past ++ ".0\n",
        "held = " ++ past ++ "e1\n",
        "held = " ++ past ++ "j\n",
        "held: \"" ++ past ++ "\" = 1\n",
    };

    for (accepted) |source| try kinds_expect(source, .py314, &.{});

    const long_a: [1100]u8 = @splat('a');
    const slashes: [200]u8 = @splat('\\');
    const doubled: [400]u8 = @splat('\\');
    const escaped = "\"" ++ long_a ++ "\\x41\"";
    const plain = "\"" ++ long_a ++ "A\"";
    const escaped_bytes = "b\"" ++ long_a ++ "\\x41\"";
    const plain_bytes = "b\"" ++ long_a ++ "A\"";
    const joined = "\"" ++ long_a ++ "\" \"bbb\"";
    const joined_plain = "\"" ++ long_a ++ "bbb\"";

    const long_strings = "match value:\n" ++
        "    case {" ++ escaped ++ ": _, " ++ plain ++ ": _, \"" ++ long_a ++ "\": _}:\n" ++
        "        pass\n" ++
        "    case {" ++ joined ++ ": _, " ++ joined_plain ++ ": _}:\n" ++
        "        pass\n" ++
        "    case {" ++ escaped_bytes ++ ": _, " ++ plain_bytes ++ ": _, " ++ plain ++ ": _}:\n" ++
        "        pass\n" ++
        "    case {r\"" ++ slashes ++ "\": _, \"" ++ doubled ++ "\": _}:\n" ++
        "        pass\n" ++
        "    case {'''a'b\\x41''': _, \"a'bA\": _, \"ab\\\nc\": _, \"abc\": _}:\n" ++
        "        pass\n" ++
        "    case {\"\\q\": _, \"\\\\q\": _, u'\\101bc': _}:\n" ++
        "        pass\n";

    const repeated_seven: [7]CheckKind = @splat(.pattern_key_repeated);

    try kinds_expect(long_strings, .py314, &repeated_seven);

    const ideograph = "\"\\N{CJK UNIFIED IDEOGRAPH-4E00}\"";
    const ligature = "\\N{ARABIC LIGATURE UIGHUR KIRGHIZ YEH WITH HAMZA ABOVE WITH ALEF " ++
        "MAKSURA ISOLATED FORM}";

    const long_b: [120]u8 = @splat('a');
    const named_long = "\"" ++ long_b ++ ligature ++ long_b ++ ligature ++ "\"";
    const plain_long = "\"" ++ long_b ++ "\u{fbf9}" ++ long_b ++ "\u{fbf9}\"";
    const broken_long = "'''" ++ long_b ++ "aaaaaaa\r\nb'''";
    const fed_long = "\"" ++ long_b ++ "aaaaaaa\\nb\"";

    const escaped_strings = "match value:\n" ++
        "    case {\"\\N{LATIN SMALL LETTER A}\": _, \"a\": _}:\n" ++
        "        pass\n" ++
        "    case {" ++ ideograph ++ ": _, \"\\u4e00\": _, \"\\N{BEL}\": _, \"\\a\": _}:\n" ++
        "        pass\n" ++
        "    case {" ++ named_long ++ ": _, " ++ plain_long ++ ": _}:\n" ++
        "        pass\n" ++
        "    case {\"\\N{LATIN SMALL LETTER A}\": _, \"\\N{LATIN SMALL LETTER B}\": _}:\n" ++
        "        pass\n" ++
        "    case {\"\"\"a\r\nb\"\"\": _, \"a\\nb\": _, r'''a\rb''': _}:\n" ++
        "        pass\n" ++
        "    case {b\"\"\"a\r\nb\"\"\": _, b\"a\\nb\": _, b\"a\\r\\nb\": _}:\n" ++
        "        pass\n" ++
        "    case {" ++ broken_long ++ ": _, " ++ fed_long ++ ": _}:\n" ++
        "        pass\n";

    const repeated_eight: [8]CheckKind = @splat(.pattern_key_repeated);

    try kinds_expect(escaped_strings, .py314, &repeated_eight);
}

test "irrefutable pattern alternatives and expressions in annotation and type scopes" {
    const alternatives =
        \\match value:
        \\    case _ as held:
        \\        pass
        \\    case first as second:
        \\        pass
        \\    case _ if value:
        \\        pass
        \\    case 1:
        \\        pass
        \\match value:
        \\    case held | 1:
        \\        pass
        \\match value:
        \\    case _ | 1:
        \\        pass
        \\match value:
        \\    case (first | second) | 1:
        \\        pass
        \\match value:
        \\    case 1 | _ as held:
        \\        pass
        \\
    ;

    try rows_expect(alternatives, .py314, &.{
        .{ .kind = .irrefutable_case_not_last, .text = "_" },
        .{ .kind = .irrefutable_capture_not_last, .text = "first" },
        .{ .kind = .irrefutable_capture_not_last, .text = "held" },
        .{ .kind = .pattern_alternatives_differ, .text = "held | 1" },
        .{ .kind = .irrefutable_case_not_last, .text = "_" },
        .{ .kind = .irrefutable_capture_not_last, .text = "first" },
        .{ .kind = .irrefutable_capture_not_last, .text = "second" },
        .{ .kind = .pattern_alternatives_differ, .text = "first | second" },
        .{ .kind = .pattern_alternatives_differ, .text = "(first | second) | 1" },
    });

    const annotation: ScopeUse = .{ .expression = .yield_expression, .scope = .annotation };
    const named: ScopeUse = .{ .expression = .named_expression, .scope = .annotation };
    const awaited: ScopeUse = .{ .expression = .await_expression, .scope = .annotation };
    const annotation_source =
        \\def read(value: (yield)) -> (yield):
        \\    held: (yield) = 1
        \\held: (other := 1)
        \\class Holder:
        \\    held: (other := 1)
        \\async def read():
        \\    held.field: (await other) = 1
        \\
    ;

    try rows_expect(annotation_source, .py314, &.{
        .{ .kind = .{ .expression_in_type_scope = annotation }, .text = "yield" },
        .{ .kind = .{ .expression_in_type_scope = annotation }, .text = "yield" },
        .{ .kind = .{ .expression_in_type_scope = annotation }, .text = "yield" },
        .{ .kind = .{ .expression_in_type_scope = named }, .text = "other := 1" },
        .{ .kind = .{ .expression_in_type_scope = named }, .text = "other := 1" },
        .{ .kind = .{ .expression_in_type_scope = awaited }, .text = "await other" },
    });

    const bound: ScopeUse = .{ .expression = .yield_expression, .scope = .type_variable_bound };

    const constraint: ScopeUse = .{
        .expression = .yield_expression,
        .scope = .type_variable_constraint,
    };

    const default: ScopeUse = .{ .expression = .yield_expression, .scope = .type_variable_default };
    const named_bound: ScopeUse = .{
        .expression = .named_expression,
        .scope = .type_variable_bound,
    };

    const shape: ScopeUse = .{
        .expression = .yield_expression,
        .scope = .type_variable_tuple_default,
    };

    const parameters: ScopeUse = .{
        .expression = .yield_expression,
        .scope = .parameter_specification_default,
    };

    const alias: ScopeUse = .{ .expression = .yield_expression, .scope = .type_alias };
    const alias_awaited: ScopeUse = .{ .expression = .await_expression, .scope = .type_alias };
    const assigned: ScopeUse = .{ .expression = .named_expression, .scope = .type_alias };
    const base: ScopeUse = .{ .expression = .named_expression, .scope = .generic };
    const keyword: ScopeUse = .{ .expression = .yield_expression, .scope = .generic };
    const type_scope_source =
        \\def read[Held: (yield), Other: (int, (yield)), Third = (yield)](): pass
        \\def read[Held: (other := 1)](): pass
        \\def read[*Shape = (yield), **Params = (yield)](): pass
        \\def outer():
        \\    type Alias = (yield)
        \\async def outer():
        \\    type Alias = await other
        \\type Alias = (other := 1)
        \\class Holder[Held](Base[(other := 1)], key=(yield)): pass
        \\
    ;

    try kinds_expect(type_scope_source, .py314, &.{
        .{ .expression_in_type_scope = bound },
        .{ .expression_in_type_scope = constraint },
        .{ .expression_in_type_scope = default },
        .{ .expression_in_type_scope = named_bound },
        .{ .expression_in_type_scope = shape },
        .{ .expression_in_type_scope = parameters },
        .{ .expression_in_type_scope = alias },
        .{ .expression_in_type_scope = alias_awaited },
        .{ .expression_in_type_scope = assigned },
        .{ .expression_in_type_scope = base },
        .{ .expression_in_type_scope = keyword },
    });

    const own_scope =
        \\held: int = (other := 1)
        \\def read[Held](value=(other := 1)): pass
        \\def read(value: lambda: (yield)): pass
        \\def read(value: [(other := 1) for item in items]): pass
        \\def outer():
        \\    @(yield)
        \\    def read[Held](value: Held = (yield)): pass
        \\
    ;

    try kinds_expect(own_scope, .py314, &.{});
}

test "async comprehensions, awaits in list comprehensions, and generator expressions" {
    const async_clauses =
        \\held = [item async for item in items]
        \\def read(items):
        \\    return {item: 1 async for item in items}
        \\async def outer(items):
        \\    def read():
        \\        return [item async for item in items]
        \\    return lambda: [item async for item in items]
        \\def read(items, groups):
        \\    return [[item async for item in items] for group in groups]
        \\class Holder:
        \\    held = {item async for item in items}
        \\
    ;

    try rows_expect(async_clauses, .py314, &.{
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[item async for item in items]",
        },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "{item: 1 async for item in items}",
        },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[item async for item in items]",
        },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[item async for item in items]",
        },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[[item async for item in items] for group in groups]",
        },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "{item async for item in items}",
        },
    });

    const awaited_list =
        \\def read(items):
        \\    return [await item for item in items]
        \\held = [await item for item in items]
        \\def read(items):
        \\    return [item for item in await items]
        \\async def outer(items):
        \\    return lambda: {await item for item in items}
        \\
    ;

    try rows_expect(awaited_list, .py314, &.{
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[await item for item in items]",
        },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[await item for item in items]",
        },
        .{ .kind = .await_outside_function, .text = "await item" },
        .{ .kind = .await_outside_async, .text = "await items" },
        .{
            .kind = .async_comprehension_outside_async,
            .text = "{await item for item in items}",
        },
    });

    const generators =
        \\def read(items):
        \\    return (await item for item in items)
        \\held = (await item for item in items)
        \\def read(items, groups):
        \\    return ([item async for item in items] for group in groups)
        \\def read(items, groups):
        \\    return [(item async for item in items) for group in groups]
        \\async def read(items):
        \\    return [item async for item in items if await item]
        \\held = (item async for item in items)
        \\
    ;

    try kinds_expect(generators, .py314, &.{});
}

test "yield in comprehensions, async generators, and loop or except-star exits" {
    const comp_yields =
        \\def read(items):
        \\    held = [(yield) for item in items]
        \\    held = [item for item in items if (yield)]
        \\    held = (item for item in items if (yield))
        \\    held = {item: (yield) for item in items}
        \\    held = {(yield) for item in items}
        \\    held = [(yield from item) for item in items]
        \\    held = [item for item in (yield)]
        \\
    ;

    try rows_expect(comp_yields, .py314, &.{
        .{ .kind = .{ .yield_in_comprehension = .list }, .text = "yield" },
        .{ .kind = .{ .yield_in_comprehension = .list }, .text = "yield" },
        .{ .kind = .{ .yield_in_comprehension = .generator }, .text = "yield" },
        .{ .kind = .{ .yield_in_comprehension = .dictionary }, .text = "yield" },
        .{ .kind = .{ .yield_in_comprehension = .set }, .text = "yield" },
        .{ .kind = .{ .yield_in_comprehension = .list }, .text = "yield from item" },
    });

    const async_generator =
        \\async def read(items):
        \\    yield from items
        \\async def read():
        \\    return 1
        \\    yield 2
        \\async def read():
        \\    return
        \\    yield 2
        \\async def read():
        \\    lambda: (yield)
        \\    return 1
        \\async def read():
        \\    def inner():
        \\        yield
        \\    return 1
        \\def read():
        \\    return 1
        \\    yield 2
        \\
    ;

    try rows_expect(async_generator, .py314, &.{
        .{ .kind = .yield_from_in_async, .text = "yield from items" },
        .{ .kind = .return_value_in_async_generator, .text = "return 1" },
    });

    const loop_exits =
        \\break
        \\continue
        \\for item in items:
        \\    def read():
        \\        break
        \\    class Holder:
        \\        continue
        \\while held:
        \\    pass
        \\else:
        \\    break
        \\for item in items:
        \\    pass
        \\else:
        \\    continue
        \\
    ;

    try rows_expect(loop_exits, .py314, &.{
        .{ .kind = .break_outside_loop, .text = "break" },
        .{ .kind = .continue_outside_loop, .text = "continue" },
        .{ .kind = .break_outside_loop, .text = "break" },
        .{ .kind = .continue_outside_loop, .text = "continue" },
        .{ .kind = .break_outside_loop, .text = "break" },
        .{ .kind = .continue_outside_loop, .text = "continue" },
    });

    const except_star_exits =
        \\for item in items:
        \\    try:
        \\        pass
        \\    except* ValueError:
        \\        break
        \\    except* TypeError:
        \\        with manager:
        \\            continue
        \\def read(items):
        \\    try:
        \\        pass
        \\    except* ValueError:
        \\        for item in items:
        \\            return
        \\
    ;

    try rows_expect(except_star_exits, .py314, &.{
        .{ .kind = .except_star_exit, .text = "break" },
        .{ .kind = .except_star_exit, .text = "continue" },
        .{ .kind = .except_star_exit, .text = "return" },
    });

    const valid_exits =
        \\for item in items:
        \\    try:
        \\        break
        \\    except* ValueError:
        \\        for other in items:
        \\            break
        \\    else:
        \\        continue
        \\    while item:
        \\        if item:
        \\            break
        \\        else:
        \\            continue
        \\    else:
        \\        continue
        \\def read(items):
        \\    try:
        \\        pass
        \\    except* ValueError:
        \\        def inner():
        \\            return
        \\
    ;

    try kinds_expect(valid_exits, .py314, &.{});
}

test "star imports, unknown future features, and basic block nesting depth" {
    const star_imports =
        \\def read():
        \\    from module import *
        \\class Holder:
        \\    from . import *
        \\if held:
        \\    from module import *
        \\
    ;

    try rows_expect(star_imports, .py314, &.{
        .{ .kind = .import_star_not_module, .text = "*" },
        .{ .kind = .import_star_not_module, .text = "*" },
    });

    const future_features =
        \\from __future__ import annotations, nonsense
        \\from __future__ import *
        \\from __future__ import braces
        \\from __future__ import generator_stop as stop, barry_as_FLUFL
        \\held = 1
        \\from __future__ import unknown
        \\
    ;

    try rows_expect(future_features, .py314, &.{
        .{ .kind = .future_feature_undefined, .text = "nonsense" },
        .{ .kind = .future_feature_undefined, .text = "*" },
        .{ .kind = .future_braces, .text = "braces" },
        .{ .kind = .future_import_late, .text = "from __future__ import unknown" },
    });

    var storage: [nest_source_bytes_max]u8 = undefined;
    var source: ArrayType(u8) = .init_storage(&storage);

    nest_into(&source, &.{
        .count = 21,
        .head = "for item in items:",
        .header = "",
        .tail = "pass",
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();

    nest_into(&source, &.{
        .count = 22,
        .head = "for item in items:",
        .header = "",
        .tail = "pass",
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();
    nest_into(&source, &.{ .count = 22, .head = "while held:", .header = "", .tail = "pass" });
    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();
    nest_into(&source, &.{
        .count = 21,
        .head = "for item in items:",
        .header = "def read():\n",
        .tail = "pass",
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    nest_into(&source, &.{
        .count = 21,
        .head = "for item in items:",
        .header = "def read():\n",
        .tail = "yield",
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = "pass",
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    nest_into(&source, &.{
        .count = 21,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = "pass",
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});
}

test "block nesting counts and spans for handlers, finally, with items, generators, and async" {
    const defined = "def read():\n    for other in items:\n        pass";
    const finalized = "try:\n    pass\nfinally:\n    pass";
    const handled = "try:\n    pass\nexcept ValueError:\n    pass";
    var storage: [nest_source_bytes_max]u8 = undefined;
    var source: ArrayType(u8) = .init_storage(&storage);

    nest_into(&source, &.{
        .count = 11,
        .head = "try:\n    pass\nexcept Exception as error:",
        .header = "",
        .tail = "pass",
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();

    nest_into(&source, &.{
        .count = 19,
        .head = "for item in items:",
        .header = "",
        .tail = handled,
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();

    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = handled,
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = finalized,
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    nest_into(&source, &.{
        .count = 21,
        .head = "for item in items:",
        .header = "",
        .tail = finalized,
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();
    nest_into(&source, &.{
        .count = 19,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = "[a async for a in b]",
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = "[a async for a in b]",
    });

    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = "(a async for a in b)",
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();

    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = defined,
    });

    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    managers_into(&source, &.{ .count = 21, .header = "def read():\n", .tail = "pass" });
    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    managers_into(&source, &.{ .count = 21, .header = "def read():\n", .tail = "yield" });
    try nesting_expect(&source, "manager");

    source.clear();
    managers_into(&source, &.{ .count = 20, .header = "def read():\n", .tail = "yield" });
    try kinds_expect(source.const_slice(), .py314, &.{});

    source.clear();
    managers_into(&source, &.{ .count = 22, .header = "", .tail = "pass" });
    try kinds_expect(source.const_slice(), .py314, &.{.blocks_nested_too_deep});

    const excepted = "try:\n    pass\nexcept ValueError:\n    pass";
    const finalized_except = "try:\n    pass\nexcept ValueError:\n    pass\nfinally:\n    pass";
    const managed = "async with first, second:\n    pass";
    const starred = "try:\n    pass\nexcept* ValueError:\n    pass";
    const unpacked = "held = [a async for a in b]";

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = "with first, second:\n    pass",
    });

    try nesting_expect(&source, "second");

    source.clear();
    nest_into(&source, &.{
        .count = 19,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = managed,
    });

    try nesting_expect(&source, "second");

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = excepted,
    });

    try nesting_expect(&source, "except");

    source.clear();
    nest_into(&source, &.{
        .count = 21,
        .head = "for item in items:",
        .header = "",
        .tail = excepted,
    });

    try nesting_expect(&source, "try");

    source.clear();
    nest_into(&source, &.{
        .count = 19,
        .head = "for item in items:",
        .header = "",
        .tail = finalized_except,
    });

    try nesting_expect(&source, "except");

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = finalized_except,
    });

    try nesting_expect(&source, "try");

    source.clear();

    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "",
        .tail = starred,
    });

    try nesting_expect(&source, "except");

    source.clear();
    nest_into(&source, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "async def read():\n",
        .tail = unpacked,
    });

    try nesting_expect(&source, "[a async for a in b]");

    source.clear();
    managers_into(&source, &.{ .count = 22, .header = "", .tail = "pass" });
    try nesting_expect(&source, "manager");
}

test "check kind messages, codes, and malformed async comprehension resilience" {
    const annotation: CheckKind = .{
        .expression_in_type_scope = .{ .expression = .yield_expression, .scope = .annotation },
    };

    const bound: CheckKind = .{
        .expression_in_type_scope = .{
            .expression = .named_expression,
            .scope = .type_variable_bound,
        },
    };

    const generic: CheckKind = .{
        .expression_in_type_scope = .{ .expression = .await_expression, .scope = .generic },
    };

    const dictionary: CheckKind = .{ .yield_in_comprehension = .dictionary };
    const generator: CheckKind = .{ .yield_in_comprehension = .generator };
    const constraints: CheckKind = .{ .type_parameter_bound = .type_variable_tuple_constraints };

    try std.testing.expectEqualStrings(
        "yield expression cannot be used within an annotation",
        annotation.message(),
    );

    try std.testing.expectEqualStrings(
        "named expression cannot be used within a TypeVar bound",
        bound.message(),
    );

    try std.testing.expectEqualStrings(
        "await expression cannot be used within the definition of a generic",
        generic.message(),
    );

    try std.testing.expectEqualStrings("'yield' inside dict comprehension", dictionary.message());
    try std.testing.expectEqualStrings("'yield' inside generator expression", generator.message());

    try std.testing.expectEqualStrings(
        "cannot use constraints with TypeVarTuple",
        constraints.message(),
    );

    const kinds = [_]CheckKind{
        .annotated_global,
        .annotated_nonlocal,
        .async_comprehension_outside_async,
        .await_outside_async,
        .await_outside_function,
        .blocks_nested_too_deep,
        .break_outside_loop,
        .continue_outside_loop,
        .debug_assigned,
        .debug_deleted,
        .docstring_surrogate,
        .duplicate_parameter,
        .except_not_last,
        .except_star_exit,
        .{ .expression_in_type_scope = .{ .expression = .await_expression, .scope = .generic } },
        .f_string_debug_nested,
        .f_string_unparenthesized_generator,
        .future_braces,
        .future_feature_undefined,
        .future_import_late,
        .global_after_use,
        .import_star_not_module,
        .integer_digits_exceeded,
        .irrefutable_capture_not_last,
        .irrefutable_case_not_last,
        .keyword_repeated,
        .lazy_future_import,
        .lazy_import_in_class,
        .lazy_import_in_function,
        .lazy_import_in_try,
        .lazy_import_star,
        .nonlocal_after_assign,
        .nonlocal_after_use,
        .nonlocal_and_global,
        .nonlocal_at_module,
        .nonlocal_type_parameter,
        .nonlocal_without_binding,
        .parameter_global,
        .parameter_nonlocal,
        .pattern_alternatives_differ,
        .pattern_attribute_repeated,
        .pattern_key_invalid,
        .pattern_key_repeated,
        .pattern_name_repeated,
        .pattern_star_multiple,
        .pattern_value_invalid,
        .return_outside_function,
        .return_value_in_async_generator,
        .starred_misplaced,
        .starred_multiple,
        .starred_target_alone,
        .target_assign_invalid,
        .target_delete_invalid,
        .{ .type_parameter_bound = .parameter_specification_bound },
        .type_parameter_duplicate,
        .type_parameter_order,
        .type_parameter_reserved,
        .type_parameters_empty,
        .{ .unsupported = .match_statement },
        .walrus_comprehension_in_class,
        .walrus_comprehension_in_generic,
        .walrus_comprehension_in_type_alias,
        .walrus_comprehension_in_type_bound,
        .walrus_in_comprehension_iterable,
        .walrus_rebinds_comprehension_variable,
        .yield_from_in_async,
        .{ .yield_in_comprehension = .set },
        .yield_outside_function,
    };

    for (kinds) |kind| {
        try std.testing.expect(kind.code().len > 0);
        try std.testing.expect(kind.message().len > 0);
    }

    const gpa = std.testing.allocator;
    const sources = [_][]const u8{
        "rows[async for row in source]\n",
        "f()[async for x in y]\n",
        "a[b, async for x in y]\n",
        "(async for for \n",
    };

    var fixture: Fixture = undefined;

    try fixture.init(gpa, error_count_max_default);
    defer fixture.deinit();

    for (sources) |source| {
        _ = try fixture.completion_of(source, .py314);
        try std.testing.expect(fixture.tree.diagnostic_slice().len > 0);
    }
}

test "annotations check starred subscripts, debug fields, evaluation version, and type scopes" {
    const rejected = [_][]const u8{
        "a[*b]: int\n",
        "a[b, *c]: int\n",
        "(a[*b]): int\n",
        "((a[*b])): int\n",
        "a[(*b,)]: int\n",
        "a[((*b,), 1)]: int\n",
        "a[b][*c]: int\n",
        "def f():\n    a[*b]: int\n",
    };

    for (rejected) |source| try kinds_expect(source, .py314, &.{.starred_misplaced});

    const accepted = [_][]const u8{
        "a[*b]: int = 1\n",
        "a[*b] = 1\n",
        "del a[*b]\n",
        "a[*b].c: int\n",
        "a[*b][c]: int\n",
        "a[[*b]]: int\n",
        "a[{*b}]: int\n",
        "a[f(*b)]: int\n",
    };

    for (accepted) |source| try kinds_expect(source, .py314, &.{});

    const debug_fields = [_][]const u8{
        "f\"{*x=}\"\n",
        "f\"{*x=:>3}\"\n",
        "t\"{*x=}\"\n",
    };

    for (debug_fields) |source| try kinds_expect(source, .py314, &.{.starred_misplaced});

    try kinds_expect("f\"{*x, y=}\"\n", .py314, &.{});
    try kinds_expect("f\"{(*x,)=}\"\n", .py314, &.{});
    try kinds_expect("(__debug__): int\n", .py314, &.{});
    try kinds_expect("((__debug__)): int\n", .py314, &.{});
    try kinds_expect("__debug__: int\n", .py314, &.{.debug_assigned});
    try kinds_expect("(__debug__): int = 1\n", .py314, &.{.debug_assigned});
    try kinds_expect("(a.__debug__): int\n", .py314, &.{.debug_assigned});
    try kinds_expect("x: a = 1\nglobal a\n", .py313, &.{.global_after_use});
    try kinds_expect("x: a = 1\nglobal a\n", .py314, &.{});
    try kinds_expect("from __future__ import annotations\nx: a = 1\nglobal a\n", .py313, &.{});
    try kinds_expect("def f():\n    x: a = 1\n    global a\n", .py313, &.{.global_after_use});
    try kinds_expect("def f():\n    x: a = 1\n    global a\n", .py314, &.{});
    try kinds_expect("def f(b: a):\n    pass\nglobal a\n", .py313, &.{.global_after_use});
    try kinds_expect("def f(b: a):\n    pass\nglobal a\n", .py314, &.{});
    try kinds_expect("def f():\n    x: f'{*a}'\n", .py311, &.{.starred_misplaced});
    try kinds_expect("def f():\n    x: f'{*a}'\n", .py312, &.{});
    try kinds_expect("def f():\n    x: [b for *c in d]\n", .py312, &.{});
    try kinds_expect("def f():\n    x: g(a=1, a=2)\n", .py312, &.{});
    try kinds_expect("def f():\n    o.x: g(a=1, a=2)\n", .py312, &.{});
    try kinds_expect("x: g(a=1, a=2)\n", .py314, &.{.keyword_repeated});
    try kinds_expect("class C:\n    x: g(a=1, a=2)\n", .py314, &.{.keyword_repeated});

    const pre314_ok = [_][]const u8{
        "def f():\n    x: (yield) = 1\n",
        "def f(a: (b := 1)):\n    pass\n",
        "x: (b := 1)\n",
        "async def f():\n    def g(a: (await b)):\n        pass\n",
    };

    for (pre314_ok) |source| {
        try kinds_expect(source, .py310, &.{});
        try kinds_expect(source, .py313, &.{});
    }

    try kinds_expect(
        "def f():\n    x: (yield) = 1\n",
        .py314,
        &.{.{ .expression_in_type_scope = .{
            .expression = .yield_expression,
            .scope = .annotation,
        } }},
    );

    try kinds_expect(
        "from __future__ import annotations\ndef f():\n    x: (yield) = 1\n",
        .py313,
        &.{.{ .expression_in_type_scope = .{
            .expression = .yield_expression,
            .scope = .annotation,
        } }},
    );

    try kinds_expect(
        "def f[T](a: (b := 1)):\n    pass\n",
        .py313,
        &.{.{ .expression_in_type_scope = .{
            .expression = .named_expression,
            .scope = .generic,
        } }},
    );

    try kinds_expect(
        "def f[T](a: (b := 1)):\n    pass\n",
        .py314,
        &.{.{ .expression_in_type_scope = .{
            .expression = .named_expression,
            .scope = .annotation,
        } }},
    );
}

test "python 3.11 through 3.15 feature gates, comprehension walrus, and lazy imports" {
    try kinds_expect("a[*b]\n", .py310, &.{.{ .unsupported = .starred_subscript }});
    try kinds_expect("a[*b]\n", .py311, &.{});
    try kinds_expect("a[(*b,)]\n", .py310, &.{});
    try kinds_expect(
        "def f(*a: *b):\n    pass\n",
        .py310,
        &.{.{ .unsupported = .starred_annotation }},
    );
    try kinds_expect("def f(*a: *b):\n    pass\n", .py311, &.{});

    const nested_async = "async def f():\n    return [[x async for x in y] for y in z]\n";

    try kinds_expect(nested_async, .py310, &.{.async_comprehension_outside_async});
    try kinds_expect(nested_async, .py311, &.{});

    const pep701_check = [_][]const u8{
        "f\"{'\\n'}\"\n",
        "f\"\"\"{1 # comment\n}\"\"\"\n",
        "f\"{x!r }\"\n",
        "f\"{x:{y:{z}}}\"\n",
    };

    for (pep701_check) |source| {
        try kinds_expect(source, .py311, &.{.{ .unsupported = .f_string_syntax }});
        try kinds_expect(source, .py312, &.{});
    }

    const pep701_lex = [_][]const u8{
        "f\"{a[\"b\"]}\"\n",
        "f\"{1 # comment\n}\"\n",
        "f\"{1\n}\"\n",
    };

    for (pep701_lex) |source| {
        try syntax_rejected_before_312(source, .py311);
    }

    try kinds_expect("f\"{x for x in y}\"\n", .py310, &.{});
    try kinds_expect("f\"{x for x in y}\"\n", .py311, &.{});
    try kinds_expect("f\"{x for x in y}\"\n", .py312, &.{.f_string_unparenthesized_generator});
    try kinds_expect("f\"{(x for x in y)}\"\n", .py312, &.{});
    try kinds_expect("[i for i in a if [(j := 0) for k in b] for j in c]\n", .py314, &.{});
    try kinds_expect("[i for i in a if (j := f(i)) for x[lambda: j] in b]\n", .py314, &.{});
    try kinds_expect("[y for y[[(c := a) for _ in q]] in b]\n", .py314, &.{});

    const rebinds = [_][]const u8{
        "[i for i in a if (j := f(i)) for x[j] in b]\n",
        "[i for i in a if (j := f(i)) for j.x in b]\n",
        "[i for i in a if (j := f(i)) for j[0] in b]\n",
        "[y for y[(c := a)] in b]\n",
        "[i for i in a if (j := 0) for j in b]\n",
        "[i for i in a for j in c if [(j := 0) for k in b]]\n",
    };

    for (rebinds) |source| {
        try kinds_expect(source, .py314, &.{.walrus_rebinds_comprehension_variable});
    }

    try kinds_expect("lazy import json\n", .py314, &.{.{ .unsupported = .lazy_import }});
    try kinds_expect("lazy import json\n", .py315, &.{});
    try kinds_expect("lazy from a import b\n", .py314, &.{.{ .unsupported = .lazy_import }});
    try kinds_expect("lazy from a import b\n", .py315, &.{});
    try kinds_expect("if cond:\n    lazy import json\n", .py315, &.{});
    try kinds_expect("lazy from a import *\n", .py315, &.{.lazy_import_star});
    try kinds_expect("lazy from __future__ import annotations\n", .py315, &.{.lazy_future_import});
    try kinds_expect("def f():\n    lazy import json\n", .py315, &.{.lazy_import_in_function});
    try kinds_expect("class C:\n    lazy import json\n", .py315, &.{.lazy_import_in_class});
    try kinds_expect(
        "try:\n    lazy import json\nexcept Exception:\n    pass\n",
        .py315,
        &.{.lazy_import_in_try},
    );

    try kinds_expect(
        "try:\n    pass\nfinally:\n    lazy import json\n",
        .py315,
        &.{.lazy_import_in_try},
    );

    const unpacking = [_][]const u8{
        "[*row for row in rows]\n",
        "{*s for s in sets}\n",
        "{**d for d in maps}\n",
        "(*x for x in y)\n",
        "f(*x for x in y)\n",
    };

    for (unpacking) |source| {
        try kinds_expect(source, .py314, &.{.{ .unsupported = .comprehension_unpacking }});
        try kinds_expect(source, .py315, &.{});
    }

    const unary_plus = [_][]const u8{
        "match x:\n    case +1:\n        pass\n",
        "match x:\n    case +1.5:\n        pass\n",
        "match x:\n    case +1 + 2j:\n        pass\n",
        "match x:\n    case {+1: y}:\n        pass\n",
    };

    for (unary_plus) |source| {
        try kinds_expect(source, .py314, &.{.{ .unsupported = .pattern_unary_plus }});
        try kinds_expect(source, .py315, &.{});
    }

    try kinds_expect(
        "match x:\n    case {1: a, +1: b}:\n        pass\n",
        .py315,
        &.{.pattern_key_repeated},
    );
}

test "versioned f-strings, subscript stars, decorators, and starred tuples" {
    const nested_lex = [_][]const u8{
        "f\"{f\"{x}\"}\"\n",
        "f\"{f\"a\"}\"\n",
        "f\"{f\"{x}\":>10}\"\n",
    };

    for (nested_lex) |source| {
        try syntax_rejected_before_312(source, .py311);
    }

    try kinds_expect("f\"{f'a\\n'}\"\n", .py311, &.{.{ .unsupported = .f_string_syntax }});
    try kinds_expect("f\"{f'a\\n'}\"\n", .py312, &.{});

    try kinds_expect("f\"{x:{f'{y}'}}\"\n", .py311, &.{});
    try kinds_expect("f\"{x:{y:{z}}}\"\n", .py311, &.{.{ .unsupported = .f_string_syntax }});

    const starred_subscripts = [_][]const u8{
        "a[*b or c]: int\n",
        "a[*b in c]: int\n",
        "a[x, *b if c else d]: int\n",
        "a[*lambda: 1]: int\n",
    };

    for (starred_subscripts) |source| {
        try kinds_expect(source, .py314, &.{.starred_misplaced});
    }

    try kinds_expect("a[*b or c]: int = 1\n", .py314, &.{});

    const async_yield = [_][]const u8{
        "async def f():\n    x: (yield from y)\n",
        "async def f():\n    x: [(yield from y)]\n",
        "async def f():\n    (x): (yield from y)\n",
        "async def f():\n    x.z: (yield from y)\n",
    };

    for (async_yield) |source| {
        try kinds_expect(source, .py310, &.{});
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py314, &.{.{ .expression_in_type_scope = .{
            .expression = .yield_expression,
            .scope = .annotation,
        } }});
    }

    try kinds_expect(
        "async def f():\n    def g(x: (yield from y)):\n        pass\n",
        .py313,
        &.{.yield_from_in_async},
    );

    try kinds_expect("(__debug__): int\n", .py313, &.{.debug_assigned});
    try kinds_expect("(__debug__): int\n", .py314, &.{});
    try kinds_expect("__debug__: int\n", .py314, &.{.debug_assigned});

    const f_ok =
        "x = (f'a' f\"c{'k'}\")\n's' f'a{x}'\nf'a' f'''d{\ne}'''\n" ++
        "f'a{b}' 'c' f'''d{\ne}'''\nf\"a{f'b'}{c}\"\nf\"a{f'b'}{'c'}\"\nf'a' f'''b{'c'}'''\n";

    try kinds_expect(f_ok, .py38, &.{});
    try kinds_expect(f_ok, .py311, &.{});

    const f_bad_check =
        "'s' f'a{\"\\\\n\"}'\n's' f'a{\\\nb}'\n's' f'''a{b # c\n}'''\n's' f'a{b!r }'\n";
    const format_errors: [4]CheckKind = @splat(.{ .unsupported = .f_string_syntax });

    try kinds_expect(f_bad_check, .py38, &format_errors);
    try kinds_expect(f_bad_check, .py311, &format_errors);
    try kinds_expect(f_bad_check, .py312, &.{});

    const f_bad_lex = [_][]const u8{
        "'s' f'#{\nb}'\n",
        "'s' f'a{'b'}'\n",
        "'s' 't' f'a{\nb}'\n",
        "f'''a{b}''' 'c' f'd{\ne}'\n",
        "f\"a{f'b'}{\"c\"}\"\n",
        "'s' f'a{b:{c\n}}'\n",
    };

    for (f_bad_lex) |source| {
        try syntax_rejected_before_312(source, .py38);
        try syntax_rejected_before_312(source, .py311);
    }

    const py38_ok =
        "with (a, b): pass\nwith (a, b,): pass\nwith (a, b) as c: pass\n" ++
        "with (a) as c: pass\nwith (a, b), c: pass\n" ++
        "async def af():\n    async with (a, b): pass\n" ++
        "@a\n@a.b.c\n@ a . b\n@a()\n@a.b.c(d)\n@a(*b, **c)\n@a(b for b in c)\ndef f(): pass\n" ++
        "for x in (*a, *b): pass\nfor x in (*a,), b: pass\nfor *a, b in c: pass\nx += (*a, b)\n";

    try kinds_expect(py38_ok, .py38, &.{});

    const with_bad =
        "with (a as b): pass\nwith (a as b,): pass\nwith (a as b, c): pass\n" ++
        "with (a, b as c): pass\nwith ((a) as b): pass\n" ++
        "async def f():\n    async with (a as b): pass\n";
    const with_rows: [6]Row = @splat(.{
        .kind = .{ .unsupported = .parenthesized_with_items },
        .text = "as",
    });

    try rows_expect(with_bad, .py38, &with_rows);
    try kinds_expect(with_bad, .py39, &.{});

    const decorator_bad =
        "@a().b\n@a[0]\n@(a)\n@a()()\n@lambda f: f\n@a().b()\n@a if b else c\n@a.b().c\n" ++
        "@a(b)(c)\n@a + b\n@a.b[c]\n@x := y\ndef f(): pass\n" ++
        "@a().b\nclass C:\n    @a[0]\n    async def m(self): pass\n";
    const decorator_errors: [14]CheckKind = @splat(.{ .unsupported = .relaxed_decorator });
    const star_bad =
        "for x in *a, b: pass\nfor x in *a,: pass\nfor a in x, *y: pass\n" ++
        "for x in (a), *b: pass\nfor x in *a, *b: pass\n" ++
        "async def f():\n    async for x in *a, *b: pass\n" ++
        "x += *a, b\nx += *a,\nx += a, *b\nx -= *a, b\nx += (a), *b\n";
    const star_errors: [13]CheckKind = @splat(.{ .unsupported = .starred_unpacking });

    try kinds_expect(decorator_bad, .py38, &decorator_errors);
    try kinds_expect(decorator_bad, .py39, &.{});
    try kinds_expect(star_bad, .py38, &star_errors);
    try kinds_expect(star_bad, .py39, &.{});
}

test "class annotation scopes, debug deletion, relative future imports, and docstrings" {
    const class_lambdas =
        "class C:\n    type A[U] = (lambda: U)\n    type B = f(lambda: 1)\n" ++
        "    type E = (lambda: 1)()\n    type F[*Ts] = (lambda: Ts)\n" ++
        "    type G[**P] = (lambda: P)\n    type H[T: (lambda: 1)] = int\n" ++
        "    type I[T: (int, lambda: 1)] = int\n    def f[T: (lambda: 1)](self): pass\n" ++
        "    class D[T: (lambda: 1)]: pass\n    def g[T](self, a: (lambda: T)): pass\n" ++
        "    def h[T]() -> (lambda: T): pass\n    def k[T](*x: (lambda: T)): pass\n" ++
        "    def m[T](**x: (lambda: T)): pass\n    async def n[T](self, a: (lambda: T)): pass\n" ++
        "    class J[T](lambda: T): pass\n    class K[T](x=lambda: T): pass\n" ++
        "def o():\n    class C:\n        type A[U] = (lambda: U)\n";
    const lambda_errors: [17]CheckKind = @splat(.lambda_in_class_annotation_scope);
    const class_comps =
        "class C:\n    type A[U] = [x for x in U]\n    type B = {x for x in ()}\n" ++
        "    type E = {x: x for x in ()}\n    type F = (x for x in ())\n" ++
        "    class D[T: [x for x in ()]]: pass\n    class G[T](*[y for y in T]): pass\n";
    const comprehension_errors: [6]CheckKind = @splat(.comprehension_in_class_annotation_scope);
    const class_ok =
        "from __future__ import annotations\ntype M[U] = (lambda: U)\nclass C:\n" ++
        "    def f[T](x=lambda: 1): pass\n    @(lambda f: f)\n    def h[T](self): pass\n" ++
        "    def g(self):\n        type A[U] = (lambda: U)\n" ++
        "    def k[T](self, a: (lambda: T)): pass\n";

    try kinds_expect(class_lambdas, .py312, &lambda_errors);
    try kinds_expect(class_lambdas, .py313, &.{});
    try kinds_expect(class_comps, .py312, &comprehension_errors);
    try kinds_expect(class_comps, .py313, &.{});
    try kinds_expect(class_ok, .py312, &.{});

    const del_debug =
        "del __debug__\ndel (__debug__)\ndel [__debug__]\ndel __debug__, x\n" ++
        "def f():\n    del __debug__\nclass C:\n    del __debug__\n";
    const delete_errors: [6]CheckKind = @splat(.debug_deleted);

    try kinds_expect(del_debug, .py39, &.{});
    try kinds_expect(del_debug, .py310, &delete_errors);
    try kinds_expect("del x.__debug__\n", .py313, &.{});
    try kinds_expect("del x.__debug__\n", .py314, &.{.debug_deleted});
    try kinds_expect("x.__debug__ += 1\n", .py38, &.{.debug_assigned});
    try kinds_expect("x.__debug__ += 1\n", .py39, &.{});
    try kinds_expect("x.__debug__ += 1\n", .py313, &.{});
    try kinds_expect("x.__debug__ += 1\n", .py314, &.{.debug_assigned});
    try kinds_expect("import __debug__.x\n", .py38, &.{});
    try kinds_expect("import __debug__.x\n", .py39, &.{.debug_assigned});
    try kinds_expect("import __debug__\nimport __debug__.x as __debug__\n", .py38, &.{
        .debug_assigned,
        .debug_assigned,
    });
    try kinds_expect("x.__debug__ = 1\n__debug__ = 1\n", .py38, &.{
        .debug_assigned,
        .debug_assigned,
    });

    const relative_cases = [_]struct { []const u8, CheckKind }{
        .{ "from .__future__ import bogus\n", .future_feature_undefined },
        .{ "from ..__future__ import bogus\n", .future_feature_undefined },
        .{ "from .__future__ import braces\n", .future_braces },
        .{ "from .__future__ import *\n", .future_feature_undefined },
        .{ "x = 1\nfrom .__future__ import annotations\n", .future_import_late },
        .{ "def f():\n    from .__future__ import annotations\n", .future_import_late },
    };

    for (relative_cases) |case| {
        try kinds_expect(case[0], .py38, &.{case[1]});
        try kinds_expect(case[0], .py312, &.{case[1]});
        try kinds_expect(case[0], .py313, &.{});
    }

    const relative_chain = "from .__future__ import annotations\nfrom __future__ import division\n";
    const relative_ann = "from ...__future__ import annotations\nx: a = 1\nglobal a\n";

    try kinds_expect(relative_chain, .py312, &.{});
    try kinds_expect(relative_chain, .py313, &.{.future_import_late});
    try kinds_expect(relative_ann, .py312, &.{});
    try kinds_expect(relative_ann, .py313, &.{.global_after_use});
    try kinds_expect("from .__future__.sub import x\nfrom . import __future__\n", .py312, &.{});

    const docs_ok = [_][]const u8{
        "('doc')\n",
        "(('doc'))\n",
        "('a' 'b')\n",
        "(u'doc')\n",
        "(r'doc')\n",
        "(\n'doc'\n)\n",
        "('doc'\n 'x')\n",
        "('doc');",
    };

    var doc_buffer: [64]u8 = undefined;

    for (docs_ok) |prefix| {
        const source = try std.mem.print(
            &doc_buffer,
            "{s}from __future__ import annotations\n",
            .{prefix},
        );

        try kinds_expect(source, .py314, &.{});
    }

    for ([_][]const u8{ "(b'd')\n", "(f'd')\n", "(t'd')\n", "('d',)\n" }) |prefix| {
        const source = try std.mem.print(
            &doc_buffer,
            "{s}from __future__ import annotations\n",
            .{prefix},
        );

        try kinds_expect(source, .py314, &.{.future_import_late});
    }
}

test "try walk order, pre-3.12 comprehension targets, mangled names, and keyword constants" {
    const try_pre =
        "def f1():\n    try: pass\n    except E: global a\n    else: print(a)\n" ++
        "def f2():\n    try: pass\n    except E: global a\n    else: a = 1\n" ++
        "def f3():\n    try: pass\n    except E: global a\n    else:\n" ++
        "        for a in b: pass\n" ++
        "def f4():\n    try: pass\n    except E: global a\n    else: del a\n" ++
        "def f5():\n    try: pass\n    except* E: global a\n    else: print(a)\n" ++
        "def f6():\n    try: pass\n    except E: global a\n    else:\n" ++
        "        try: pass\n        except E2: print(a)\n";
    const try_post =
        "def f1():\n    try: pass\n    except E: print(a)\n    else: global a\n" ++
        "def f2():\n    try: pass\n    except E: a = 1\n    else: global a\n" ++
        "def f3():\n    try: pass\n    except E as a: pass\n    else: global a\n" ++
        "def f4():\n    try: pass\n    except* E: print(a)\n    else: global a\n";
    const nl_pre =
        "def o():\n    a = 1\n    def f():\n        try: pass\n" ++
        "        except E: nonlocal a\n        else: print(a)\n";
    const nl_post =
        "def o():\n    a = 1\n    def f():\n        try: pass\n" ++
        "        except E: a = 2\n        else: nonlocal a\n";
    const module_pre = "try: pass\nexcept E: global a\nelse: a: int\n";
    const module_post = "try: pass\nexcept E: a: int\nelse: global a\n";

    const function_annotation =
        "def f():\n    try: pass\n    except E: global a\n    else: a: int\n";

    const pre_errors: [6]CheckKind = @splat(.global_after_use);
    const post_errors: [4]CheckKind = @splat(.global_after_use);

    try kinds_expect(try_pre, .py312, &pre_errors);
    try kinds_expect(try_pre, .py313, &.{});
    try kinds_expect(try_post, .py312, &.{});
    try kinds_expect(try_post, .py313, &post_errors);
    try kinds_expect(nl_pre, .py312, &.{.nonlocal_after_use});
    try kinds_expect(nl_pre, .py313, &.{});
    try kinds_expect(nl_post, .py312, &.{});
    try kinds_expect(nl_post, .py313, &.{.nonlocal_after_assign});
    try kinds_expect(module_pre, .py312, &.{.annotated_global});
    try kinds_expect(module_pre, .py313, &.{});
    try kinds_expect(module_post, .py312, &.{});
    try kinds_expect(module_post, .py313, &.{.annotated_global});
    try kinds_expect(function_annotation, .py312, &.{ .global_after_use, .annotated_global });
    try kinds_expect(function_annotation, .py313, &.{.annotated_global});

    const comp_pre312 =
        "[(y := 1) for x[y] in z]\n[(x := 1) for x.y in z]\n[(x := 1) for x[y] in z]\n" ++
        "[(f := 1) for x[f()] in z]\n[(y := 1) for x in z for w[y] in v]\n" ++
        "[[(y := 1) for w in v] for x[y] in z]\n{(y := 1) for x[y] in z}\n" ++
        "{k: (y := 1) for x[y] in z}\n((y := 1) for x[y] in z)\n" ++
        "[(c := 1) for a, (*b, c[d+e::f(g)], h.i) in j]\n" ++
        "[(d := 1) for a, (*b, c[d+e::f(g)], h.i) in j]\n" ++
        "[(f := 1) for a, (*b, c[d+e::f(g)], h.i) in j]\n" ++
        "[(h := 1) for a, (*b, c[d+e::f(g)], h.i) in j]\n" ++
        "[(y := 1) for x[[w for w in y]] in z]\n[(y := 1) for x[lambda a=y: a] in z]\n";
    const comp_ok =
        "[(i := 1) for h.i in j]\n[(k := 1) for x[f(k=1)] in z]\n" ++
        "[(y := 1) for x[lambda: y] in z]\n[(y := 1) for x[[y for w in v]] in z]\n";
    const comprehension_errors: [15]CheckKind = @splat(.walrus_rebinds_comprehension_variable);

    try kinds_expect(comp_pre312, .py38, &comprehension_errors);
    try kinds_expect(comp_pre312, .py311, &comprehension_errors);
    try kinds_expect(comp_pre312, .py312, &.{});
    try kinds_expect(comp_ok, .py311, &.{});

    const duplicate_mangled =
        "class Foo:\n    def f(self, __a, _Foo__a): pass\n" ++
        "    def g(self, _Foo__a, *, __a): pass\n    h = lambda __a, _Foo__a: 0\n" ++
        "    class Bar(lambda __a, _Foo__a: 0): pass\n" ++
        "class _Foo:\n    def f(self, __a, _Foo__a): pass\n";
    const duplicate_errors: [5]CheckKind = @splat(.duplicate_parameter);
    const mangling_ok =
        "class ___:\n    def f(self, __a, ___a): pass\nclass Foo:\n" ++
        "    class ___:\n        def f(self, __a, _Foo__a): pass\n" ++
        "    def f(self, __a__, _Foo__a__): pass\n    f(__a=1, _Foo__a=2)\n" ++
        "    class Bar[__T, _Foo__T](lambda __a, _Foo__a: 0): pass\nclass ___[__T, ___T]: pass\n";
    const duplicate_types =
        "class Foo:\n    def f[__T, _Foo__T](self): pass\n    type X[__T, _Foo__T] = int\n" ++
        "class Foo[__T, _Foo__T]: pass\nclass _Foo[__T, _Foo__T]: pass\n";
    const type_errors: [4]CheckKind = @splat(.type_parameter_duplicate);
    const walrus_mangled =
        "class Foo:\n    def m(self):\n        [(_Foo__x := 2) for __x in range(2)]\n" ++
        "        [i for i in a if (__x := 1) for _Foo__x in b]\n";
    const walrus_311 =
        "class Foo:\n    def m(self):\n        [(__x := 2) for _Foo__x in range(2)]\n" ++
        "        [(__x := 2) for __x in range(2)]\n";
    const walrus_global =
        "class Foo:\n    def m(self):\n        global __x1\n" ++
        "        [(__x1 := 2) for a in [3]]\n        [(_Foo__x1 := 2) for a in [3]]\n";
    const esc =
        "match value:\n    case {\"\\N{TANGUT IDEOGRAPH-17000}\": _, \"\\U00017000\": _}: pass\n";
    const rebind_pair: [2]CheckKind = @splat(.walrus_rebinds_comprehension_variable);

    try kinds_expect(duplicate_mangled, .py38, &duplicate_errors);
    try kinds_expect(mangling_ok, .py314, &.{});
    try kinds_expect(duplicate_types, .py312, &type_errors);
    try kinds_expect(walrus_mangled, .py38, &rebind_pair);
    try kinds_expect(walrus_311, .py310, &.{});
    try kinds_expect(walrus_311, .py311, &rebind_pair);
    try kinds_expect(walrus_global, .py38, &.{.nonlocal_without_binding});
    try kinds_expect(walrus_global, .py310, &.{.nonlocal_without_binding});
    try kinds_expect(walrus_global, .py311, &.{});
    try kinds_expect(esc, .py312, &.{});
    try kinds_expect(esc, .py313, &.{.pattern_key_repeated});

    const rejected = [_][]const u8{
        "f(Tru\u{1d49}=1)\n",
        "f(Fal\u{017f}e=1)\n",
        "f(N\u{ba}ne=1)\n",
        "class C(Tru\u{1d49}=1): pass\n",
        "def f():\n    x: g(Tru\u{1d49}=1)\n",
        "from __future__ import annotations\nx: g(Tru\u{1d49}=1)\n",
    };
    const allowed = [_][]const u8{
        "Tru\u{1d49} = 1\n",
        "def f(Tru\u{1d49}=1): pass\n",
    };

    for (rejected) |source| {
        try kinds_expect(source, .py38, &.{.keyword_constant});
        try kinds_expect(source, .py39, &.{});
        try kinds_expect(source, .py312, &.{});
    }

    for (allowed) |source| {
        try kinds_expect(source, .py38, &.{});
        try kinds_expect(source, .py39, &.{});
    }
}

test "starred targets and sequence patterns reject more than 255 preceding elements" {
    var buffer = try ArrayType(u8).init(std.testing.allocator, 1 << 13);
    defer buffer.deinit(std.testing.allocator);

    star_list_into(&buffer, &.{ .after = 0, .before = 255, .prefix = "", .suffix = " = x\n" });
    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py314, &.{});

    buffer.clear();
    star_list_into(&buffer, &.{ .after = 0, .before = 256, .prefix = "", .suffix = " = x\n" });
    try kinds_expect(buffer.const_slice(), .py38, &.{.starred_too_many});
    try kinds_expect(buffer.const_slice(), .py314, &.{.starred_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{ .after = 300, .before = 0, .prefix = "", .suffix = " = x\n" });
    try kinds_expect(buffer.const_slice(), .py314, &.{});

    buffer.clear();
    star_list_into(&buffer, &.{ .after = 256, .before = 255, .prefix = "", .suffix = " = x\n" });
    try kinds_expect(buffer.const_slice(), .py314, &.{});

    buffer.clear();
    star_list_into(&buffer, &.{ .after = 0, .before = 256, .prefix = "[", .suffix = "] = x\n" });
    try kinds_expect(buffer.const_slice(), .py314, &.{.starred_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "(outer, (",
        .suffix = ")) = x\n",
    });

    try kinds_expect(buffer.const_slice(), .py314, &.{.starred_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "for ",
        .suffix = " in x: pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py314, &.{.starred_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "[star for ",
        .suffix = " in x]\n",
    });

    try kinds_expect(buffer.const_slice(), .py314, &.{.starred_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "with x as (",
        .suffix = "): pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py314, &.{.starred_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 255,
        .prefix = "match x:\n    case [",
        .suffix = "]: pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py310, &.{});
    try kinds_expect(buffer.const_slice(), .py315, &.{});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "match x:\n    case [",
        .suffix = "]: pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py310, &.{.pattern_star_too_many});
    try kinds_expect(buffer.const_slice(), .py315, &.{.pattern_star_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "match x:\n    case (",
        .suffix = "): pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py310, &.{.pattern_star_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 0,
        .before = 256,
        .prefix = "match x:\n    case ",
        .suffix = ": pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py310, &.{.pattern_star_too_many});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 300,
        .before = 0,
        .prefix = "match x:\n    case [",
        .suffix = "]: pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py310, &.{});

    buffer.clear();
    star_list_into(&buffer, &.{
        .after = 256,
        .before = 255,
        .prefix = "match x:\n    case [",
        .suffix = "]: pass\n",
    });

    try kinds_expect(buffer.const_slice(), .py314, &.{});
}

test "a wildcard star follows any number of subpatterns" {
    const items: [256][3]u8 = @splat("1, ".*);
    const before = std.mem.asBytes(&items);

    for ([_][]const u8{
        "match x:\n    case [" ++ before ++ "*_]: pass\n",
        "match x:\n    case (" ++ before ++ "*_): pass\n",
        "match x:\n    case " ++ before ++ "*_: pass\n",
        "match x:\n    case [" ++ before ++ "*_, 1, a]: pass\n",
        "match x:\n    case [" ++ before ++ "* _]: pass\n",
        "match x:\n    case {1: [" ++ before ++ "*_]}: pass\n",
        "match x:\n    case A(b=[" ++ before ++ "*_]): pass\n",
        "match x:\n    case 1 | [" ++ before ++ "*_]: pass\n",
        "match x:\n    case [" ++ before ++ "*_] if y: pass\n",
        "match x:\n    case [[*a], [" ++ before ++ "*_]]: pass\n",
    }) |source| {
        try kinds_expect(source, .py310, &.{});
        try kinds_expect(source, .py315, &.{});
    }

    for ([_][]const u8{
        "match x:\n    case [" ++ before ++ "*__]: pass\n",
        "match x:\n    case [" ++ before ++ "*_\u{ff3f}]: pass\n",
        "match x:\n    case {1: [" ++ before ++ "*a]}: pass\n",
        "match x:\n    case [*_, [" ++ before ++ "*a]]: pass\n",
    }) |source| {
        try kinds_expect(source, .py310, &.{.pattern_star_too_many});
        try kinds_expect(source, .py315, &.{.pattern_star_too_many});
    }

    for ([_][]const u8{
        "match x:\n    case [" ++ before ++ "*_, *a]: pass\n",
        "match x:\n    case [" ++ before ++ "*a, *_]: pass\n",
    }) |source| {
        try kinds_expect(source, .py310, &.{.pattern_star_multiple});
        try kinds_expect(source, .py315, &.{.pattern_star_multiple});
    }
}

test "a backslash newline in a pre-3.12 format spec reads as nothing" {
    const allowed = [_][]const u8{
        "f'{x:\\\n}'\n",
        "f'{x:\\\r\n}'\n",
        "f'{x:\\\r}'\n",
        "f'{x:\\\n>10}'\n",
        "f'{x:>\\\n10}'\n",
        "f'{x!r:\\\n}'\n",
        "f'{x=:\\\n}'\n",
        "f'{x=!r:\\\n}'\n",
        "f'{x:{y}\\\n}'\n",
        "f'{x:{y:\\\n}}'\n",
        "f\"{x:\\\n}\"\n",
        "rf'{x:\\\n}'\n",
        "rf'{x:\\\r\n}'\n",
        "rf'{x:\\\r}'\n",
        "f'{x:\\\n\\\n}'\n",
        "f'{x:\\\\\\\n}'\n",
        "rf'{x:\\\\\\\n}'\n",
    };
    const rejected_pre312 = [_][]const u8{
        "f'{x\\\n}'\n",
        "f'{x:{y\\\n}}'\n",
        "f'{x!r\\\n:}'\n",
        "f'{x=\\\n}'\n",
        "f'{x=\\\n:}'\n",
    };
    const rejected_lex = [_][]const u8{
        "f'{x\n}'\n",
        "f'{x:\\\\\n}'\n",
        "rf'{x:\\\\\n}'\n",
        "f'{x:\n}'\n",
        "f'{x:\\\n\n}'\n",
        "f'{x:\\\r\r}'\n",
    };

    for (allowed) |source| {
        var fixture: Fixture = undefined;

        try fixture.init(std.testing.allocator, error_count_max_default);
        defer fixture.deinit();

        try std.testing.expectEqual(.complete, try fixture.completion_of(source, .py38));
        try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);
        try fixture.kinds_compare(&.{});
        try kinds_expect(source, .py311, &.{});
        try kinds_expect(source, .py312, &.{});
    }

    for (rejected_pre312) |source| {
        try kinds_expect(source, .py38, &.{.{ .unsupported = .f_string_syntax }});
        try kinds_expect(source, .py311, &.{.{ .unsupported = .f_string_syntax }});
        try kinds_expect(source, .py312, &.{});
    }

    for (rejected_lex) |source| {
        var fixture: Fixture = undefined;

        try fixture.init(std.testing.allocator, error_count_max_default);
        defer fixture.deinit();

        try std.testing.expectEqual(.complete, try fixture.completion_of(source, .py38));
        try std.testing.expect(fixture.tree.diagnostic_slice().len > 0);
    }
}

test "postponed annotations at 3.8 and 3.9 skip scope errors while counting uses" {
    const allowed_pre310 = [_]struct { source: []const u8, kind: CheckKind }{
        .{
            .source = "from __future__ import annotations\nx: (yield)\n",
            .kind = .{ .expression_in_type_scope = .{
                .expression = .yield_expression,
                .scope = .annotation,
            } },
        },
        .{
            .source = "from __future__ import annotations\nx: (y := 1)\n",
            .kind = .{ .expression_in_type_scope = .{
                .expression = .named_expression,
                .scope = .annotation,
            } },
        },
        .{
            .source = "from __future__ import annotations\ndef f(x: (yield)): pass\n",
            .kind = .{ .expression_in_type_scope = .{
                .expression = .yield_expression,
                .scope = .annotation,
            } },
        },
        .{
            .source = "from __future__ import annotations\ndef f() -> (yield): pass\n",
            .kind = .{ .expression_in_type_scope = .{
                .expression = .yield_expression,
                .scope = .annotation,
            } },
        },
        .{
            .source = "from __future__ import annotations\nasync def g():\n    x: await y\n",
            .kind = .{ .expression_in_type_scope = .{
                .expression = .await_expression,
                .scope = .annotation,
            } },
        },
        .{
            .source = "from __future__ import annotations\ndef f() -> (await y): pass\n",
            .kind = .{ .expression_in_type_scope = .{
                .expression = .await_expression,
                .scope = .annotation,
            } },
        },
    };

    for (allowed_pre310) |case| {
        try kinds_expect(case.source, .py38, &.{});
        try kinds_expect(case.source, .py39, &.{});
        try kinds_expect(case.source, .py310, &.{case.kind});
    }

    const debug_walrus = "from __future__ import annotations\nx: (__debug__ := 1)\n";

    try kinds_expect(debug_walrus, .py38, &.{.debug_assigned});
    try kinds_expect(debug_walrus, .py39, &.{});

    try kinds_expect(debug_walrus, .py310, &.{
        .{ .expression_in_type_scope = .{
            .expression = .named_expression,
            .scope = .annotation,
        } },
    });

    const global_uses_pre310 = [_][]const u8{
        "from __future__ import annotations\ndef f():\n    x: a = 1\n    global a\n",
        "from __future__ import annotations\ndef f():\n    x: a\n    global a\n",
        "from __future__ import annotations\ndef f():\n    x.y: a = 1\n    global a\n",
        "from __future__ import annotations\nclass C:\n    x: a\n    global a\n",
        "from __future__ import annotations\ndef f():\n    def g(b: a): pass\n    global a\n",
        "from __future__ import annotations\ndef f():\n    def g() -> a: pass\n    global a\n",
    };

    for (global_uses_pre310) |source| {
        try kinds_expect(source, .py38, &.{.global_after_use});
        try kinds_expect(source, .py39, &.{.global_after_use});
        try kinds_expect(source, .py310, &.{});
    }

    const nonlocal_pre310 =
        "from __future__ import annotations\ndef outer():\n    a = 1\n" ++
        "    def inner():\n        x: a\n        nonlocal a\n";

    try kinds_expect(nonlocal_pre310, .py38, &.{.nonlocal_after_use});
    try kinds_expect(nonlocal_pre310, .py39, &.{.nonlocal_after_use});
    try kinds_expect(nonlocal_pre310, .py310, &.{});

    try kinds_expect("def f():\n    x: \"a\"\n    global a\n", .py38, &.{});
    try kinds_expect("def f():\n    x: \"a\"\n    global a\n", .py39, &.{});
}

test "block nesting limits match cpython 3.8 through 3.12 for loops, with, and try" {
    var buffer = try ArrayType(u8).init(std.testing.allocator, nest_source_bytes_max);
    defer buffer.deinit(std.testing.allocator);

    const heads = [_][]const u8{
        "for item in items:",
        "while ready:",
        "with manager:",
        "with manager as held:",
    };

    for (heads) |head| {
        buffer.clear();
        nest_into(&buffer, &.{ .count = 20, .head = head, .header = "", .tail = "pass" });
        try kinds_expect(buffer.const_slice(), .py38, &.{});
        try kinds_expect(buffer.const_slice(), .py311, &.{});

        buffer.clear();
        nest_into(&buffer, &.{ .count = 21, .head = head, .header = "", .tail = "pass" });
        try kinds_expect(buffer.const_slice(), .py38, &.{.blocks_nested_too_deep});
        try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
        try kinds_expect(buffer.const_slice(), .py312, &.{});
    }

    buffer.clear();
    nest_into(&buffer, &.{ .count = 6, .head = "with a, b, c:", .header = "", .tail = "pass" });
    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py311, &.{});

    buffer.clear();
    nest_into(&buffer, &.{ .count = 7, .head = "with a, b, c:", .header = "", .tail = "pass" });
    try kinds_expect(buffer.const_slice(), .py38, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{});

    buffer.clear();
    nest_into(&buffer, &.{
        .count = 20,
        .head = "for item in items:",
        .header = "async def run():\n",
        .tail = "[x async for x in y]",
    });

    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py311, &.{});
    try kinds_expect(buffer.const_slice(), .py312, &.{.blocks_nested_too_deep});

    buffer.clear();
    nest_into(&buffer, &.{
        .count = 20,
        .head = "with manager:",
        .header = "async def run():\n",
        .tail = "[x async for x in y]",
    });

    try kinds_expect(buffer.const_slice(), .py311, &.{});
    try kinds_expect(buffer.const_slice(), .py312, &.{.blocks_nested_too_deep});

    buffer.clear();
    buffer.push_slice("async def run():\n    [a");

    for (0..21) |_| buffer.push_slice(" async for x in y");

    buffer.push_slice("]\n");
    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py39, &.{});
    try kinds_expect(buffer.const_slice(), .py310, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{.blocks_nested_too_deep});

    buffer.clear();
    try_nest_into(&buffer, &.{
        .count = 20,
        .head = "try:",
        .inner = "pass",
        .tail = "except E:\n    pass",
    });

    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py39, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{});

    buffer.clear();
    try_nest_into(&buffer, &.{
        .count = 10,
        .head = "try:",
        .inner = "pass",
        .tail = "except E:\n    pass\nfinally:\n    pass",
    });

    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py39, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{});

    buffer.clear();
    try_nest_into(&buffer, &.{
        .count = 20,
        .head = "try:",
        .inner = "pass",
        .tail = "except* E:\n    pass",
    });

    try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{});

    buffer.clear();
    try_handler_nest_into(&buffer, &.{ .count = 20, .final = "", .handler = "except E:" });
    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py39, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{.blocks_nested_too_deep});

    buffer.clear();
    try_handler_nest_into(&buffer, &.{
        .count = 7,
        .final = "finally:\n    pass",
        .handler = "except E:",
    });

    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py39, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{});

    buffer.clear();
    try_handler_nest_into(&buffer, &.{
        .count = 10,
        .final = "finally:\n    pass",
        .handler = "except E:",
    });

    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py312, &.{.blocks_nested_too_deep});

    buffer.clear();
    nest_into(&buffer, &.{
        .count = 19,
        .head = "try:\n    pass\nexcept E:\n    pass\nfinally:",
        .header = "",
        .tail = "pass",
    });

    try kinds_expect(buffer.const_slice(), .py38, &.{});
    try kinds_expect(buffer.const_slice(), .py39, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py311, &.{.blocks_nested_too_deep});
    try kinds_expect(buffer.const_slice(), .py312, &.{});
}

test "a tuple or generator starting with a parenthesis is not parenthesized" {
    const except_unparen = [_][]const u8{
        "try:\n    pass\nexcept (x), B:\n    pass\n",
        "try:\n    pass\nexcept (x, y), B:\n    pass\n",
        "try:\n    pass\nexcept (x), (B):\n    pass\n",
        "try:\n    pass\nexcept (x), B, C:\n    pass\n",
        "try:\n    pass\nexcept ((x)), B:\n    pass\n",
        "try:\n    pass\nexcept (x)(), B:\n    pass\n",
        "try:\n    pass\nexcept (x).y, B:\n    pass\n",
        "try:\n    pass\nexcept (x)[0], B:\n    pass\n",
        "try:\n    pass\nexcept (x) + 1, B:\n    pass\n",
        "try:\n    pass\nexcept (x) and y, B:\n    pass\n",
        "try:\n    pass\nexcept (x) if y else z, B:\n    pass\n",
        "try:\n    pass\nexcept (x := 1), B:\n    pass\n",
        "try:\n    pass\nexcept (*x,), B:\n    pass\n",
        "try:\n    pass\nexcept (x),:\n    pass\n",
        "try:\n    pass\nexcept (A, B),:\n    pass\n",
    };
    const except_star_unparen = [_][]const u8{
        "try:\n    pass\nexcept* (x), B:\n    pass\n",
        "try:\n    pass\nexcept* (A, B),:\n    pass\n",
    };
    const subscript_unparen = [_][]const u8{
        "A[(x), *b]\n",
        "y = A[(x), *b]\n",
        "A[(x), *b] = 1\n",
        "del A[(x), *b]\n",
    };
    const generator_unparen = [_][]const u8{
        "f'{(x) for x in y}'\n",
        "f'{(x).a for x in y}'\n",
        "f'{(x, y) for x in y}'\n",
        "f'{(x)[0] for x in y}'\n",
        "f'{(1) if x else 2 for x in y}'\n",
        "f'{(x) for x in y!r}'\n",
        "f'{(x) for x in y:>3}'\n",
        "f'{(x) for x in y=}'\n",
        "t'{(x) for x in y}'\n",
    };

    for (except_unparen) |source| {
        try kinds_expect(source, .py313, &.{.{ .unsupported = .unparenthesized_except_tuple }});
        try kinds_expect(source, .py314, &.{});
    }

    for (except_star_unparen) |source| {
        try kinds_expect(source, .py313, &.{.{ .unsupported = .unparenthesized_except_tuple }});
        try kinds_expect(source, .py314, &.{});
    }

    try kinds_expect("try:\n    pass\nexcept (A, B):\n    pass\n", .py313, &.{});

    for (subscript_unparen) |source| {
        try kinds_expect(source, .py38, &.{.{ .unsupported = .starred_subscript }});
        try kinds_expect(source, .py310, &.{.{ .unsupported = .starred_subscript }});
        try kinds_expect(source, .py311, &.{});
    }

    try kinds_expect("A[((x), *b)]\n", .py38, &.{});

    for (generator_unparen) |source| {
        try kinds_expect(source, .py314, &.{.f_string_unparenthesized_generator});
    }

    try kinds_expect("f'{((x) for x in y)}'\n", .py314, &.{});
    try kinds_expect("t'{((x) for x in y)}'\n", .py314, &.{});
}

test "uncompiled annotations and __debug__ reads follow compiler check rules" {
    const kw_fn = "def f():\n    x: g(a=1, a=2)\n";
    const kw_fut = "from __future__ import annotations\nx: g(a=1, a=2)\n";
    const kw_attribute = "v.w: g(a=1, a=2)\n";
    const kw_sub = "v[0]: g(a=1, a=2)\n";
    const kw_paren = "(v): g(a=1, a=2)\n";
    const kw_cls_attribute = "class C:\n    v.w: g(a=1, a=2)\n";
    const kw_fut_parameter = "from __future__ import annotations\ndef f(x: g(a=1, a=2)): pass\n";

    try kinds_expect(kw_fn, .py38, &.{.keyword_repeated});
    try kinds_expect(kw_fn, .py39, &.{});
    try kinds_expect(kw_fut, .py38, &.{.keyword_repeated});
    try kinds_expect(kw_fut, .py39, &.{});
    try kinds_expect(kw_fut_parameter, .py39, &.{});

    for ([_][]const u8{ kw_attribute, kw_sub, kw_paren, kw_cls_attribute }) |source| {
        try kinds_expect(source, .py313, &.{.keyword_repeated});
        try kinds_expect(source, .py314, &.{});
    }

    const star_alone_fut = "from __future__ import annotations\nx: [y for *y in z]\n";
    const star_alone_attribute = "v.w: [y for *y in z]\n";
    const star_multi_fut = "from __future__ import annotations\nx: [b for *a, *b in z]\n";
    const star_multi_attribute = "v.w: [b for *a, *b in z]\n";
    const star_f_fut = "from __future__ import annotations\nx: f'{*y}'\n";
    const star_f_fn = "def f():\n    x: f'{*y}'\n";
    const star_f_attribute = "v.w: f'{*y}'\n";

    try kinds_expect(star_alone_fut, .py38, &.{});
    try kinds_expect(star_alone_fut, .py314, &.{});
    try kinds_expect(star_alone_attribute, .py313, &.{.starred_target_alone});
    try kinds_expect(star_alone_attribute, .py314, &.{});
    try kinds_expect(star_multi_fut, .py38, &.{});
    try kinds_expect(star_multi_attribute, .py313, &.{.starred_multiple});
    try kinds_expect(star_multi_attribute, .py314, &.{});
    try kinds_expect(star_f_fut, .py38, &.{});
    try kinds_expect(star_f_fut, .py310, &.{.starred_misplaced});
    try kinds_expect(star_f_fut, .py312, &.{});
    try kinds_expect(star_f_fn, .py38, &.{});
    try kinds_expect(star_f_fn, .py310, &.{.starred_misplaced});
    try kinds_expect(star_f_fn, .py312, &.{});
    try kinds_expect(star_f_attribute, .py313, &.{.starred_misplaced});
    try kinds_expect(star_f_attribute, .py314, &.{});

    const fn_await = "def f():\n    x: (await y)\n";
    const fn_yield_from = "async def f():\n    x: (yield from y)\n";
    const fn_async_comp = "def f():\n    x: [y async for y in z]\n";
    const fut_async_comp = "from __future__ import annotations\nx: [y async for y in z]\n";
    const fut_debug_kw = "from __future__ import annotations\nx: g(__debug__=1)\n";
    const fn_debug_kw = "def f():\n    x: g(__debug__=1)\n";
    const fn_debug_lambda = "def f():\n    x: (lambda __debug__: 1)\n";
    const fn_debug_comp = "def f():\n    x: [1 for __debug__ in z]\n";
    const attribute_debug_kw = "v.w: g(__debug__=1)\n";

    try kinds_expect(fn_await, .py38, &.{});
    try kinds_expect(fn_await, .py313, &.{});
    try kinds_expect(fn_yield_from, .py38, &.{});
    try kinds_expect(fn_yield_from, .py313, &.{});
    try kinds_expect(fn_async_comp, .py38, &.{});
    try kinds_expect(fn_async_comp, .py313, &.{});
    try kinds_expect(fn_async_comp, .py314, &.{.async_comprehension_outside_async});
    try kinds_expect(fut_async_comp, .py38, &.{});
    try kinds_expect(fut_async_comp, .py313, &.{});
    try kinds_expect(fut_async_comp, .py314, &.{.async_comprehension_outside_async});

    for ([_][]const u8{ fut_debug_kw, fn_debug_kw, fn_debug_lambda, fn_debug_comp }) |source| {
        try kinds_expect(source, .py38, &.{.debug_assigned});
        try kinds_expect(source, .py39, &.{});
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py314, &.{.debug_assigned});
    }

    try kinds_expect(attribute_debug_kw, .py313, &.{.debug_assigned});
    try kinds_expect(attribute_debug_kw, .py314, &.{.debug_assigned});

    const allowed = [_][]const u8{
        "print(__debug__)\nglobal __debug__\n",
        "def f():\n    print(__debug__)\n    global __debug__\n",
        "class C:\n    print(__debug__)\n    global __debug__\n",
        "def f():\n    print(__\u{ff44}ebug__)\n    global __debug__\n",
        "def f():\n    print(__debug__)\n    global __\u{ff44}ebug__\n",
        "def f():\n    __debug__.a = 1\n    global __debug__\n",
        "def f():\n    __debug__[0] = 1\n    global __debug__\n",
        "def f():\n    del __debug__.a\n    global __debug__\n",
        "def f():\n    if __debug__:\n        pass\n    global __debug__\n",
        "def f():\n    f'{__debug__}'\n    global __debug__\n",
        "def f():\n    @__debug__\n    def g(): pass\n    global __debug__\n",
        "async def f():\n    await __debug__\n    global __debug__\n",
        "def f():\n    for x in __debug__: pass\n    global __debug__\n",
        "def f():\n    x: __debug__ = 1\n    global __debug__\n",
    };

    for (allowed) |source| {
        try kinds_expect(source, .py38, &.{});
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py314, &.{});
    }

    try kinds_expect(
        "def f():\n    print(__debug__)\n    nonlocal __debug__\n",
        .py314,
        &.{.nonlocal_without_binding},
    );
}

test "a __debug__ name that cpython does not fold counts before global and nonlocal" {
    const versions = [_]PythonVersion{ .py38, .py39, .py310, .py313, .py314, .py315 };
    const Case = struct { source: []const u8, counts: [versions.len]bool };

    const cases = [_]Case{
        .{
            .source = "(y := __debug__)\nglobal __debug__\n",
            .counts = .{ true, true, false, false, false, false },
        },
        .{
            .source = "def f():\n    print((y := not [__debug__]))\n    global __debug__\n",
            .counts = .{ true, true, false, false, false, false },
        },
        .{
            .source = "def f():\n    (y := lambda a=__debug__: a)\n    global __debug__\n",
            .counts = .{ true, true, false, false, false, false },
        },
        .{
            .source = "def f():\n    (y := lambda: __debug__)\n    global __debug__\n",
            .counts = @splat(false),
        },
        .{
            .source = "def f():\n    print(__debug__, (y := 1))\n    global __debug__\n",
            .counts = @splat(false),
        },
        .{
            .source = "from __future__ import annotations\nx: __debug__ = 1\nglobal __debug__\n",
            .counts = .{ false, true, false, false, false, false },
        },
        .{
            .source = "from __future__ import annotations\ndef f() -> __debug__: pass\n" ++
                "global __debug__\n",
            .counts = .{ false, true, false, false, false, false },
        },
    };

    for (cases) |case| {
        for (versions, case.counts) |version, counts| {
            const expected: []const CheckKind = if (counts) &.{.global_after_use} else &.{};

            try kinds_expect(case.source, version, expected);
        }
    }

    const removed = "def f():\n    del (a, __debug__)\n    global __debug__\n";

    try kinds_expect(removed, .py38, &.{});
    try kinds_expect(removed, .py39, &.{.global_after_use});
    try kinds_expect(removed, .py310, &.{ .global_after_use, .debug_deleted });
    try kinds_expect(removed, .py313, &.{ .global_after_use, .debug_deleted });
    try kinds_expect(removed, .py314, &.{.debug_deleted});

    const augmented = "__debug__ += 1\nglobal __debug__\n";

    try kinds_expect(augmented, .py38, &.{.debug_assigned});
    try kinds_expect(augmented, .py39, &.{ .global_after_use, .debug_assigned });
    try kinds_expect(augmented, .py313, &.{ .global_after_use, .debug_assigned });
    try kinds_expect(augmented, .py314, &.{.debug_assigned});

    for ([_][]const u8{
        "match a:\n    case __debug__.x: pass\nglobal __debug__\n",
        "match a:\n    case {__debug__.x.y: 1}: pass\nglobal __debug__\n",
    }) |source| {
        try kinds_expect(source, .py310, &.{});
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py314, &.{.global_after_use});
        try kinds_expect(source, .py315, &.{.global_after_use});
    }

    for ([_][]const u8{
        "match a:\n    case __debug__.x(): pass\nglobal __debug__\n",
        "match a:\n    case _ if __debug__.x: pass\nglobal __debug__\n",
    }) |source| {
        try kinds_expect(source, .py310, &.{});
        try kinds_expect(source, .py315, &.{});
    }

    const outer = "def o():\n    def g():\n        ";
    const walrus = outer ++ "(y := __debug__)\n        nonlocal __debug__\n";
    const deleted = outer ++ "del __debug__\n        nonlocal __debug__\n";

    try kinds_expect(walrus, .py39, &.{ .nonlocal_after_use, .nonlocal_without_binding });
    try kinds_expect(walrus, .py310, &.{.nonlocal_without_binding});
    try kinds_expect(deleted, .py38, &.{.nonlocal_without_binding});
    try kinds_expect(deleted, .py39, &.{ .nonlocal_after_assign, .nonlocal_without_binding });
}

test "at 3.10 and 3.11 a pattern error is at the last pattern that is no skipped wildcard" {
    const Case = struct { source: []const u8, py310: u32, py311: u32 };

    for ([_]Case{
        .{ .source = "match x:\n    case 1 | [a, _, *_]: pass\n", .py310 = 23, .py311 = 23 },
        .{ .source = "match x:\n    case 1 | [a, [_, _]]: pass\n", .py310 = 26, .py311 = 26 },
        .{ .source = "match x:\n    case 1 | [a, _]: pass\n", .py310 = 26, .py311 = 26 },
        .{ .source = "match x:\n    case 1 | A(a, _, k=_): pass\n", .py310 = 24, .py311 = 24 },
        .{ .source = "match x:\n    case 1 | {1: a, 2: _}: pass\n", .py310 = 26, .py311 = 32 },
    }) |case| {
        const kind: CheckKind = .pattern_alternatives_differ;

        try offsets_expect(case.source, .py310, &.{.{ .kind = kind, .offset = case.py310 }});
        try offsets_expect(case.source, .py311, &.{.{ .kind = kind, .offset = case.py311 }});
        try offsets_expect(case.source, .py312, &.{.{ .kind = kind, .offset = 18 }});
    }

    const rest = "match x:\n    case {1: [a, *_], **a}: pass\n";
    const kind: CheckKind = .pattern_name_repeated;

    try offsets_expect(rest, .py310, &.{.{ .kind = kind, .offset = 23 }});
    try offsets_expect(rest, .py311, &.{.{ .kind = kind, .offset = 23 }});
    try offsets_expect(rest, .py312, &.{.{ .kind = kind, .offset = 18 }});
}

test "implicit names and header walrus scoping match cpython" {
    const super_global = [_][]const u8{
        "def f():\n    super\n    global __class__\n",
        "def f():\n    super()\n    global __class__\n",
        "def f():\n    \u{ff53}uper()\n    global __class__\n",
        "def f():\n    super.a = 1\n    global __class__\n",
        "def f():\n    print(super)\n    global __class__\n",
        "def f():\n    f'{super}'\n    global __class__\n",
        "def f():\n    (yield super)\n    global __class__\n",
        "def f():\n    try:\n        pass\n    except super:\n        pass\n    global __class__\n",
        "def f():\n    @super\n    def g(): pass\n    global __class__\n",
        "def f():\n    class C(super): pass\n    global __class__\n",
        "def f():\n    def g(a=super): pass\n    global __class__\n",
        "def f(x):\n    match x:\n        case super(): pass\n    global __class__\n",
        "def f[T]():\n    super()\n    global __class__\n",
    };
    const super_ok = [_][]const u8{
        "super()\nglobal __class__\n",
        "class C:\n    super()\n    global __class__\n",
        "def f():\n    super = 1\n    global __class__\n",
        "def f():\n    del super\n    global __class__\n",
        "def f():\n    super += 1\n    global __class__\n",
        "def f(y):\n    [super for _ in y]\n    global __class__\n",
        "def f():\n    lambda: super\n    global __class__\n",
    };

    for (super_global) |source| try kinds_expect(source, .py312, &.{.global_after_use});
    for (super_ok) |source| try kinds_expect(source, .py312, &.{});

    const super_ann = "def f():\n    x: super = 1\n    global __class__\n";

    try kinds_expect(super_ann, .py313, &.{.global_after_use});
    try kinds_expect(super_ann, .py314, &.{});

    try kinds_expect(
        "class C:\n    def f(self):\n        super()\n        nonlocal __class__\n",
        .py312,
        &.{.nonlocal_after_use},
    );

    try kinds_expect("class C[T]:\n    global __type_params__\n", .py312, &.{.global_after_use});
    try kinds_expect("class C[T]:\n    global x, __\u{ff54}ype_params__\n", .py312, &.{
        .global_after_use,
    });
    try kinds_expect(
        "def f():\n    __type_params__ = 1\n    class C[T]:\n        nonlocal __type_params__\n",
        .py312,
        &.{.nonlocal_after_assign},
    );
    try kinds_expect("class C:\n    global __type_params__\n", .py312, &.{});
    try kinds_expect("def f[T]():\n    global __type_params__\n", .py312, &.{});

    const triggered = [_][]const u8{
        "x: int\nglobal __conditional_annotations__\n",
        "if 1:\n    x: int\nglobal __conditional_annotations__\n",
        "from __future__ import annotations\nif 1:\n    x: int\n" ++
            "global __conditional_annotations__\n",
        "while 1:\n    x: int\nglobal __conditional_annotations__\n",
        "for a in b:\n    x: int\nglobal __conditional_annotations__\n",
        "with a:\n    x: int\nglobal __conditional_annotations__\n",
        "try:\n    x: int\nexcept:\n    pass\nglobal __conditional_annotations__\n",
        "match a:\n    case 1:\n        x: int\nglobal __conditional_annotations__\n",
        "class C:\n    if 1:\n        x: int\n    global __conditional_annotations__\n",
        "class C:\n    while 1:\n        x: int\n    global __conditional_annotations__\n",
        "class C:\n    for a in b:\n        x: int\n    global __conditional_annotations__\n",
        "class C:\n    with a:\n        x: int\n    global __conditional_annotations__\n",
        "class C:\n    try:\n        x: int\n    except:\n        pass\n" ++
            "    global __conditional_annotations__\n",
        "class C:\n    match a:\n        case 1:\n            x: int\n" ++
            "    global __conditional_annotations__\n",
        "from __future__ import annotations\nclass C:\n    if 1:\n        x: int\n" ++
            "    global __conditional_\u{ff41}nnotations__\n",
    };
    const allowed = [_][]const u8{
        "class C:\n    x: int\n    global __conditional_annotations__\n",
        "def f():\n    if 1:\n        x: int\n    global __conditional_annotations__\n",
        "global __conditional_annotations__\nif 1:\n    x: int\n",
        "class C:\n    if 1:\n        pass\n    x: int\n    global __conditional_annotations__\n",
        "class C:\n    if 1:\n        x: int\nglobal __conditional_annotations__\n",
    };

    for (triggered) |source| {
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py314, &.{.global_after_use});
        try kinds_expect(source, .py315, &.{.global_after_use});
    }

    for (allowed) |source| try kinds_expect(source, .py314, &.{});

    const class_nonlocal =
        "def f():\n    __conditional_annotations__ = 1\n    class C:\n" ++
        "        if 1:\n            x: int\n        nonlocal __conditional_annotations__\n";

    try kinds_expect(class_nonlocal, .py313, &.{});
    try kinds_expect(class_nonlocal, .py314, &.{.nonlocal_after_use});

    const enclosing_errors = [_][]const u8{
        "def f():\n    global y\n    def g(a=(y := 1)): pass\n    global y\n",
        "def f():\n    global y\n    async def g(a=(y := 1)): pass\n    global y\n",
        "def f():\n    global y\n    def g[T](a=(y := 1)): pass\n    global y\n",
        "def f():\n    global y\n    class C((y := 1)): pass\n    global y\n",
        "def f():\n    global y\n    class C(metaclass=(y := 1)): pass\n    global y\n",
        "def f():\n    global y\n    class C(**(y := z)): pass\n    global y\n",
        "def f():\n    global y\n    class C(*(y := z)): pass\n    global y\n",
        "def f():\n    global y\n    @dec((y := 1))\n    def g(): pass\n    global y\n",
        "def f():\n    global y\n    def g(a=[(y := 1) for _ in z]): pass\n    global y\n",
        "class C:\n    global y\n    def g(a=(y := 1)): pass\n    global y\n",
    };
    const inner_global_ok = [_][]const u8{
        "def f():\n    global y\n    def g(a=(y := 1)):\n        global y\n",
        "def f():\n    global y\n    def g[T](a=(y := 1)):\n        global y\n",
        "def f():\n    global y\n    class C((y := 1)):\n        global y\n",
        "def f():\n    global y\n    @dec((y := 1))\n    def g():\n        global y\n",
        "def f():\n    global y\n    def g(a=[(y := 1) for _ in z]):\n        global y\n",
    };
    const inner_nonlocal_unbound = [_][]const u8{
        "def f():\n    global y\n    def g(a=(y := 1)):\n        nonlocal y\n",
        "def f():\n    global y\n    class C((y := 1)):\n        nonlocal y\n",
    };

    for (enclosing_errors) |source| try kinds_expect(source, .py312, &.{.global_after_use});
    for (inner_global_ok) |source| try kinds_expect(source, .py312, &.{});
    for (inner_nonlocal_unbound) |source| {
        try kinds_expect(source, .py312, &.{.nonlocal_without_binding});
    }

    try kinds_expect(
        "def f():\n    global y\n    def g(a: (y := 1)): pass\n    global y\n",
        .py313,
        &.{.global_after_use},
    );
    try kinds_expect(
        "def f():\n    global y\n    def g() -> (y := 1): pass\n    global y\n",
        .py313,
        &.{.global_after_use},
    );
}

test "an annotation left behind no longer hides what the compiler checks" {
    const future = "from __future__ import annotations\n";
    const line: u32 = future.len;

    inline for (.{
        .{ .column = 23, .source = "x: f(__debug__=1) = f(__debug__=1)\n" },
        .{ .column = 31, .source = "def f(a: [f(__debug__=1)] = f(__debug__=1)): pass\n" },
        .{ .column = 38, .source = "def f(a) -> f(__debug__=1): return f(__debug__=1)\n" },
        .{ .column = 4, .source = "@f(__debug__=1)\ndef f(a: f(__debug__=1)): pass\n" },
    }) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try offsets_expect(future ++ case.source, .py313, &.{
            .{ .kind = .debug_assigned, .offset = line + case.column - 1 },
        });
    }

    const nested = future ++ "def f(a: (lambda b=f(__debug__=1): b)): pass\n";

    try kinds_expect(nested, .py313, &.{});
    try kinds_expect(nested ++ "f(__debug__=1)\n", .py313, &.{.debug_assigned});
    try kinds_expect("def f():\n    x: f(__debug__=1)\n    f(__debug__=1)\n", .py313, &.{
        .debug_assigned,
    });
}

test "class comprehension cells and walrus in uncompiled annotations" {
    const kind: CheckKind = .class_cell_in_comprehension;

    try std.testing.expectEqualStrings("invalid-syntax", kind.code());
    try std.testing.expect(kind.message().len > 0);

    const fail_312_313 = [_][]const u8{
        "class C:\n    x = [lambda: super() for _ in y]\n",
        "class C:\n    x = [(lambda: __class__)() for _ in y]\n",
        "class C:\n    x = {k: (lambda: super()) for k in y}\n",
        "class C:\n    x = {(lambda: super()) for _ in y}\n",
        "class C:\n    x = [(super() for _ in z) for _ in y]\n",
        "class C:\n    x = [lambda super: super() for _ in y]\n",
        "class C:\n    x = [lambda: __classdict__ for _ in y]\n",
    };

    for (fail_312_313) |source| {
        try kinds_expect(source, .py311, &.{});
        try kinds_expect(source, .py312, &.{.class_cell_in_comprehension});
        try kinds_expect(source, .py313, &.{.class_cell_in_comprehension});
        try kinds_expect(source, .py314, &.{});
        try kinds_expect(source, .py315, &.{});
    }

    const fail_312_only = [_][]const u8{
        "class C:\n    x = [__classdict__ for _ in y]\n",
        "class C:\n    def m(self): pass\n    x = [__classdict__ for _ in y]\n",
        "class C:\n    __classdict__ = 1\n    x = [__classdict__ for _ in y]\n",
        "class C:\n    type T = int\n    x = [lambda: __classdict__ for _ in y]\n",
        "class C:\n    def m(self): return __classdict__\n" ++
            "    x = [lambda: __classdict__ for _ in y]\n",
    };

    for (fail_312_only) |source| {
        try kinds_expect(source, .py312, &.{.class_cell_in_comprehension});
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py314, &.{});
    }

    const allowed = [_][]const u8{
        "class C:\n    def m(self): super()\n    x = [lambda: super() for _ in y]\n",
        "class C:\n    x = [1 for _ in (lambda: super())]\n",
        "class C:\n    x = [lambda a=super(): a for _ in y]\n",
        "class C:\n    x = ([lambda: super() for _ in z] for _ in y)\n",
        "class C:\n    x = [lambda __class__: __class__ for _ in y]\n",
        "class C:\n    x = [lambda __classdict__: __classdict__ for _ in y]\n",
        "def f():\n    x = [lambda: super() for _ in y]\n",
        "from __future__ import annotations\nclass C:\n" ++
            "    x: [lambda: super() for _ in y]\n",
    };

    for (allowed) |source| {
        try kinds_expect(source, .py312, &.{});
        try kinds_expect(source, .py313, &.{});
    }

    try kinds_expect(
        "def f():\n    a: (T := 1) = 2\n    global T\n",
        .py312,
        &.{.global_after_use},
    );
    try kinds_expect(
        "def f():\n    T = 0\n    def g():\n" ++
            "        a: [(T := 1) for _ in 'x'] = 2\n        nonlocal T\n",
        .py314,
        &.{.nonlocal_after_assign},
    );
    try kinds_expect(
        "from __future__ import annotations\ndef f():\n" ++
            "    a: [(T := 1) for _ in 'x'] = 2\n    global T\n",
        .py314,
        &.{.global_after_use},
    );
}

test "large keyword or parameter tables and many pre-3.12 f-string fields" {
    var buffer = try ArrayType(u8).init(std.testing.allocator, 1 << 12);
    defer buffer.deinit(std.testing.allocator);

    buffer.push_slice("f(");

    for (0..40) |index| {
        var piece: [16]u8 = undefined;
        const text = try std.mem.print(&piece, "k{d}=1, ", .{index});

        buffer.push_slice(text);
    }

    buffer.push_slice("k0=2, k39=3, **rest)\n");
    try rows_expect(buffer.const_slice(), .py314, &.{
        .{ .kind = .keyword_repeated, .text = "k0=2" },
        .{ .kind = .keyword_repeated, .text = "k39=3" },
    });

    buffer.clear();
    buffer.push_slice("class A:\n    def f(self");

    for (0..32) |index| {
        var piece: [16]u8 = undefined;
        const text = try std.mem.print(&piece, ", p{d}", .{index});

        buffer.push_slice(text);
    }

    buffer.push_slice(", __priv, _A__priv, p0):\n        pass\n");
    try rows_expect(buffer.const_slice(), .py314, &.{
        .{ .kind = .duplicate_parameter, .text = "_A__priv" },
        .{ .kind = .duplicate_parameter, .text = "p0" },
    });

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var small_scratch: [8]Span = undefined;
    var small = ArrayType(Span).init_storage(&small_scratch);

    buffer.clear();
    buffer.push_slice("f(a0=1, a1=1, a2=1, a3=1, a4=1, a5=1, a6=1, a7=1, a8=1, a9=1, ");
    buffer.push_slice("a10=1, a11=1, a12=1, a13=1, a14=1, a15=1, a16=1, a17=1, a0=2)\n");

    try fixture.prepare(buffer.const_slice(), .py314);

    const input: CheckInput = .{
        .raw = fixture.raw.const_slice(),
        .semantic = &fixture.semantic,
        .source = buffer.const_slice(),
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
        .version = .py314,
    };

    const completion = check(&input, &fixture.errors, &small);

    try std.testing.expectEqual(.complete, completion);
    try fixture.rows_compare(&.{.{ .kind = .keyword_repeated, .text = "a0=2" }});

    buffer.clear();
    buffer.push_slice("x = f'");

    for (0..64) |_| buffer.push_slice("{a}");

    buffer.push_slice("{'b'}'\n");
    try syntax_rejected_before_312(buffer.const_slice(), .py38);
    try syntax_rejected_before_312(buffer.const_slice(), .py311);

    buffer.clear();
    buffer.push_slice("x = f'");

    for (0..64) |_| buffer.push_slice("{a}");

    buffer.push_slice("{\"\\n\"}'\n");
    try kinds_expect(buffer.const_slice(), .py38, &.{.{ .unsupported = .f_string_syntax }});
    try kinds_expect(buffer.const_slice(), .py311, &.{.{ .unsupported = .f_string_syntax }});
    try kinds_expect(buffer.const_slice(), .py312, &.{});

    buffer.clear();
    buffer.push_slice("x = ");

    for (0..32) |_| buffer.push_slice("f'{a}' f\"{b}\" ");

    buffer.push_slice("f'''{\nc}''' f'{\nd}'\n");
    try syntax_rejected_before_312(buffer.const_slice(), .py38);
    try syntax_rejected_before_312(buffer.const_slice(), .py311);

    buffer.clear();
    buffer.push_slice("x = ");

    for (0..32) |_| buffer.push_slice("f'{a}' f\"{b}\" ");

    buffer.push_slice("f'''{\nc}''' f'''{\nd # c\n}'''\n");
    try kinds_expect(buffer.const_slice(), .py38, &.{.{ .unsupported = .f_string_syntax }});
    try kinds_expect(buffer.const_slice(), .py311, &.{.{ .unsupported = .f_string_syntax }});
    try kinds_expect(buffer.const_slice(), .py312, &.{});
}

test "nested f-string debug fields and docstring surrogate escapes" {
    const rejected = [_][]const u8{
        "x = f'{x:{y:{z=}}}'\n",
        "x = f'{x:{y:{z=!r}}}'\n",
        "x = f'{x:{y:{z=:>3}}}'\n",
        "x = f'{x:a{y:b{z=}c}d}'\n",
    };

    for (rejected) |source| {
        try kinds_expect(source, .py311, &.{.{ .unsupported = .f_string_syntax }});
        try kinds_expect(source, .py312, &.{.f_string_debug_nested});
        try kinds_expect(source, .py313, &.{.f_string_debug_nested});
        try kinds_expect(source, .py314, &.{.f_string_debug_nested});
        try kinds_expect(source, .py315, &.{.f_string_debug_nested});
    }

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    try fixture.prepare("x = t'{x:{y:{z=}}}'\n", .py313);

    try std.testing.expectEqual(1, fixture.tree.diagnostic_slice().len);
    try std.testing.expectEqual(5, fixture.tree.diagnostic_slice()[0].span.offset);
    try kinds_expect("x = t'{x:{y:{z=}}}'\n", .py314, &.{.f_string_debug_nested});
    try kinds_expect("x = t'{x:{y:{z=}}}'\n", .py315, &.{.f_string_debug_nested});

    const allowed = [_][]const u8{
        "x = f'{x:{y=}}'\n",
        "x = f'{x:{y=:{z}}}'\n",
        "x = f'{x:{y:{z}}}'\n",
    };

    for (allowed) |source| {
        try kinds_expect(source, .py312, &.{});
        try kinds_expect(source, .py315, &.{});
    }

    const surrogate_rejected = [_][]const u8{
        "'\\ud800'\n",
        "'\\U0000d800'\n",
        "'a\\ud800b'\n",
        "'\\ud83d\\ude00'\n",
        "('\\ud800')\n",
        "'\\ud800' 'a'\n",
        "def f():\n    '\\ud800'\n",
        "async def f():\n    '\\udfff'\n",
        "class C:\n    '\\ud800'\n",
    };

    for (surrogate_rejected) |source| {
        try kinds_expect(source, .py38, &.{});
        try kinds_expect(source, .py312, &.{});
        try kinds_expect(source, .py313, &.{.docstring_surrogate});
        try kinds_expect(source, .py314, &.{.docstring_surrogate});
        try kinds_expect(source, .py315, &.{.docstring_surrogate});
    }

    const surrogate_allowed = [_][]const u8{
        "x = '\\ud800'\n",
        "'ok'\n'\\ud800'\n",
        "f'\\ud800'\n",
        "r'\\ud800'\n",
        "b'\\ud800'\n",
        "def f():\n    x = 1\n    '\\ud800'\n",
    };

    for (surrogate_allowed) |source| {
        try kinds_expect(source, .py313, &.{});
        try kinds_expect(source, .py315, &.{});
    }
}

test "global, nonlocal, debug, symtable, and pattern error spans match cpython" {
    try rows_expect("def f():\n    print(a)\n    global a\n", .py38, &.{
        .{ .kind = .global_after_use, .text = "global a" },
    });
    try rows_expect("def f():\n    print(a)\n    global a\n", .py315, &.{
        .{ .kind = .global_after_use, .text = "global a" },
    });
    try rows_expect("x: int\nglobal x\n", .py315, &.{
        .{ .kind = .annotated_global, .text = "global x" },
    });
    try rows_expect("def f(a):\n    global a\n", .py315, &.{
        .{ .kind = .parameter_global, .text = "global a" },
    });
    try rows_expect("x: int\nglobal __conditional_annotations__\n", .py314, &.{
        .{ .kind = .global_after_use, .text = "global __conditional_annotations__" },
    });
    try rows_expect(
        "class C:\n    if True:\n        x: int\n    global __conditional_annotations__\n",
        .py315,
        &.{.{ .kind = .global_after_use, .text = "global __conditional_annotations__" }},
    );

    try rows_expect("(__debug__): int\n", .py38, &.{
        .{ .kind = .debug_assigned, .text = "(__debug__): int" },
    });
    try rows_expect("(__debug__): int\n", .py313, &.{
        .{ .kind = .debug_assigned, .text = "(__debug__): int" },
    });
    try kinds_expect("(__debug__): int\n", .py314, &.{});
    try kinds_expect("(__debug__): int\n", .py315, &.{});

    try rows_expect("((__debug__)): int = 1\n", .py38, &.{
        .{ .kind = .debug_assigned, .text = "((__debug__)): int = 1" },
    });
    try rows_expect("((__debug__)): int = 1\n", .py39, &.{
        .{ .kind = .debug_assigned, .text = "__debug__" },
    });
    try rows_expect("((__debug__)): int = 1\n", .py315, &.{
        .{ .kind = .debug_assigned, .text = "__debug__" },
    });

    try rows_expect("(a.__debug__): int\n", .py313, &.{
        .{ .kind = .debug_assigned, .text = "(a.__debug__): int" },
    });
    try rows_expect("(a.__debug__): int\n", .py314, &.{
        .{ .kind = .debug_assigned, .text = "a.__debug__" },
    });
    try rows_expect("(a.__debug__): int = 1\n", .py38, &.{
        .{ .kind = .debug_assigned, .text = "(a.__debug__): int = 1" },
    });
    try rows_expect("(a.__debug__): int = 1\n", .py39, &.{
        .{ .kind = .debug_assigned, .text = "a.__debug__" },
    });

    try rows_expect("@dec\ndef f(a,\n      a):\n    pass\n", .py38, &.{
        .{ .kind = .duplicate_parameter, .text = "def f(a,\n      a):\n    pass" },
    });
    try rows_expect("@dec\ndef f(a,\n      a):\n    pass\n", .py310, &.{
        .{ .kind = .duplicate_parameter, .text = "a" },
    });
    try rows_expect("f = lambda a, a: a\n", .py39, &.{
        .{ .kind = .duplicate_parameter, .text = "lambda a, a: a" },
    });
    try rows_expect("@dec\nclass C:\n    from m import *\n", .py38, &.{
        .{ .kind = .import_star_not_module, .text = "class C:\n    from m import *" },
    });
    try rows_expect("@dec\nclass C:\n    from m import *\n", .py310, &.{
        .{ .kind = .import_star_not_module, .text = "*" },
    });
    try rows_expect("x = [(yield i) for i in range(3)]\n", .py39, &.{
        .{ .kind = .{ .yield_in_comprehension = .list }, .text = "[(yield i) for i in range(3)]" },
    });
    try rows_expect("x = [(yield i) for i in range(3)]\n", .py310, &.{
        .{ .kind = .{ .yield_in_comprehension = .list }, .text = "yield i" },
    });

    const rebind_inner = "x = [y for a in [1] if (y := a) for y in [2]]\n";

    try rows_expect(rebind_inner, .py39, &.{
        .{
            .kind = .walrus_rebinds_comprehension_variable,
            .text = "[y for a in [1] if (y := a) for y in [2]]",
        },
    });
    try rows_expect(rebind_inner, .py310, &.{
        .{ .kind = .walrus_rebinds_comprehension_variable, .text = "y" },
    });

    try offsets_expect("x = [(a := 1) for a in [2]]\n", .py38, &.{
        .{ .kind = .walrus_rebinds_comprehension_variable, .offset = 5 },
    });
    try offsets_expect("x = [(a := 1) for a in [2]]\n", .py310, &.{
        .{ .kind = .walrus_rebinds_comprehension_variable, .offset = 6 },
    });
    try offsets_expect("x = [a for a in (b := [1])]\n", .py39, &.{
        .{ .kind = .walrus_in_comprehension_iterable, .offset = 16 },
    });
    try offsets_expect("x = [a for a in (b := [1])]\n", .py310, &.{
        .{ .kind = .walrus_in_comprehension_iterable, .offset = 17 },
    });
    try offsets_expect("class C:\n    x = [(a := 1) for b in [1]]\n", .py38, &.{
        .{ .kind = .walrus_comprehension_in_class, .offset = 18 },
    });
    try offsets_expect("class C:\n    x = [(a := 1) for b in [1]]\n", .py310, &.{
        .{ .kind = .walrus_comprehension_in_class, .offset = 19 },
    });

    try rows_expect("match x:\n    case [y] | [z]:\n        pass\n", .py310, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "z" },
    });
    try rows_expect("match x:\n    case [y] | [z]:\n        pass\n", .py311, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "z" },
    });
    try rows_expect("match x:\n    case [y] | [z]:\n        pass\n", .py312, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "[y] | [z]" },
    });
    try rows_expect("match x:\n    case 1 | z:\n        pass\n", .py310, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "z" },
    });
    try rows_expect("match x:\n    case (a, b) | (a, c):\n        pass\n", .py311, &.{
        .{ .kind = .pattern_alternatives_differ, .text = "c" },
    });
    try rows_expect("match x:\n    case [a] as a:\n        pass\n", .py310, &.{
        .{ .kind = .pattern_name_repeated, .text = "a" },
    });
    try rows_expect("match x:\n    case [a] as a:\n        pass\n", .py312, &.{
        .{ .kind = .pattern_name_repeated, .text = "[a] as a" },
    });
    try rows_expect("match x:\n    case {'k': a, **a}:\n        pass\n", .py311, &.{
        .{ .kind = .pattern_name_repeated, .text = "a" },
    });
    try rows_expect("match x:\n    case {'k': a, **a}:\n        pass\n", .py312, &.{
        .{ .kind = .pattern_name_repeated, .text = "{'k': a, **a}" },
    });
    try rows_expect("match x:\n    case [a, ([b, a] | [b, a])]:\n        pass\n", .py311, &.{
        .{ .kind = .pattern_name_repeated, .text = "a" },
    });
    try rows_expect("match x:\n    case [a, *a]:\n        pass\n", .py310, &.{
        .{ .kind = .pattern_name_repeated, .text = "*a" },
    });
    try rows_expect("match x:\n    case C(a=1, a=[2, 3]):\n        pass\n", .py310, &.{
        .{ .kind = .pattern_attribute_repeated, .text = "[2, 3]" },
    });
}

test "compile spans for async comprehensions, debug, future and except star match cpython" {
    const nested = "def f():\n    [z for z in y if [a async for a in b]]\n";

    try rows_expect(nested, .py38, &.{
        .{ .kind = .async_comprehension_outside_async, .text = "" },
    });
    try rows_expect(nested, .py310, &.{
        .{ .kind = .async_comprehension_outside_async, .text = "[a async for a in b]" },
    });
    try rows_expect(nested, .py311, &.{
        .{
            .kind = .async_comprehension_outside_async,
            .text = "[z for z in y if [a async for a in b]]",
        },
    });

    try rows_expect("from os import path as __debug__\n", .py38, &.{
        .{ .kind = .debug_assigned, .text = "__debug__" },
    });
    try rows_expect("from os import path as __debug__\n", .py39, &.{
        .{ .kind = .debug_assigned, .text = "from os import path as __debug__" },
    });
    try rows_expect("from os import path as __debug__\n", .py314, &.{
        .{ .kind = .debug_assigned, .text = "path as __debug__" },
    });
    try rows_expect("a, __debug__ = 1, 2\n", .py38, &.{
        .{ .kind = .debug_assigned, .text = "a, __debug__" },
    });
    try rows_expect("with y as __debug__:\n    pass\n", .py38, &.{
        .{ .kind = .debug_assigned, .text = "y as __debug__" },
    });
    try rows_expect("def f(__debug__: int = 1):\n    pass\n", .py310, &.{
        .{ .kind = .debug_assigned, .text = "def f(__debug__: int = 1):\n    pass" },
    });
    try rows_expect("def f(__debug__: int = 1):\n    pass\n", .py312, &.{
        .{ .kind = .debug_assigned, .text = "__debug__: int" },
    });
    try rows_expect("f(a=1, __debug__=2)\n", .py310, &.{
        .{ .kind = .debug_assigned, .text = "f(a=1, __debug__=2)" },
    });
    try rows_expect("type __debug__ = int\n", .py312, &.{
        .{ .kind = .debug_assigned, .text = "type __debug__ = int" },
    });
    try rows_expect("type __debug__ = int\n", .py314, &.{
        .{ .kind = .debug_assigned, .text = "__debug__" },
    });
    try rows_expect("from __future__ import braces\n", .py311, &.{
        .{ .kind = .future_braces, .text = "from __future__ import braces" },
    });
    try rows_expect("from __future__ import braces\n", .py312, &.{
        .{ .kind = .future_braces, .text = "braces" },
    });
    try offsets_expect("x = 1; from __future__ import division\n", .py311, &.{
        .{ .kind = .future_import_late, .offset = 6 },
    });
    try offsets_expect("x = 1; from __future__ import division\n", .py312, &.{
        .{ .kind = .future_import_late, .offset = 7 },
    });

    const head = "def f():\n    try:\n        pass\n    except* E:\n        ";

    try rows_expect(head ++ "return 1\n", .py311, &.{.{ .kind = .except_star_exit, .text = "1" }});
    try rows_expect(head ++ "return 1\n", .py314, &.{.{ .kind = .except_star_exit, .text = "1" }});
    try rows_expect(head ++ "return 1 + 2\n", .py313, &.{
        .{ .kind = .except_star_exit, .text = "1 + 2" },
    });
    try rows_expect(head ++ "return 1 + 2\n", .py314, &.{
        .{ .kind = .except_star_exit, .text = "return 1 + 2" },
    });
    try rows_expect(head ++ "return (\n            1\n        )\n", .py313, &.{
        .{ .kind = .except_star_exit, .text = "return (\n            1\n        )" },
    });
}

test "warning kinds, capacities, escapes, literals, calls, subscripts, and finally exits" {
    const kinds = [_]WarningKind{
        .assert_tuple,
        .bool_invert,
        .finally_break,
        .finally_continue,
        .finally_return,
        .invalid_escape,
        .invalid_octal_escape,
        .is_literal,
        .is_not_literal,
        .literal_not_callable,
        .literal_not_subscriptable,
        .number_followed_by_keyword,
        .relative_lazy_import,
        .sequence_index_invalid,
    };

    for (kinds) |kind| {
        try std.testing.expect(kind.code().len > 0);
        try std.testing.expect(kind.message().len > 0);
    }

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    try fixture.prepare("'\\q'\n'\\z'\n", .py314);

    var one_storage: [1]CheckWarning = undefined;
    var one = ArrayType(CheckWarning).init_storage(&one_storage);

    const input: CheckInput = .{
        .raw = fixture.raw.const_slice(),
        .semantic = &fixture.semantic,
        .source = fixture.source,
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
        .version = .py314,
    };

    const completion = check_warnings(&input, &one);

    try std.testing.expectEqual(.warnings_full, completion);
    try std.testing.expectEqual(1, one.count());

    try warnings_expect("'\\d'\n", .py311, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "'\\d'" },
    });
    try warnings_expect("'\\d'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
    });
    try warnings_expect("b'\\N{BULLET}'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\N" },
    });
    try warnings_expect("f'\\q{x}\\z'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\z" },
    });
    try warnings_expect("f'{x:\\q}'\n", .py314, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
    });
    try warnings_expect("t'\\q'\n", .py314, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
    });
    try warnings_expect("r'\\d'\nrf'\\q{x}'\nrt'\\q'\n'\\é'\n'\\x5cq'\n", .py314, &.{});

    try warnings_expect("'\\400\\q'\n", .py310, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "'\\400\\q'" },
    });
    try warnings_expect("'\\400\\q'\n", .py311, &.{
        .{ .category = .deprecation, .kind = .invalid_octal_escape, .text = "'\\400\\q'" },
    });
    try warnings_expect("'\\400\\q'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_octal_escape, .text = "\\400" },
    });
    try warnings_expect("'\\377'\n", .py315, &.{});

    try warnings_expect("1and 2\n", .py39, &.{});
    try warnings_expect("1and 2\n", .py310, &.{
        .{ .category = .deprecation, .kind = .number_followed_by_keyword, .text = "1" },
    });
    try warnings_expect("1and 2\n", .py311, &.{
        .{ .category = .syntax, .kind = .number_followed_by_keyword, .text = "1" },
    });
    try warnings_expect(
        "from __future__ import annotations\nx: 0x1for y\ny: 0x1if a else b\n",
        .py312,
        &.{
            .{ .category = .syntax, .kind = .number_followed_by_keyword, .text = "0x1f" },
            .{ .category = .syntax, .kind = .number_followed_by_keyword, .text = "0x1" },
        },
    );

    try warnings_expect("x is 1\nx is not 'a'\nx is ()\nx is (True,)\nx is 1 is 2\n", .py314, &.{
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is not 'a'" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is ()" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is (True,)" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1 is 2" },
    });
    try warnings_expect("x is -1\nx is (1, (2,))\nx is 'abc'[0]\n", .py313, &.{
        .{ .category = .syntax, .kind = .is_literal, .text = "x is -1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is (1, (2,))" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 'abc'[0]" },
    });
    try warnings_expect("x is -1\nx is (1, (2,))\nx is 'abc'[0]\n", .py314, &.{});
    try warnings_expect(
        "x is None\nx is True\nx is (not 1)\nx is (1 / 0)\nx is (1 << 1000)\n",
        .py313,
        &.{},
    );

    try warnings_expect("assert (x, y)\nassert (*x,)\nassert ()\nassert (x)\n", .py314, &.{
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (x, y)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (*x,)" },
    });
    try warnings_expect("1()\nNone()\n[x for x in y]()\n", .py314, &.{
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "1()" },
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "None()" },
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "[x for x in y]()" },
    });
    try warnings_expect("(-1)()\n", .py313, &.{
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "(-1)()" },
    });
    try warnings_expect("(-1)()\n", .py314, &.{});

    try warnings_expect("1[0]\nt'a'[0]\n[1, 2][3, 4]\n'abc'[1, 2]\nf'a'['b']\n", .py314, &.{
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "1[0]" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "t'a'[0]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "[1, 2][3, 4]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "'abc'[1, 2]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "f'a'['b']" },
    });
    try warnings_expect("[1, 2][1:2, 3]\n", .py38, &.{});
    try warnings_expect("[1, 2][1:2, 3]\n", .py39, &.{
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "[1, 2][1:2, 3]" },
    });
    try warnings_expect(
        "1[0] = 2\ndel 1[0]\n[1, 2][3, 4] = 1\n{'a': 1}['a']\ndef f():\n    x: (y is 1)\n",
        .py314,
        &.{},
    );
    try warnings_expect("from __future__ import annotations\nx: (y is 1)\n", .py314, &.{});
    try warnings_expect("a.b: (y is 1)\n", .py313, &.{
        .{ .category = .syntax, .kind = .is_literal, .text = "y is 1" },
    });
    try warnings_expect("a.b: (y is 1)\n", .py314, &.{});

    const source =
        \\def f(xs):
        \\    for x in xs:
        \\        try:
        \\            pass
        \\        finally:
        \\            if x:
        \\                break
        \\            with x:
        \\                continue
        \\            for y in xs:
        \\                return 1
        \\            else:
        \\                return 2
        \\
    ;

    try warnings_expect(source, .py313, &.{});
    try warnings_expect(source, .py314, &.{
        .{ .category = .syntax, .kind = .finally_break, .text = "break" },
        .{ .category = .syntax, .kind = .finally_continue, .text = "continue" },
        .{ .category = .syntax, .kind = .finally_return, .text = "return 2" },
    });

    try with_warnings_expect(
        "try:\n    pass\nfinally:\n    return 1\n",
        .py314,
        &.{.return_outside_function},
        &.{.{ .category = .syntax, .kind = .finally_return, .text = "return 1" }},
    );
}

const LineCol = struct {
    column: u32,
    line: u32,
};

fn location_expect_first(source: []const u8, version: PythonVersion, offset: u32) !void {
    assert(source.len > 0);
    assert(offset < source.len);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    _ = try fixture.completion_of(source, version);

    try std.testing.expect(!fixture.errors.empty());
    try std.testing.expectEqual(offset, fixture.errors.get(0).span.offset);
}

fn line_column_of(source: []const u8, offset: u32) LineCol {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var line: u32 = 1;
    var line_start: u32 = 0;

    for (source[0..offset], 0..) |byte, index| {
        if (byte == '\n') {
            line += 1;
            line_start = @intCast(index + 1);
        }
    }

    return .{ .column = offset - line_start + 1, .line = line };
}

fn warning_lines_expect(
    source: []const u8,
    version: PythonVersion,
    expected: []const struct { category: WarningCategory, kind: WarningKind, line: u32 },
) !void {
    assert(source.len > 0);
    assert(expected.len <= warning_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var warnings = try ArrayType(CheckWarning).init(
        std.testing.allocator,
        warning_count_max_default,
    );

    defer warnings.deinit(std.testing.allocator);

    try fixture.prepare(source, version);

    const input: CheckInput = .{
        .raw = fixture.raw.const_slice(),
        .semantic = &fixture.semantic,
        .source = source,
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
        .version = version,
    };

    try std.testing.expectEqual(.complete, check_warnings(&input, &warnings));

    const slice = warnings.const_slice();

    try std.testing.expectEqual(expected.len, slice.len);

    for (slice, expected) |held, row| {
        try std.testing.expectEqual(row.category, held.category);
        try std.testing.expectEqual(row.kind, held.kind);
        try std.testing.expectEqual(row.line, line_column_of(source, held.span.offset).line);
    }
}

fn error_location_expect(
    source: []const u8,
    version: PythonVersion,
    expected_kind: CheckKind,
    expected: LineCol,
) !void {
    assert(source.len > 0);
    assert(expected.line >= 1);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const completion = try fixture.completion_of(source, version);

    try std.testing.expectEqual(.complete, completion);

    const errors = fixture.errors.const_slice();

    try std.testing.expect(errors.len >= 1);
    try std.testing.expectEqual(expected_kind, errors[0].kind);
    try std.testing.expectEqual(expected, line_column_of(source, errors[0].span.offset));
}

fn indent_push(out: *ArrayType(u8), spaces: u32, text: []const u8) void {
    assert(spaces <= 64);
    assert(text.len > 0);

    for (0..spaces) |_| out.push(' ');

    out.push_slice(text);
    out.push('\n');
}

fn nested_fors_push(out: *ArrayType(u8), options: struct { base_spaces: u32, count: u32 }) void {
    assert(options.count > 0);
    assert(options.count <= 32);
    assert(options.base_spaces + options.count <= 64);

    for (0..options.count) |index| {
        indent_push(out, options.base_spaces + @as(u32, @intCast(index)), "for x in y:");
    }

    indent_push(out, options.base_spaces + options.count, "pass");
}

test "warning lambda subscripts, debug constant, not compare, assert fold, invert bool, lazy" {
    const lambda_sub = "(lambda: 1)[0]\n(lambda: 1)[0:1]\n((lambda: 1))[0]\n";

    try warnings_expect(lambda_sub, .py38, &.{
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "(lambda: 1)[0]" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "(lambda: 1)[0:1]" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "((lambda: 1))[0]" },
    });
    try warnings_expect(lambda_sub, .py315, &.{
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "(lambda: 1)[0]" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "(lambda: 1)[0:1]" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "((lambda: 1))[0]" },
    });

    const lambda_index =
        "[1, 2][lambda: 1]\n(1, 2)[lambda: 1]\n'abc'[lambda: 1]\nb'abc'[lambda: 1]\n" ++
        "f'a{x}'[lambda: 1]\n[x for x in y][lambda: 1]\n[1, 2][(lambda: 1)]\n";

    try warnings_expect(lambda_index, .py314, &.{
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "[1, 2][lambda: 1]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "(1, 2)[lambda: 1]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "'abc'[lambda: 1]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "b'abc'[lambda: 1]" },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "f'a{x}'[lambda: 1]" },
        .{
            .category = .syntax,
            .kind = .sequence_index_invalid,
            .text = "[x for x in y][lambda: 1]",
        },
        .{ .category = .syntax, .kind = .sequence_index_invalid, .text = "[1, 2][(lambda: 1)]" },
    });
    try warnings_expect(
        "[1, 2][1:lambda: 1]\n(lambda: 1)[0] = 1\ndel (lambda: 1)[0]\n{'a': 1}[lambda: 1]\n",
        .py314,
        &.{},
    );

    const debug_source = "__debug__()\nx = __debug__()\n__debug__[0]\n__\xef\xbd\x84ebug__()\n" ++
        "__\xef\xbd\x84ebug__[0]\nx is (__debug__,)\n";

    try warnings_expect(debug_source, .py38, &.{
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "__debug__()" },
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "__debug__()" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "__debug__[0]" },
        .{
            .category = .syntax,
            .kind = .literal_not_callable,
            .text = "__\xef\xbd\x84ebug__()",
        },
        .{
            .category = .syntax,
            .kind = .literal_not_subscriptable,
            .text = "__\xef\xbd\x84ebug__[0]",
        },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is (__debug__,)" },
    });
    try warnings_expect(debug_source, .py315, &.{
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "__debug__()" },
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "__debug__()" },
        .{ .category = .syntax, .kind = .literal_not_subscriptable, .text = "__debug__[0]" },
        .{
            .category = .syntax,
            .kind = .literal_not_callable,
            .text = "__\xef\xbd\x84ebug__()",
        },
        .{
            .category = .syntax,
            .kind = .literal_not_subscriptable,
            .text = "__\xef\xbd\x84ebug__[0]",
        },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is (__debug__,)" },
    });
    try warnings_expect(
        "[1, 2][__debug__]\nx is __debug__\nx is not __debug__\na.__debug__()\n__debug__[0] = 1\n",
        .py314,
        &.{},
    );
    try warnings_expect("x is (__debug__ + 0)\nx is (-__debug__)\n(-__debug__)()\n", .py313, &.{
        .{ .category = .syntax, .kind = .is_literal, .text = "x is (__debug__ + 0)" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is (-__debug__)" },
        .{ .category = .syntax, .kind = .literal_not_callable, .text = "(-__debug__)()" },
    });
    try warnings_expect("x is (__debug__ + 0)\nx is (-__debug__)\n(-__debug__)()\n", .py314, &.{});

    const not_comparison =
        "not x is 1\nnot (x is 1)\nnot 1 is not x\nnot not x is 1\n" ++
        "not not not x is 1\nnot (x is 1 is 2)\nnot (x == 1)\n";

    try warnings_expect(not_comparison, .py38, &.{
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "1 is not x" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1 is 2" },
    });
    try warnings_expect(not_comparison, .py313, &.{
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "1 is not x" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_not_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1 is 2" },
    });
    try warnings_expect(not_comparison, .py314, &.{
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_not_literal, .text = "1 is not x" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1" },
        .{ .category = .syntax, .kind = .is_literal, .text = "x is 1 is 2" },
    });

    const assert_const = "assert (1, 1)\nassert (1,)\nassert (-1, 2)\n" ++
        "assert (False, 'msg')\nassert (__debug__, 1)\nassert (x, 1)\n";

    try warnings_expect(assert_const, .py38, &.{
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (x, 1)" },
    });
    try warnings_expect(assert_const, .py39, &.{
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (x, 1)" },
    });
    try warnings_expect(assert_const, .py310, &.{
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1, 1)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (-1, 2)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (False, 'msg')" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (__debug__, 1)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (x, 1)" },
    });

    const assert_fold =
        "assert (1, 2) + (3,)\nassert (1,) * 2\nassert (1,) * __debug__\n" ++
        "assert (1,) * 256\nassert ((1, 2),)[0]\nassert () + ()\nassert (1,) * 0\n" ++
        "assert (1,) * -1\nassert (1,) * False\nassert (1,) * 257\nassert ((),)[0]\n";

    try warnings_expect(assert_fold, .py39, &.{});
    try warnings_expect(assert_fold, .py310, &.{
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1, 2) + (3,)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,) * 2" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,) * __debug__" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,) * 256" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert ((1, 2),)[0]" },
    });
    try warnings_expect(assert_fold, .py313, &.{
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1, 2) + (3,)" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,) * 2" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,) * __debug__" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert (1,) * 256" },
        .{ .category = .syntax, .kind = .assert_tuple, .text = "assert ((1, 2),)[0]" },
    });
    try warnings_expect(assert_fold, .py314, &.{});

    const invert_source =
        "~True\n~False\n~(True)\n~~True\n~__debug__\n~(not 1)\n~(True & False)\n" ++
        "~((True,)[0])\n~(((True,) * 2)[0])\ndef f(a=~True):\n    x: ~True\n" ++
        "x: ~True\n~(1 == 1)\n~(True + 0)\n~(not x)\n";

    try warnings_expect(invert_source, .py311, &.{});
    try warnings_expect(invert_source, .py314, &.{});
    try warnings_expect(invert_source, .py312, &.{
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~True" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~False" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~(True)" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~True" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~__debug__" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~(not 1)" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~(True & False)" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~((True,)[0])" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~(((True,) * 2)[0])" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~True" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~True" },
        .{ .category = .deprecation, .kind = .bool_invert, .text = "~True" },
    });
    try warnings_expect(
        "from __future__ import annotations\nx: ~True\nx: ~True = ~False\n" ++
            "def f(a: ~True = ~False) -> ~True: pass\ntype T = ~True\n",
        .py313,
        &.{
            .{ .category = .deprecation, .kind = .bool_invert, .text = "~False" },
            .{ .category = .deprecation, .kind = .bool_invert, .text = "~False" },
            .{ .category = .deprecation, .kind = .bool_invert, .text = "~True" },
        },
    );

    const lazy_warn =
        "from . lazy import x\nfrom .. lazy import x\nfrom ... lazy import x\n" ++
        "from . lazy import (x)\nfrom . lazy import *\nfrom .   lazy import x\n" ++
        "from . . lazy import x\nfrom . \xef\xbd\x8cazy import x\n";

    try warnings_expect(lazy_warn, .py314, &.{});
    try warnings_expect(lazy_warn, .py315, &.{
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "lazy" },
        .{ .category = .syntax, .kind = .relative_lazy_import, .text = "\xef\xbd\x8cazy" },
    });
    try warning_lines_expect("from . \\\n lazy import x\n", .py315, &.{
        .{ .category = .syntax, .kind = .relative_lazy_import, .line = 2 },
    });
    try warnings_expect(
        "from .lazy import x\nfrom . lazy.y import x\nfrom . lazyx import x\n" ++
            "from . .lazy import x\nlazy from . lazy import x\nfrom lazy import x\n" ++
            "from . import lazy\n",
        .py315,
        &.{},
    );
}

test "warning f-string backslash fields, doubled brace pieces, and multiline escape lines" {
    const fields =
        "f'\\{x}'\nf'a\\{x}'\nf'{x}\\{y}'\nf'\\{x}\\{y}'\nf'{x:\\{y}}'\nf'\\\\\\{x}'\n";

    try warnings_expect(fields, .py311, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
    });
    try warnings_expect(fields, .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
    });
    try warnings_expect("t'\\{x}'\nt'{x:\\{y}}'\n", .py314, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
    });
    try warnings_expect("rf'\\{x}'\nrt'\\{x}'\nf'\\\\{x}'\nf'\\\\\\\\{x}'\n", .py314, &.{});

    try warnings_expect("f'\\d{{\\q'\nf'\\d}}\\q'\nf'\\d{{}}\\q'\nf'\\d{{{{\\q'\n", .py314, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
    });
    try warnings_expect("f'\\d{{\\{x}'\nf'\\d\\{x}\\q'\n", .py314, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\{" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
    });
    try warnings_expect("f'{x:\\}'\n", .py311, &.{});
    try warnings_expect("f'{x:\\}'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\}" },
    });
    try warnings_expect("f'\\d\\N{SPACE}\\q'\n", .py311, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .text = "f'" },
    });
    try warnings_expect("f'\\d\\N{SPACE}\\q'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\d" },
        .{ .category = .syntax, .kind = .invalid_escape, .text = "\\q" },
    });

    try warning_lines_expect("x = '''\n\\d'''\n", .py311, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .line = 1 },
    });
    try warning_lines_expect("x = '''\n\\d'''\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .line = 2 },
    });
    try warning_lines_expect("x = '\\\n\\d'\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .line = 2 },
    });
    try warning_lines_expect("x = b'''\n\n\\d'''\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .line = 3 },
    });
    try warning_lines_expect("x = '''\n\\400'''\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_octal_escape, .line = 2 },
    });
    try warning_lines_expect("x = f'''\n{y}\n\\d'''\n", .py311, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .line = 1 },
    });
    try warning_lines_expect("x = f'''\n{y}\n\\d'''\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .line = 3 },
    });
    try warning_lines_expect("x = f'''\n\\{y}'''\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .line = 2 },
    });
    try warning_lines_expect("x = f'''{y:\n\\d}'''\n", .py312, &.{
        .{ .category = .syntax, .kind = .invalid_escape, .line = 2 },
    });
    try warning_lines_expect("'''\n''' f'''\n\\d'''\n", .py38, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .line = 1 },
    });
    try warning_lines_expect("'''\n''' f'''\n\\d'''\n", .py39, &.{
        .{ .category = .deprecation, .kind = .invalid_escape, .line = 2 },
    });
}

test "block nesting compile order and pre-3.12 with spans match cpython" {
    var storage: [nest_source_bytes_max]u8 = undefined;
    var source: ArrayType(u8) = .init_storage(&storage);

    for (0..21) |index| indent_push(&source, @intCast(index), "try:");

    indent_push(&source, 21, "pass");

    var reverse: u32 = 21;

    while (reverse > 0) {
        reverse -= 1;
        indent_push(&source, reverse, "except E:");
        indent_push(&source, reverse + 1, "pass");
    }

    try error_location_expect(
        source.const_slice(),
        .py39,
        .blocks_nested_too_deep,
        .{ .column = 21, .line = 21 },
    );
    try error_location_expect(
        source.const_slice(),
        .py311,
        .blocks_nested_too_deep,
        .{ .column = 21, .line = 21 },
    );
    try error_location_expect(
        source.const_slice(),
        .py312,
        .blocks_nested_too_deep,
        .{ .column = 21, .line = 23 },
    );

    source.clear();

    for (0..22) |index| indent_push(&source, @intCast(index), "try:");

    indent_push(&source, 22, "pass");
    reverse = 22;

    while (reverse > 0) {
        reverse -= 1;
        indent_push(&source, reverse, "except E:");
        indent_push(&source, reverse + 1, "pass");
    }

    try error_location_expect(
        source.const_slice(),
        .py312,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 22 },
    );
    try error_location_expect(
        source.const_slice(),
        .py315,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 22 },
    );

    source.clear();
    source.push_slice("try:\n pass\nfinally:\n");
    nested_fors_push(&source, .{ .base_spaces = 1, .count = 21 });
    nested_fors_push(&source, .{ .base_spaces = 1, .count = 22 });
    try error_location_expect(
        source.const_slice(),
        .py312,
        .blocks_nested_too_deep,
        .{ .column = 23, .line = 47 },
    );
    try error_location_expect(
        source.const_slice(),
        .py315,
        .blocks_nested_too_deep,
        .{ .column = 23, .line = 47 },
    );

    source.clear();
    source.push_slice("try:\n pass\nfinally:\n");
    nested_fors_push(&source, .{ .base_spaces = 1, .count = 20 });
    nested_fors_push(&source, .{ .base_spaces = 1, .count = 21 });
    try error_location_expect(
        source.const_slice(),
        .py39,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 45 },
    );
    try error_location_expect(
        source.const_slice(),
        .py311,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 45 },
    );

    source.clear();
    source.push_slice("try:\n pass\nexcept E:\n");
    nested_fors_push(&source, .{ .base_spaces = 1, .count = 22 });
    source.push_slice("else:\n");
    nested_fors_push(&source, .{ .base_spaces = 1, .count = 22 });
    try error_location_expect(
        source.const_slice(),
        .py310,
        .blocks_nested_too_deep,
        .{ .column = 20, .line = 22 },
    );
    try error_location_expect(
        source.const_slice(),
        .py311,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 48 },
    );

    source.clear();

    for (0..21) |index| indent_push(&source, @intCast(index), "with a as b:");

    indent_push(&source, 21, "pass");
    try error_location_expect(
        source.const_slice(),
        .py39,
        .blocks_nested_too_deep,
        .{ .column = 21, .line = 21 },
    );
    try error_location_expect(
        source.const_slice(),
        .py311,
        .blocks_nested_too_deep,
        .{ .column = 21, .line = 21 },
    );
    try kinds_expect(source.const_slice(), .py312, &.{});

    source.clear();
    source.push_slice("async def f():\n");

    for (0..21) |index| indent_push(&source, @intCast(index + 1), "async with a:");

    indent_push(&source, 22, "pass");
    try error_location_expect(
        source.const_slice(),
        .py39,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 22 },
    );
    try error_location_expect(
        source.const_slice(),
        .py311,
        .blocks_nested_too_deep,
        .{ .column = 22, .line = 22 },
    );
    try error_location_expect(
        source.const_slice(),
        .py312,
        .blocks_nested_too_deep,
        .{ .column = 33, .line = 22 },
    );

    source.clear();

    for (0..11) |index| indent_push(&source, @intCast(index), "with a, b:");

    indent_push(&source, 11, "pass");
    try error_location_expect(
        source.const_slice(),
        .py39,
        .blocks_nested_too_deep,
        .{ .column = 11, .line = 11 },
    );
    try error_location_expect(
        source.const_slice(),
        .py311,
        .blocks_nested_too_deep,
        .{ .column = 11, .line = 11 },
    );
    try error_location_expect(
        source.const_slice(),
        .py312,
        .blocks_nested_too_deep,
        .{ .column = 19, .line = 11 },
    );
}

const Chain = struct {
    count: u32,
    head: []const u8,
    step: []const u8,
};

const deep_event_max: u32 = 1 << 17;
const deep_token_max: u32 = 1 << 16;

const DeepHarness = struct {
    errors: ArrayType(CheckError),
    events: Events,
    names: ArrayType(Span),
    parser: *Parser,
    raw: ArrayType(Kind),
    scratch: *AnnotationScratch,
    semantic: Semantic,
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator) !*DeepHarness {
        const harness = try gpa.create(DeepHarness);
        errdefer gpa.destroy(harness);

        harness.tokens = try .init(gpa, deep_token_max);
        errdefer harness.tokens.deinit(gpa);

        harness.raw = try .init(gpa, deep_token_max);
        errdefer harness.raw.deinit(gpa);

        try harness.events.init(gpa, deep_event_max);
        errdefer harness.events.deinit(gpa);

        harness.tree = try .init(gpa, .{
            .diagnostic_count_max = 16,
            .node_count_max = deep_token_max,
        });

        errdefer harness.tree.deinit(gpa);

        harness.parser = try gpa.create(Parser);
        errdefer gpa.destroy(harness.parser);

        try harness.semantic.init(gpa, &.{
            .binding_count_max = 1 << 8,
            .fact_count_max = 1 << 8,
            .reference_count_max = 1 << 14,
            .scope_count_max = 1 << 8,
        });

        errdefer harness.semantic.deinit(gpa);

        harness.scratch = try gpa.create(AnnotationScratch);
        errdefer gpa.destroy(harness.scratch);

        try harness.scratch.init(gpa, &.{
            .node_count_max = 1 << 8,
            .token_count_max = 1 << 8,
            .tree_node_count_max = deep_token_max,
        });

        errdefer harness.scratch.deinit(gpa);

        harness.errors = try .init(gpa, 16);
        errdefer harness.errors.deinit(gpa);

        harness.names = try .init(gpa, 16);

        assert(harness.raw.capacity() == deep_token_max);
        assert(harness.tree.count() == 0);

        return harness;
    }

    fn destroy(harness: *DeepHarness, gpa: std.mem.Allocator) void {
        assert(harness.raw.capacity() == deep_token_max);
        assert(harness.errors.capacity() == 16);

        harness.names.deinit(gpa);
        harness.errors.deinit(gpa);
        harness.scratch.deinit(gpa);
        gpa.destroy(harness.scratch);
        harness.semantic.deinit(gpa);
        gpa.destroy(harness.parser);
        harness.tree.deinit(gpa);
        harness.events.deinit(gpa);
        harness.raw.deinit(gpa);
        harness.tokens.deinit(gpa);
        gpa.destroy(harness);
    }

    fn exceeds(harness: *DeepHarness, source: []const u8, version: PythonVersion) !bool {
        assert(source.len > 0);
        assert(source.len < deep_token_max * 4);

        harness.tokens.clear();

        try lex_for(source, &harness.tokens, version);
        try raw_of(Kind, harness.tokens.slice(), &harness.raw);

        const structure = harness.parser.build_for(
            source,
            harness.tokens.slice(),
            harness.raw.const_slice(),
            &harness.events,
            &harness.tree,
            version,
        );

        try std.testing.expectEqual(.complete, structure);
        try std.testing.expectEqual(0, harness.tree.diagnostic_slice().len);
        assert(harness.tokens.slice().len == harness.raw.count());
        assert(harness.tree.count() > 0);

        const semantic_input: SemanticInput = .{
            .builtins = &.{},
            .raw = harness.raw.const_slice(),
            .source = source,
            .stub = false,
            .tokens = harness.tokens.slice(),
            .tree = &harness.tree,
            .version = version,
        };

        _ = harness.semantic.build(&semantic_input, harness.scratch);

        const input: CheckInput = .{
            .raw = harness.raw.const_slice(),
            .semantic = &harness.semantic,
            .source = source,
            .tokens = harness.tokens.slice(),
            .tree = &harness.tree,
            .version = version,
        };

        _ = check(&input, &harness.errors, &harness.names);

        return harness.errors.count() == 1 and
            harness.errors.const_slice()[0].kind == .recursion_depth_exceeded;
    }
};

fn repeat_chain(gpa: std.mem.Allocator, buffer: *std.ArrayList(u8), chain: *const Chain) !void {
    assert(chain.head.len > 0);
    assert(chain.step.len > 0);
    assert(chain.count <= deep_token_max);

    buffer.clearRetainingCapacity();

    try buffer.appendSlice(gpa, chain.head);

    for (0..chain.count) |_| try buffer.appendSlice(gpa, chain.step);

    try buffer.append(gpa, '\n');

    assert(buffer.items.len == chain.head.len + @as(usize, chain.count) * chain.step.len + 1);
}

test "compiler recursion depth limits match cpython across versions" {
    const gpa = std.testing.allocator;
    const harness = try DeepHarness.create(gpa);
    defer harness.destroy(gpa);

    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(gpa);

    try repeat_chain(gpa, &buffer, &.{ .count = 2989, .head = "x = a", .step = " - a" });
    try std.testing.expect(!try harness.exceeds(buffer.items, .py38));
    try std.testing.expect(!try harness.exceeds(buffer.items, .py39));

    try repeat_chain(gpa, &buffer, &.{ .count = 2990, .head = "x = a", .step = " - a" });
    try std.testing.expect(try harness.exceeds(buffer.items, .py38));
    try std.testing.expect(try harness.exceeds(buffer.items, .py39));

    try repeat_chain(gpa, &buffer, &.{ .count = 2990, .head = "x = 1", .step = " + 1" });
    try std.testing.expect(!try harness.exceeds(buffer.items, .py38));
    try std.testing.expect(!try harness.exceeds(buffer.items, .py39));
    try std.testing.expect(try harness.exceeds(buffer.items, .py310));
    try std.testing.expect(!try harness.exceeds(buffer.items, .py311));

    try repeat_chain(gpa, &buffer, &.{ .count = 2993, .head = "x = 1", .step = " + 1" });
    try std.testing.expect(try harness.exceeds(buffer.items, .py311));

    try repeat_chain(gpa, &buffer, &.{ .count = 9995, .head = "x = f", .step = "()" });
    try std.testing.expect(!try harness.exceeds(buffer.items, .py313));

    try repeat_chain(gpa, &buffer, &.{ .count = 9996, .head = "x = f", .step = "()" });
    try std.testing.expect(!try harness.exceeds(buffer.items, .py312));
    try std.testing.expect(try harness.exceeds(buffer.items, .py313));

    try repeat_chain(gpa, &buffer, &.{ .count = 9997, .head = "x = f", .step = "()" });
    try std.testing.expect(try harness.exceeds(buffer.items, .py312));
    try std.testing.expect(!try harness.exceeds(buffer.items, .py314));
    try std.testing.expect(!try harness.exceeds(buffer.items, .py315));
}

test "legacy placements, parenthesized starred expressions, version gates, and parse phase order" {
    try offsets_expect("del [1]\n", .py38, &.{.{ .kind = .target_delete_invalid, .offset = 4 }});
    try offsets_expect("del [1]\n", .py39, &.{.{ .kind = .target_delete_invalid, .offset = 5 }});

    const bare_except = "try:\n    pass\nexcept:\n    pass\nexcept E:\n    pass\n";

    try offsets_expect(bare_except, .py38, &.{
        .{ .kind = .except_not_last, .offset = 9 },
    });
    try offsets_expect(bare_except, .py39, &.{
        .{ .kind = .except_not_last, .offset = 9 },
    });
    try offsets_expect(bare_except, .py310, &.{
        .{ .kind = .except_not_last, .offset = 14 },
    });

    try offsets_expect("{**d for d in y}\n", .py38, &.{
        .{ .kind = .{ .unsupported = .comprehension_unpacking }, .offset = 0 },
    });
    try offsets_expect("{**d for d in y}\n", .py39, &.{
        .{ .kind = .{ .unsupported = .comprehension_unpacking }, .offset = 1 },
    });
    try offsets_expect("f(*a for a in b)\n", .py38, &.{
        .{ .kind = .{ .unsupported = .comprehension_unpacking }, .offset = 5 },
    });
    try offsets_expect("f(*a for a in b)\n", .py39, &.{
        .{ .kind = .{ .unsupported = .comprehension_unpacking }, .offset = 2 },
    });
    try offsets_expect("x[*a]\n", .py38, &.{
        .{ .kind = .{ .unsupported = .starred_subscript }, .offset = 2 },
    });
    try offsets_expect("x[*a]\n", .py39, &.{
        .{ .kind = .{ .unsupported = .starred_subscript }, .offset = 4 },
    });
    try offsets_expect("x[*a]\n", .py310, &.{
        .{ .kind = .{ .unsupported = .starred_subscript }, .offset = 2 },
    });
    try offsets_expect("def f[](): pass\n", .py312, &.{
        .{ .kind = .type_parameters_empty, .offset = 5 },
    });
    try offsets_expect("def f[](): pass\n", .py313, &.{
        .{ .kind = .type_parameters_empty, .offset = 6 },
    });

    try offsets_expect("x = (*a)\n", .py38, &.{.{ .kind = .starred_misplaced, .offset = 5 }});
    try offsets_expect("x = (*a) + 1\n", .py38, &.{.{ .kind = .starred_misplaced, .offset = 5 }});
    try offsets_expect("if (*a): pass\n", .py38, &.{.{ .kind = .starred_misplaced, .offset = 4 }});
    try offsets_expect("f((*a))\n", .py38, &.{});
    try offsets_expect("[(*a)]\n", .py38, &.{});
    try offsets_expect("(*a), b = [1, 2]\n", .py38, &.{});
    try offsets_expect("def g(p: (*a)): pass\n", .py38, &.{
        .{ .kind = .starred_misplaced, .offset = 10 },
    });
    try offsets_expect("from __future__ import annotations\ndef g(p: (*a)): pass\n", .py38, &.{});
    try offsets_expect(
        "from __future__ import annotations\ndef g(p: a[(*b)]): pass\n",
        .py38,
        &.{},
    );
    try offsets_expect(
        "from __future__ import annotations\ndef g(p: *a): pass\n",
        .py38,
        &.{.{ .kind = .{ .unsupported = .starred_annotation }, .offset = 44 }},
    );

    const attribute_ann = "from __future__ import annotations\nx.a: (yield 1)\n";
    const duplicate_ann = "from __future__ import annotations\nx.a: f(a=1, a=2)\n";
    const sub_ann = "from __future__ import annotations\nx[0]: (yield 1)\n";
    const name_ann = "from __future__ import annotations\nx: (yield 1)\n";
    const fn_ann = "from __future__ import annotations\ndef f():\n    x.a: (yield 1)\n";

    try offsets_expect(attribute_ann, .py38, &.{
        .{ .kind = .yield_outside_function, .offset = 41 },
    });
    try offsets_expect(attribute_ann, .py39, &.{
        .{ .kind = .yield_outside_function, .offset = 41 },
    });
    try offsets_expect(duplicate_ann, .py38, &.{.{ .kind = .keyword_repeated, .offset = 47 }});
    try offsets_expect(duplicate_ann, .py39, &.{.{ .kind = .keyword_repeated, .offset = 47 }});
    try offsets_expect(duplicate_ann, .py310, &.{});
    try offsets_expect(sub_ann, .py39, &.{.{ .kind = .yield_outside_function, .offset = 42 }});
    try offsets_expect(name_ann, .py38, &.{});
    try offsets_expect(fn_ann, .py38, &.{});

    try offsets_expect("x.\xef\xbc\xb4\xef\xbd\x92\xef\xbd\x95\xef\xbd\x85 = 1\n", .py38, &.{
        .{ .kind = .keyword_constant, .offset = 0 },
    });
    try offsets_expect("x.\xef\xbc\xb4\xef\xbd\x92\xef\xbd\x95\xef\xbd\x85 = 1\n", .py39, &.{});
    try offsets_expect("del x.\xef\xbc\xb4\xef\xbd\x92\xef\xbd\x95\xef\xbd\x85\n", .py38, &.{});

    const kw_call = "x = 1\nf(a=1,\n  a=2)\n";
    const kw_cls = "x = 1\nclass C(a=1,\n        a=2): pass\n";

    try offsets_expect(kw_call, .py38, &.{.{ .kind = .keyword_repeated, .offset = 15 }});
    try offsets_expect(kw_call, .py39, &.{.{ .kind = .keyword_repeated, .offset = 8 }});
    try offsets_expect(kw_call, .py310, &.{.{ .kind = .keyword_repeated, .offset = 15 }});
    try offsets_expect(kw_cls, .py39, &.{.{ .kind = .keyword_repeated, .offset = 14 }});
    try offsets_expect(kw_cls, .py310, &.{.{ .kind = .keyword_repeated, .offset = 27 }});

    try offsets_expect("match x:\n    case y: pass\n", .py39, &.{
        .{ .kind = .{ .unsupported = .match_statement }, .offset = 6 },
    });
    try offsets_expect("type X = int\n", .py311, &.{
        .{ .kind = .{ .unsupported = .type_alias_statement }, .offset = 5 },
    });
    try offsets_expect("try:\n    lazy import x\nexcept:\n    pass\n", .py314, &.{
        .{ .kind = .{ .unsupported = .lazy_import }, .offset = 14 },
    });
    try offsets_expect("@x[0]\ndef f(): pass\n", .py38, &.{
        .{ .kind = .{ .unsupported = .relaxed_decorator }, .offset = 2 },
    });
    try offsets_expect("try:\n    pass\nexcept A, B:\n    pass\n", .py39, &.{
        .{ .kind = .{ .unsupported = .unparenthesized_except_tuple }, .offset = 22 },
    });
    try offsets_expect("try:\n    pass\nexcept (x), B:\n    pass\n", .py313, &.{
        .{ .kind = .{ .unsupported = .unparenthesized_except_tuple }, .offset = 22 },
    });
    try offsets_expect("try:\n    pass\nexcept E,:\n    pass\n", .py313, &.{
        .{ .kind = .{ .unsupported = .unparenthesized_except_tuple }, .offset = 22 },
    });
    try offsets_expect("A[A[b, *b, b]]\n", .py310, &.{
        .{ .kind = .{ .unsupported = .starred_subscript }, .offset = 2 },
    });
    try offsets_expect("def f() -> tuple[*Ts]: pass\n", .py310, &.{
        .{ .kind = .{ .unsupported = .starred_subscript }, .offset = 16 },
    });
    try offsets_expect("type X[T = int] = int\n", .py312, &.{
        .{ .kind = .{ .unsupported = .type_parameter_defaults }, .offset = 7 },
    });
    try offsets_expect("class C[T = int]: pass\n", .py312, &.{
        .{ .kind = .{ .unsupported = .type_parameter_defaults }, .offset = 10 },
    });
    try offsets_expect("for *~a in z: pass\n", .py39, &.{
        .{ .kind = .target_assign_invalid, .offset = 5 },
    });

    try offsets_expect("for *1 in y: pass\n", .py38, &.{
        .{ .kind = .target_assign_invalid, .offset = 4 },
    });
    try offsets_expect("for *1 in y: pass\n", .py39, &.{
        .{ .kind = .target_assign_invalid, .offset = 5 },
    });
    try offsets_expect("*f() = x\n", .py38, &.{
        .{ .kind = .target_assign_invalid, .offset = 0 },
    });
    try offsets_expect("*f() = x\n", .py39, &.{
        .{ .kind = .target_assign_invalid, .offset = 1 },
    });
    try offsets_expect("for *x.y in z: pass\n", .py38, &.{
        .{ .kind = .starred_target_alone, .offset = 4 },
    });
    try offsets_expect("a, b + 1, c = 2\n", .py38, &.{
        .{ .kind = .target_assign_invalid, .offset = 0 },
    });
    try offsets_expect("type X[*Ts = *tuple[int]] = int\n", .py312, &.{
        .{ .kind = .{ .unsupported = .type_parameter_defaults }, .offset = 11 },
    });
    try offsets_expect("[*a for True in b]\n", .py38, &.{
        .{ .kind = .{ .unsupported = .comprehension_unpacking }, .offset = 1 },
        .{ .kind = .target_assign_invalid, .offset = 8 },
    });
    try offsets_expect("[*a for True in b]\n", .py39, &.{
        .{ .kind = .target_assign_invalid, .offset = 8 },
    });
    try offsets_expect("return 1\nx = 1 = 2\n", .py38, &.{
        .{ .kind = .target_assign_invalid, .offset = 13 },
        .{ .kind = .return_outside_function, .offset = 0 },
    });
    try offsets_expect("nonlocal x\ndel *a\n", .py38, &.{
        .{ .kind = .nonlocal_at_module, .offset = 0 },
        .{ .kind = .target_delete_invalid, .offset = 15 },
    });
}

fn syntax_rejected_before_312(source: []const u8, version: PythonVersion) !void {
    assert(source.len > 0);
    assert(!version.at_least(.py312));

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.completion_of(source, version));
    try std.testing.expect(fixture.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source, .py312));
    try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);
    try fixture.kinds_compare(&.{});
}

const reconciled_none: u32 = std.math.maxInt(u32);

const ReconciledMatrixCase = struct {
    offsets: [8]?u32,
    source: []const u8,
};

const reconciled_matrix_versions = [_]PythonVersion{
    .py38,
    .py39,
    .py310,
    .py311,
    .py312,
    .py313,
    .py314,
    .py315,
};

const reconciled_matrix_cases = [_]ReconciledMatrixCase{
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "~ = 1\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "not = 1\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "await = 1\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "- = 1\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "a + = 1\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "x, ~ = 1\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "x = ~ = 1\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "(~) = 1\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "del (~)\n" },
    .{ .offsets = .{ 5, 5, 4, 4, 4, 4, 4, 4 }, .source = "del ~\n" },
    .{ .offsets = .{ 6, 6, 4, 4, 4, 4, 4, 4 }, .source = "for ~ in x: pass\n" },
    .{ .offsets = .{ 11, 11, 10, 10, 10, 10, 10, 10 }, .source = "with a as ~: pass\n" },
    .{ .offsets = .{ 12, 12, 10, 10, 10, 10, 10, 10 }, .source = "for key, (a b) in c: pass\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "for a.%s\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "for a.%s, b\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "for a(b in c: pass\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "for a.% in b: pass\n" },
    .{ .offsets = .{ 9, 4, 4, 4, 4, 4, 4, 4 }, .source = "del True.\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "f(m=1, k[=i])\n" },
    .{ .offsets = .{ 9, 9, 7, 7, 7, 7, 7, 7 }, .source = "f(a=1, b c=2)\n" },
    .{ .offsets = .{ 14, 8, 14, 14, 14, 14, 14, 14 }, .source = "f(a=1, b)\nx = )\n" },
    .{ .offsets = .{ 13, 2, 13, 13, 13, 13, 13, 13 }, .source = "f(a.b=1)\nx = )\n" },
    .{ .offsets = .{ 15, 7, 15, 15, 15, 15, 15, 15 }, .source = "f(**a, *b)\nx = )\n" },
    .{ .offsets = .{ 23, 2, 23, 23, 23, 23, 23, 23 }, .source = "f(a for a in b, c)\nx = )\n" },
    .{ .offsets = .{ 14, 2, 14, 14, 14, 14, 14, 14 }, .source = "f(True=1)\nx = )\n" },
    .{ .offsets = .{ 10, 2, 10, 10, 10, 10, 10, 10 }, .source = "f(a.b = 1))\n" },
    .{ .offsets = .{ 9, 0, 9, 9, 9, 9, 9, 9 }, .source = "1: x\nx = )\n" },
    .{ .offsets = .{ 16, 0, 16, 16, 16, 16, 16, 16 }, .source = "(a, b): int\nx = )\n" },
    .{ .offsets = .{ 15, 0, 15, 15, 15, 15, 15, 15 }, .source = "f(): x = 1\ny = )\n" },
    .{ .offsets = .{ 15, 0, 15, 15, 15, 15, 15, 15 }, .source = "a + 1: int\nx = )\n" },
    .{ .offsets = .{ 13, 0, 0, 0, 0, 0, 0, 0 }, .source = "[a]: int = 1 2\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "1: x y\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "15:00:00\n" },
    .{ .offsets = .{ 3, 4, 4, 4, 4, 4, 4, 4 }, .source = "@x +\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 1, 1, 1, 1 }, .source = "@\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "@x.\n" },
    .{ .offsets = .{ 3, 4, 4, 4, 4, 4, 4, 4 }, .source = "@x +" },
    .{ .offsets = .{ 9, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = 1\n@y +\n" },
    .{ .offsets = .{ 2, 2, 0, 0, 0, 0, 0, 0 }, .source = "@x\n" },
    .{ .offsets = .{ 2, 2, 0, 0, 0, 0, 0, 0 }, .source = "@x" },
    .{ .offsets = .{ 12, 0, 12, 12, 12, 12, 12, 12 }, .source = "f() = 1\nx = )\n" },
    .{ .offsets = .{ 16, 0, 12, 12, 12, 12, 12, 12 }, .source = "f() = 1\nx = 'abc\n" },
    .{ .offsets = .{ 12, 4, 12, 12, 12, 12, 12, 12 }, .source = "del f()\nx = )\n" },
    .{ .offsets = .{ 18, 4, 18, 18, 18, 18, 18, 18 }, .source = "x = yield = 1\nx = )\n" },
    .{ .offsets = .{ 23, 4, 23, 23, 23, 23, 23, 23 }, .source = "for f() in x: pass\nx = )\n" },
    .{ .offsets = .{ 24, 10, 24, 24, 24, 24, 24, 24 }, .source = "with a as f(): pass\nx = )\n" },
    .{ .offsets = .{ 7, 7, 21, 21, 21, 21, 21, 21 }, .source = "class A[T]: pass\nx = )\n" },
    .{ .offsets = .{ 7, 0, 7, 7, 7, 7, 7, 7 }, .source = "f() = 1)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "del f())\n" },
    .{ .offsets = .{ 0, 0, 24, 24, 24, 24, 24, 24 }, .source = ", \"send\", blocking=False)\n" },
    .{ .offsets = .{ 13, 0, 0, 0, 0, 0, 0, 0 }, .source = "f() = 1\nx = (\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "(a = 1 = 2)\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "[a = 1 = 2]\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "(a = 1 = 2\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(a = 1)\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(a = 1 b\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "(a = 1 := 2)\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "(a = b := 2)\n" },
    .{ .offsets = .{ 11, 11, 9, 9, 9, 9, 9, 9 }, .source = "(lambda: a b)\n" },
    .{ .offsets = .{ 14, 14, 12, 12, 12, 12, 12, 12 }, .source = "f(x=lambda: a b)\n" },
    .{ .offsets = .{ 9, 9, 7, 7, 7, 7, 7, 7 }, .source = "(yield a b)\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "(a := 1 b)\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 13, 13, 13, 13 }, .source = "(a if b else c d)\n" },
    .{ .offsets = .{ 10, 10, 8, 8, 8, 8, 8, 8 }, .source = "def f(x=1 y): pass\n" },
    .{ .offsets = .{ 13, 13, 9, 9, 9, 9, 9, 9 }, .source = "def f(x: int y): pass\n" },
    .{ .offsets = .{ 12, 12, 9, 9, 9, 9, 9, 9 }, .source = "def f(x: A  ...): pass\n" },
    .{ .offsets = .{ 10, 10, 8, 8, 8, 8, 8, 8 }, .source = "class A(B C): pass\n" },
    .{ .offsets = .{ 18, 18, 13, 13, 13, 13, 13, 13 }, .source = "class A(B, c=True d=1): pass\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "with (a b): pass\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "lambda x=1 y: 0\n" },
    .{ .offsets = .{ 4, 4, 2, 2, 2, 2, 2, 2 }, .source = "f(a[], 2)\n" },
    .{ .offsets = .{ 4, 4, 2, 2, 2, 2, 2, 2 }, .source = "f(0[])\n" },
    .{ .offsets = .{ 4, 4, 1, 1, 1, 1, 1, 1 }, .source = "(a [])\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "x = a[]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 7 }, .source = "case 1:" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 7 }, .source = "case _:" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 9 }, .source = "case 1:  " },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 11 }, .source = "case 1: # c" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 13 }, .source = "x = 1\ncase 1:" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 17 }, .source = "if x:\n    case 1:" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 7 }, .source = "case 1:\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "a b c if d\n" },
    .{ .offsets = .{ 2, 2, 6, 6, 6, 6, 6, 6 }, .source = "a b c d if e\n" },
    .{ .offsets = .{ 6, 6, 8, 8, 8, 8, 8, 8 }, .source = "x = a b c if d\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "a b c.d if e\n" },
    .{ .offsets = .{ 6, 6, 8, 8, 8, 8, 8, 8 }, .source = "print a b if c\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "a b print 'x'\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "a b exec c\n" },
    .{ .offsets = .{ 4, 4, 13, 13, 13, 13, 13, 13 }, .source = "bad override (" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "a 1 b if c\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "a b(c) d if e\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "-print 'x'\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "not print 'x'\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "x = a + print 'x'\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "-exec 'x'\n" },
    .{ .offsets = .{ 9, 9, 0, 0, 0, 0, 0, 0 }, .source = "print -1 'x'\n" },
    .{ .offsets = .{ null, null, null, null, null, null, null, null }, .source = "print -1\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, a for a in b, z)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "f(x, y, a for a in b, z)\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "f(*x, a for a in b, z)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, a for a in b, z=1)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, a for a in b if c, z)\n" },
    .{
        .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 },
        .source = "@d(x, a for a in b, z)\nclass A: pass\n",
    },
    .{
        .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 },
        .source = "class A(x, a for a in b): pass\n",
    },
    .{
        .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 },
        .source = "class A(x=1, a for a in b): pass\n",
    },
    .{
        .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 },
        .source = "class A(x, a for a in b, z): pass\n",
    },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "class A(a for a in b, z): pass\n" },
    .{ .offsets = .{ 8, 20, 10, 10, 10, 10, 10, 10 }, .source = "class A(a for a in b): pass\n" },
    .{ .offsets = .{ 15, 15, 5, 5, 5, 5, 5, 1 }, .source = "{**a for a in b: c}\n" },
    .{ .offsets = .{ 15, 15, 5, 5, 5, 5, 5, 1 }, .source = "{**a for a in b, c}\n" },
    .{ .offsets = .{ 20, 20, 5, 5, 5, 5, 5, 1 }, .source = "{**a for a in b if c: d}\n" },
    .{ .offsets = .{ 0, 1, 1, 1, 1, 1, 1, null }, .source = "{**a for a in b}\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 1, 1, 1, null }, .source = "(*a for a in b)\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, null }, .source = "x = ((*a for a in b))\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 1, 1, 1, null }, .source = "(*(0, 1) for i in range(5))\n" },
    .{
        .offsets = .{ 16, 16, 16, 16, 16, 16, 16, null },
        .source = "y = 1\nx = (\n    *a for a in b)\n",
    },
    .{ .offsets = .{ 14, 1, 1, 1, 1, 1, 1, 14 }, .source = "[*a for a in b: c]\n" },
    .{ .offsets = .{ 14, 1, 1, 1, 1, 1, 1, 14 }, .source = "(*a for a in b: c)\n" },
    .{ .offsets = .{ 14, 1, 1, 1, 1, 1, 1, 14 }, .source = "{*a for a in b: c}\n" },
    .{ .offsets = .{ 14, 1, 1, 1, 1, 1, 1, 14 }, .source = "[*a for a in b, c]\n" },
    .{ .offsets = .{ 5, 2, 2, 2, 2, 2, 2, null }, .source = "f(*a for a in b)\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, null }, .source = "f((*a for a in b))\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b c: d\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b c d: e\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b c: d = 1\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b c: d e\n" },
    .{ .offsets = .{ 6, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, *b c: d\n" },
    .{ .offsets = .{ 5, 6, 5, 5, 5, 5, 5, 5 }, .source = "a, b c\n" },
    .{ .offsets = .{ 5, 10, 5, 5, 5, 5, 5, 5 }, .source = "a, b c d e\n" },
    .{ .offsets = .{ 5, 9, 5, 5, 5, 5, 5, 5 }, .source = "a, b c, d\n" },
    .{ .offsets = .{ 7, 10, 7, 7, 7, 7, 7, 7 }, .source = "a, (b) c d\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = a, b c d\n" },
    .{ .offsets = .{ 2, 3, 3, 3, 3, 3, 3, 3 }, .source = "f((a) = 1)\n" },
    .{ .offsets = .{ 2, 3, 3, 3, 3, 3, 3, 3 }, .source = "f((yield) = 1)\n" },
    .{ .offsets = .{ 2, 3, 3, 3, 3, 3, 3, 3 }, .source = "f((a.b) = 1)\n" },
    .{ .offsets = .{ 5, 6, 6, 6, 6, 6, 6, 6 }, .source = "f(x, (a) = 1)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 8 }, .source = "assert (a) = 2\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 8 }, .source = "assert (yield) = 2\n" },
    .{ .offsets = .{ 12, 12, 2, 2, 2, 2, 2, 8 }, .source = "f(\"a\"\n  \"b\" x)\n" },
    .{
        .offsets = .{ 23, 23, 7, 7, 7, 7, 7, 15 },
        .source = "f(\n    \"a\"\n    \"b\"\n    x=1\n)\n",
    },
    .{
        .offsets = .{ 27, 27, 7, 7, 7, 7, 7, 23 },
        .source = "f(\n    \"a\"\n    \"b\"\n    \"c\" x\n)\n",
    },
    .{ .offsets = .{ 14, 14, 6, 6, 6, 6, 6, 6 }, .source = "print(\"a\" \"b\" x=1)\n" },
    .{
        .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 0 },
        .source = "lazy from __future__ import x\ny = 1 2\n",
    },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 0 }, .source = "lazy from __future__ import x y\n" },
    .{
        .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 0 },
        .source = "lazy from __future__ import should raise SyntaxError.\n",
    },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 0 }, .source = "lazy from __future__ import x;\n" },
    .{
        .offsets = .{ 5, 5, 34, 34, 34, 34, 34, 34 },
        .source = "lazy from __future__ import x\ny = )\n",
    },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 28 }, .source = "lazy from __future__ import 1\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 12 }, .source = "case a:\n    case b:\n        pass\n" },
    .{
        .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 22 },
        .source = "case a:\n    x = 1\n    case b: pass\n",
    },
    .{
        .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 26 },
        .source = "if x:\n    case a:\n        case b: pass\n",
    },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 19 }, .source = "case a:\n    case b:\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case a:\n    x = 1 +\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "[a.not]\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "(a.not b)\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "[a.lambda]\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "[a.await]\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "[a.None]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "[ab.not]\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "{a.not: 1}\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "x = a.not\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "[a.if]\n" },
    .{ .offsets = .{ 10, 10, 8, 8, 8, 8, 8, 7 }, .source = "{1: 2, ab cd}\n" },
    .{ .offsets = .{ 11, 11, 9, 9, 9, 9, 9, 7 }, .source = "{1: 2, a.b c}\n" },
    .{ .offsets = .{ 13, 13, 11, 11, 11, 11, 11, 7 }, .source = "{1: 2, a + b c}\n" },
    .{ .offsets = .{ 11, 11, 9, 9, 9, 9, 9, 9 }, .source = "{1: 2, abc.not: 3}\n" },
    .{
        .offsets = .{ 26, 26, 24, 24, 24, 24, 24, 24 },
        .source = "{'a': 'b',\n others.should.not.be: like.this}\n",
    },
    .{ .offsets = .{ 6, 14, 11, 11, 11, 11, 11, 11 }, .source = "def f(a=1, b, c): pass\n" },
    .{ .offsets = .{ 6, 13, 11, 11, 11, 11, 11, 11 }, .source = "def f(a=1, b,): pass\n" },
    .{ .offsets = .{ 6, 17, 14, 14, 14, 14, 14, 14 }, .source = "def f(a=1, /, b, c): pass\n" },
    .{
        .offsets = .{ 6, 14, 11, 11, 11, 11, 11, 11 },
        .source = "def f(b=2, c, *, e=5, f): pass\n",
    },
    .{ .offsets = .{ 6, 12, 11, 11, 11, 11, 11, 11 }, .source = "def f(a=1, b): pass\n" },
    .{ .offsets = .{ 7, 13, 12, 12, 12, 12, 12, 12 }, .source = "lambda a=1, b, c: 0\n" },
    .{ .offsets = .{ 1, 0, 0, 0, 0, 0, 0, 0 }, .source = "<>\n" },
    .{ .offsets = .{ 5, 4, 4, 4, 4, 4, 4, 4 }, .source = "x = <>\n" },
    .{ .offsets = .{ 2, 1, 1, 1, 1, 1, 1, 1 }, .source = "(<>)\n" },
    .{ .offsets = .{ 4, 3, 3, 3, 3, 3, 3, 3 }, .source = "if <>: pass\n" },
    .{ .offsets = .{ 1, 0, 0, 0, 0, 0, 0, 0 }, .source = "<>!=\n" },
    .{ .offsets = .{ 3, 2, 2, 2, 2, 2, 2, 2 }, .source = "x <> y\n" },
    .{ .offsets = .{ 6, 19, 19, 19, 13, 13, 13, 13 }, .source = "(\n    f\"\"\"{a\\b}\"\"\"\n)\n" },
    .{
        .offsets = .{ 6, 32, 32, 32, 26, 26, 26, 26 },
        .source = "(\n    \"prefix\"\n    f\"\"\"{a\\b}\"\"\"\n)\n",
    },
    .{ .offsets = .{ 13, 6, 6, 6, 0, 0, 0, 0 }, .source = "\"\\xhh\"\nx = 1 2\n" },
    .{ .offsets = .{ 18, 10, 10, 10, 4, 4, 4, 4 }, .source = "x = \"\\xhh\"; y = 1 2\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 0, 0, 0, 0 }, .source = "\"\\xhh\" 1\n" },
    .{ .offsets = .{ 11, 11, 7, 7, 7, 7, 7, 7 }, .source = "\"\\xhh\" \"abc\n" },
    .{ .offsets = .{ 10, 5, 10, 10, 4, 4, 4, 4 }, .source = "f'{a'\nx = )\n" },
    .{ .offsets = .{ 19, 12, 12, 12, 9, 9, 9, 9 }, .source = "x = f'{a!x}'\ny = 1 2\n" },
    .{ .offsets = .{ 14, 7, 7, 7, 0, 0, 0, 0 }, .source = "b\"\\xhh\"\nx = 1 2\n" },
    .{ .offsets = .{ 16, 9, 9, 9, 0, 0, 0, 0 }, .source = "\"\\N{foo}\"\nx = 1 2\n" },
    .{ .offsets = .{ 0, 6, 6, 6, 0, 0, 0, 0 }, .source = "\"\\xhh\"\n1 = 2\n" },
    .{ .offsets = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .source = "1 = 2\n\"\\xhh\"\n" },
    .{ .offsets = .{ 0, 7, 7, 7, 6, 6, 5, 5 }, .source = "f'{3!g'\n" },
    .{ .offsets = .{ 0, 8, 8, 8, 7, 7, 5, 5 }, .source = "f'{3!rr'\n" },
    .{ .offsets = .{ 0, 8, 8, 8, 7, 7, 6, 6 }, .source = "f'{3=!g'\n" },
    .{ .offsets = .{ 0, 7, 7, 7, 6, 6, 5, 5 }, .source = "f'{3!t'\n" },
    .{ .offsets = .{ 0, 8, 8, 8, 5, 5, 5, 5 }, .source = "f'{3!g}'\n" },
    .{ .offsets = .{ 0, 10, 10, 10, 9, 9, 5, 5 }, .source = "f'{3!g:10'\n" },
    .{ .offsets = .{ 0, 7, 7, 7, 5, 5, 5, 5 }, .source = "f'{3!r'\n" },
    .{ .offsets = .{ 0, 8, 8, 8, 5, 5, 5, 5 }, .source = "f'{3!1}'\n" },
    .{ .offsets = .{ 0, 7, 7, 7, 5, 5, 5, 5 }, .source = "f'{3!1'\n" },
    .{ .offsets = .{ 4, 0, 0, 0, 0, 0, 0, 0 }, .source = "x.y := 1\n" },
    .{ .offsets = .{ 4, 0, 0, 0, 0, 0, 0, 0 }, .source = "f() := 1\n" },
    .{ .offsets = .{ 2, 0, 0, 0, 0, 0, 0, 0 }, .source = "1 := 1\n" },
    .{ .offsets = .{ 3, 0, 0, 0, 0, 0, 0, 0 }, .source = "-x := 1\n" },
    .{ .offsets = .{ 14, 0, 0, 0, 0, 0, 0, 0 }, .source = "x if y else z := 1\n" },
    .{ .offsets = .{ 10, 0, 0, 0, 0, 0, 0, 0 }, .source = "lambda: x := 1\n" },
    .{ .offsets = .{ 12, 1, 1, 1, 1, 1, 1, 1 }, .source = "(lambda: x) := 1\n" },
    .{ .offsets = .{ 7, 3, 3, 3, 3, 3, 3, 3 }, .source = "y, x.y := 1\n" },
    .{ .offsets = .{ 7, 3, 3, 3, 3, 3, 3, 3 }, .source = "x; a.b := 1\n" },
    .{ .offsets = .{ 10, 6, 6, 6, 6, 6, 6, 6 }, .source = "if x: a.b := 1\n" },
    .{ .offsets = .{ 4, 0, 0, 0, 0, 0, 0, 0 }, .source = "a.b := 1, 2\n" },
    .{ .offsets = .{ 2, 6, 2, 2, 2, 2, 2, 2 }, .source = "a := 1\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = a.b := 1\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "return a.b := 1\n" },
    .{ .offsets = .{ 6, 0, 0, 0, 0, 0, 0, 0 }, .source = "x + y := 1\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a[0] := 1\n" },
    .{ .offsets = .{ 7, 0, 0, 0, 0, 0, 0, 0 }, .source = "(a, b) := 1\n" },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case {**a, **b}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case {**a, b}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case {**a, \"x\"}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case {**a, **b,}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case {**a, \"x\": 1 2}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case {**a, \"x\": 1, **b}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 32, 32, 32, 32, 32, 32 },
        .source = "match x:\n    case {\"x\": 1, **a, **b}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 21 },
        .source = "match x:\n    case {**a, \"x\": 1}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 21 },
        .source = "match x:\n    case {**a, 1: 2}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 21 },
        .source = "match x:\n    case {**a, \"x\": 1, \"y\": 2}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 21 },
        .source = "match x:\n    case {**a, \"x\": 1,}: pass\n",
    },
    .{
        .offsets = .{ 6, 6, 32, 32, 32, 32, 32, 29 },
        .source = "match x:\n    case {\"x\": 1, **a, \"y\": 2}: pass\n",
    },
    .{ .offsets = .{ 9, 9, 8, 8, 8, 8, 8, 8 }, .source = "match *x:\n    case 1: pass\n" },
    .{
        .offsets = .{ 9, 9, null, null, null, null, null, null },
        .source = "match -x:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 10, 10, null, null, null, null, null, null },
        .source = "match not x:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 12, 12, null, null, null, null, null, null },
        .source = "match *x, y:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 10, 10, null, null, null, null, null, null },
        .source = "match (x):\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 10, 10, null, null, null, null, null, null },
        .source = "match [x]:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 6, 6, null, null, null, null, null, null },
        .source = "match x:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 6, 6, null, null, null, null, null, null },
        .source = "match x.y:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 6, 6, null, null, null, null, null, null },
        .source = "match f(x):\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 6, 6, null, null, null, null, null, null },
        .source = "match x, y:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ null, null, null, null, null, null, null, null },
        .source = "match [x]: int\n",
    },
    .{ .offsets = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .source = "match (x): int\n" },
    .{
        .offsets = .{ 9, 9, null, null, null, null, null, null },
        .source = "match +x:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 6, 6, null, null, null, null, null, null },
        .source = "match ~x:\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 13, 13, null, null, null, null, null, null },
        .source = "match (x, y):\n    case 1: pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 27, 27 },
        .source = "try:\n    pass\nexcept A as e, B:\n    pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 27, 27 },
        .source = "try:\n    pass\nexcept A as e,:\n    pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 27, 27 },
        .source = "try:\n    pass\nexcept A as e, B as f:\n    pass\n",
    },
    .{
        .offsets = .{ 28, 28, 28, 28, 28, 28, 28, 28 },
        .source = "try:\n    pass\nexcept A as e B:\n    pass\n",
    },
    .{
        .offsets = .{ 20, 20, 20, 28, 28, 28, 28, 28 },
        .source = "try:\n    pass\nexcept* A as e, B:\n    pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 27, 27 },
        .source = "try:\n    pass\nexcept A as e\n    pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 26, 26 },
        .source = "try:\n    pass\nexcept A as e.f:\n    pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 26, 26 },
        .source = "try:\n    pass\nexcept A as e[0]:\n    pass\n",
    },
    .{
        .offsets = .{ 26, 26, 26, 26, 26, 26, 27, 27 },
        .source = "try:\n    pass\nexcept A as (e):\n    pass\n",
    },
    .{
        .offsets = .{ 26, 26, 26, 26, 26, 26, 26, 26 },
        .source = "try:\n    pass\nexcept A as (e, f):\n    pass\n",
    },
    .{
        .offsets = .{ 27, 27, 27, 27, 27, 27, 27, 27 },
        .source = "try:\n    pass\nexcept A as e.f, B:\n    pass\n",
    },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "_ x[a b]\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "_ x(a b)\n" },
    .{ .offsets = .{ 2, 2, 7, 7, 7, 7, 7, 7 }, .source = "_ x, y[a b]\n" },
    .{ .offsets = .{ 5, 5, 7, 7, 7, 7, 7, 7 }, .source = "case x[a b]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 7, 7, 7, 7 }, .source = "type x[a b]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 7, 7, 7, 7 }, .source = "type x(a b)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 7, 7, 7, 7 }, .source = "type X[T U] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 7 }, .source = "lazy x[a b]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "foo x[a b]\n" },
    .{ .offsets = .{ 6, 6, 8, 8, 8, 8, 8, 8 }, .source = "match x[a b]\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "_ x\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case x\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 9, 9 }, .source = "x = t\"a\" t\"b\" \"c\"\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 8, 8 }, .source = "x = \"a\" \"b\" t\"c\"\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 9, 9 }, .source = "x = f\"a\" f\"b\" t\"c\"\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 9, 9 }, .source = "x = b\"a\" b\"b\" t\"c\"\n" },
    .{
        .offsets = .{ 6, 6, 6, 6, 6, 6, 15, 15 },
        .source = "x = (t\"a\"\n     t\"b\"\n     \"c\")\n",
    },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 4, 4 }, .source = "x = \"a\" t\"b\" \"c\"\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 4, 4 }, .source = "x = \"a\" t\"b\" t\"c\"\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 4, 4 }, .source = "x = t\"a\" \"b\" t\"c\"\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "del (*a,)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "del [*a]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "del (*a, b)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "del [a, *b]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "del *a, b\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "x = yield = y\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "def f():\n    x = yield = y\n" },
    .{
        .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 },
        .source = "def f():\n    x = yield y = z\n",
    },
    .{
        .offsets = .{ 17, 18, 18, 18, 18, 18, 18, 18 },
        .source = "def f():\n    x = (yield) = y\n",
    },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "del ([*a],)\n" },
    .{ .offsets = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .source = "[await x for y in z]\n" },
    .{ .offsets = .{ 0, 0, 4, 4, 4, 4, 4, 4 }, .source = "x = [await x for y in z]\n" },
    .{ .offsets = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .source = "{k: await x for k in z}\n" },
    .{ .offsets = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .source = "[x for y in z if await w]\n" },
    .{
        .offsets = .{ 0, 0, 13, 13, 13, 13, 13, 13 },
        .source = "class A:\n    [await x for y in z]\n",
    },
    .{ .offsets = .{ 0, 0, 1, 0, 0, 0, 0, 0 }, .source = "[[await x for y in z] for w in v]\n" },
    .{
        .offsets = .{ 0, 0, 13, 13, 13, 13, 13, 13 },
        .source = "def f():\n    [await x for y in z]\n",
    },
    .{ .offsets = .{ 0, 0, 9, 9, 9, 9, 9, 9 }, .source = "(lambda: [await x for y in z])\n" },
    .{ .offsets = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .source = "{await x for y in z}\n" },
    .{
        .offsets = .{ null, null, null, null, null, null, null, null },
        .source = "(await x for y in z)\n",
    },
    .{ .offsets = .{ 4, 4, 0, 0, 0, 0, 0, 0 }, .source = "x = a < b = 1\n" },
    .{ .offsets = .{ 4, 4, 0, 0, 0, 0, 0, 0 }, .source = "x = a and b = 1\n" },
    .{ .offsets = .{ 4, 4, 0, 0, 0, 0, 0, 0 }, .source = "x = a if b else c = 1\n" },
    .{ .offsets = .{ 4, 4, 0, 0, 0, 0, 0, 0 }, .source = "x = a not in b = 1\n" },
    .{ .offsets = .{ 6, 6, 0, 0, 0, 0, 0, 0 }, .source = "x.y = a < b = 1\n" },
    .{ .offsets = .{ 6, 6, 1, 1, 1, 1, 1, 1 }, .source = "(x) = a < b = 1\n" },
    .{ .offsets = .{ 7, 7, 3, 3, 3, 3, 3, 3 }, .source = "x, y = a < b = 1\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = y = a < b = 1\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "[x] = a < b = 1\n" },
    .{
        .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 },
        .source = "def f():\n    x = yield x, y = 1\n",
    },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "x = a + b = 1\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "x = a | b = 1\n" },
    .{ .offsets = .{ 4, 5, 5, 5, 5, 5, 5, 5 }, .source = "x = (a < b) = 1\n" },
    .{ .offsets = .{ 19, 13, 13, 13, 13, 13, 13, 13 }, .source = "def f():\n    yield = 1\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "def f():\n    x = yield = y\n" },
    .{
        .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 },
        .source = "def f():\n    x = yield x = 1\n",
    },
    .{
        .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 },
        .source = "def f():\n    x = yield x, y = 1\n",
    },
    .{
        .offsets = .{ 21, 21, 21, 21, 21, 21, 21, 21 },
        .source = "def f():\n    x = y = yield z = 1\n",
    },
    .{
        .offsets = .{ 31, 17, 31, 31, 31, 31, 31, 31 },
        .source = "def f():\n    x = yield = y\nz = )\n",
    },
    .{ .offsets = .{ 18, 4, 18, 18, 18, 18, 18, 18 }, .source = "x = yield = 1\nx = )\n" },
    .{ .offsets = .{ 6, 0, 0, 0, 0, 0, 0, 0 }, .source = "yield = 1\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "x f\"a\"\n" },
    .{ .offsets = .{ 2, 2, 6, 6, 5, 5, 5, 5 }, .source = "x f\"{\"\n" },
    .{ .offsets = .{ 2, 2, 10, 10, 10, 10, 10, 10 }, .source = "x \"a\" b\"b\"\n" },
    .{ .offsets = .{ 4, 4, 12, 12, 12, 12, 12, 12 }, .source = "x.y \"a\" b\"b\"\n" },
    .{ .offsets = .{ 2, 2, 18, 18, 18, 18, 18, 18 }, .source = "x lambda: \"a\" b\"b\"\n" },
    .{ .offsets = .{ 2, 2, 10, 10, 9, 9, 9, 9 }, .source = "x \"a\" f\"{\"\n" },
    .{ .offsets = .{ 6, 6, 10, 10, 9, 9, 9, 9 }, .source = "print f\"{\"\n" },
    .{ .offsets = .{ 2, 2, 11, 11, 2, 2, 11, 2 }, .source = "x \"\\N{foo}\"\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "x f\"a{1}\"\n" },
    .{ .offsets = .{ 2, 2, 11, 11, 11, 11, 11, 11 }, .source = "x f\"a\" b\"b\"\n" },
    .{ .offsets = .{ 2, 2, 10, 10, 10, 10, 10, 10 }, .source = "1 \"a\" b\"b\"\n" },
    .{ .offsets = .{ 2, 2, 8, 8, 2, 2, 8, 2 }, .source = "x \"\\xhh\"\n" },
    .{ .offsets = .{ 0, 14, 14, 14, 14, 14, 14, 14 }, .source = "return 1\ndel (*a,)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "del (*a,)\nreturn 1\n" },
    .{
        .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 },
        .source = "def f():\n    x = yield = y\n    return 1\n",
    },
    .{ .offsets = .{ 2, 7, 2, 2, 2, 2, 2, 2 }, .source = "a := 1 = 2\n" },
    .{ .offsets = .{ 2, 6, 2, 2, 2, 2, 2, 2 }, .source = "a := 1: int\n" },
    .{ .offsets = .{ 2, 14, 2, 2, 2, 2, 2, 2 }, .source = "a := 1, b := 2\n" },
    .{ .offsets = .{ 2, 8, 8, 8, 8, 8, 8, 8 }, .source = "a := 1, x.y := 2\n" },
    .{ .offsets = .{ 2, 7, 2, 2, 2, 2, 2, 2 }, .source = "a := b := 1\n" },
    .{ .offsets = .{ 5, 9, 5, 5, 5, 5, 5, 5 }, .source = "y, a := 1\n" },
    .{ .offsets = .{ 8, 12, 8, 8, 8, 8, 8, 8 }, .source = "if x: a := 1\n" },
    .{ .offsets = .{ 2, 6, 11, 11, 11, 11, 11, 11 }, .source = "a := 1\nx = )\n" },
    .{ .offsets = .{ 2, 6, 2, 2, 2, 2, 2, 2 }, .source = "a := 1" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "a = not x, y = 1\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "a = lambda: 1, y = 2\n" },
    .{ .offsets = .{ 4, 4, 0, 0, 0, 0, 0, 0 }, .source = "a = 1 if b else c, y = 2\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = a = b < c = 1\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = a = 1, y = 2\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "a, b = c = 1, d = 2\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "[x] = 1, y = 2\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "(x, y) = 1, z = 2\n" },
    .{ .offsets = .{ 4, 5, 0, 0, 0, 0, 0, 0 }, .source = "a = (1, 2), b = 3\n" },
    .{ .offsets = .{ 0, 0, 7, 7, 7, 7, 7, 7 }, .source = "a < b, c = 1\n" },
    .{ .offsets = .{ 2, 2, 7, 7, 7, 7, 7, 7 }, .source = "a f\"x\" (\n" },
    .{ .offsets = .{ 2, 2, 7, 7, 6, 6, 6, 6 }, .source = "x f\"{a\"\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "x f\"\"\n" },
    .{ .offsets = .{ 6, 6, 11, 11, 10, 10, 10, 10 }, .source = "print f\"{a\"\n" },
    .{ .offsets = .{ 12, 12, 8, 8, 8, 8, 8, 12 }, .source = "x = [*a for in b]\n" },
    .{ .offsets = .{ 11, 11, 8, 8, 8, 8, 8, 11 }, .source = "x = [*a for]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [* for a in b]\n" },
    .{ .offsets = .{ 5, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [*(*a) for a in b]\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = [*a := b for a in c]\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 5 }, .source = "x = {**a + for a in b}\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, null }, .source = "x = {**not a for a in b}\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, null }, .source = "x = [*a for a in b]\n" },
    .{ .offsets = .{ 4, 5, 5, 5, 5, 5, 5, null }, .source = "x = {**a for a in b}\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b c, d: e\n" },
    .{ .offsets = .{ 8, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b, c d: e\n" },
    .{ .offsets = .{ 6, 0, 0, 0, 0, 0, 0, 0 }, .source = "*a, b c: d\n" },
    .{ .offsets = .{ 18, 13, 13, 13, 13, 13, 13, 13 }, .source = "def f():\n    a, b c: d\n" },
    .{ .offsets = .{ 5, 8, 5, 5, 5, 5, 5, 5 }, .source = "a, b c: //d\n" },
    .{ .offsets = .{ 5, 7, 5, 5, 5, 5, 5, 5 }, .source = "a, b c:\n" },
    .{
        .offsets = .{ 11, 17, 11, 11, 11, 11, 11, 11 },
        .source = "Hangs, see https://github.com/python/cpython/issues/83386\n",
    },
    .{ .offsets = .{ 9, 9, 5, 5, 5, 5, 9, 9 }, .source = "x = ('a' b\n'c')\n" },
    .{ .offsets = .{ 9, 9, 5, 5, 5, 5, 9, 9 }, .source = "x = ('a'\nb 'c')\n" },
    .{ .offsets = .{ 6, 6, 2, 2, 2, 2, 6, 6 }, .source = "f('a' b\n'c')\n" },
    .{ .offsets = .{ 9, 9, 5, 5, 5, 5, 9, 9 }, .source = "x = ['a' b\n'c']\n" },
    .{ .offsets = .{ 9, 9, 5, 5, 5, 5, 9, 9 }, .source = "x = ('a' b # c\n'c')\n" },
    .{ .offsets = .{ 9, 9, 5, 5, 5, 5, 9, 9 }, .source = "x = ('a' b\n\n'c')\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = 'a' b\\\n'c'\n" },
    .{ .offsets = .{ 14, 0, 10, 10, 10, 10, 10, 10 }, .source = "1 = x\nx = 'abc\n" },
    .{ .offsets = .{ 16, 4, 12, 12, 12, 12, 12, 12 }, .source = "del f()\nx = 'abc\n" },
    .{ .offsets = .{ 25, 4, 21, 21, 21, 21, 21, 21 }, .source = "for 1 in x: pass\nx = 'abc\n" },
    .{ .offsets = .{ 26, 10, 22, 22, 22, 22, 22, 22 }, .source = "with a as 1: pass\nx = 'abc\n" },
    .{ .offsets = .{ 7, 7, 20, 20, 20, 20, 20, 20 }, .source = "class A[]: pass\nx = 'abc\n" },
    .{ .offsets = .{ 10, 0, 10, 10, 10, 10, 10, 10 }, .source = "1 = x\nx = )\n" },
    .{ .offsets = .{ 11, 0, 11, 11, 11, 11, 11, 11 }, .source = "1 = x\nx = 1_\n" },
    .{ .offsets = .{ 13, 0, 10, 10, 10, 10, 10, 10 }, .source = "1 = x\nx = 0777\n" },
    .{ .offsets = .{ 16, 0, 10, 10, 10, 10, 10, 10 }, .source = "1 = x\nx = \"\"\"abc\n" },
    .{ .offsets = .{ 11, 0, 0, 0, 0, 0, 0, 0 }, .source = "1 = x\nx = (\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = a if else b\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = [a if else for b in c]\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = {k: a if else b}\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "f(k=a if else b)\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "x = lambda: a if else b\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = a if else b else c\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = a + else b\n" },
    .{ .offsets = .{ 11, 11, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b if c else d\n" },
    .{ .offsets = .{ 11, 11, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b if c\n" },
    .{ .offsets = .{ 11, 11, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b if c else d else e\n" },
    .{ .offsets = .{ 12, 12, 5, 5, 5, 5, 5, 5 }, .source = "x = (a if b if c else d)\n" },
    .{ .offsets = .{ 9, 9, 2, 2, 2, 2, 2, 2 }, .source = "f(a if b if c else d)\n" },
    .{ .offsets = .{ 14, 14, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b == else c\n" },
    .{ .offsets = .{ 13, 13, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b + else c\n" },
    .{ .offsets = .{ 13, 13, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b . else c\n" },
    .{ .offsets = .{ 15, 15, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b and else c\n" },
    .{ .offsets = .{ 14, 14, 4, 4, 4, 4, 4, 4 }, .source = "x = a if b ** else c\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = a if (else) else b\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = a if [else] else b\n" },
    .{ .offsets = .{ 12, 12, 10, 10, 10, 10, 10, 10 }, .source = "x = a if (b c) else d\n" },
    .{ .offsets = .{ 11, 11, 9, 9, 9, 9, 9, 9 }, .source = "x = [{\"C\": }3]\n" },
    .{ .offsets = .{ 17, 17, 16, 16, 16, 16, 16, 16 }, .source = "x = [{\"C\": 1, \"D\"}3]\n" },
    .{ .offsets = .{ 12, 12, 6, 6, 6, 6, 6, 6 }, .source = "x = [(1 if 2)3]\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "x = [(a = 1)3]\n" },
    .{ .offsets = .{ 14, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = [f(a=1, b)3]\n" },
    .{ .offsets = .{ 13, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [f(a.b=1)3]\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = [{a: *b}3]\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "x = [\"a\" b\"b\" 3]\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "f({\"C\": }3)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 10, 10, 10, 10 }, .source = "x = [f\"{a!z}\"3]\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 6 }, .source = "x = [{*a: 1}3]\n" },
    .{ .offsets = .{ 20, 2, 18, 18, 18, 18, 18, 18 }, .source = "f(a for a in b, {1: })\n" },
    .{ .offsets = .{ 19, 2, 17, 17, 17, 17, 17, 17 }, .source = "f(a for a in b, (c = 1))\n" },
    .{ .offsets = .{ 22, 2, 16, 16, 16, 16, 16, 16 }, .source = "f(a for a in b, c if d)\n" },
    .{ .offsets = .{ 2, 24, 24, 24, 24, 24, 24, 24 }, .source = "f(a for a in b, \"a\" b\"b\")\n" },
    .{ .offsets = .{ 17, 2, 2, 17, 17, 17, 17, 17 }, .source = "f(a for a in b, *)\n" },
    .{ .offsets = .{ 20, 2, 2, 20, 20, 20, 20, 20 }, .source = "f(a for a in b, c, *)\n" },
    .{ .offsets = .{ 18, 2, 2, 2, 16, 16, 16, 16 }, .source = "f(a for a in b, c d)\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "f(a for a in b, 1_)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(a for a in b, c)\n" },
    .{ .offsets = .{ 18, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(a for a in b, **)\n" },
    .{ .offsets = .{ 18, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(a for a in b, c=)\n" },
    .{ .offsets = .{ 6, 6, 2, 6, 6, 6, 6, 6 }, .source = "f(a, *)\n" },
    .{ .offsets = .{ 8, 8, 2, 8, 8, 8, 8, 8 }, .source = "f(a=1, *)\n" },
    .{ .offsets = .{ 7, 7, 2, 7, 7, 7, 7, 7 }, .source = "f(*a, *)\n" },
    .{ .offsets = .{ 6, 6, 2, 6, 6, 6, 6, 6 }, .source = "f(a, *, b)\n" },
    .{ .offsets = .{ 6, 6, 2, 6, 6, 6, 6, 6 }, .source = "f(a, *async)\n" },
    .{ .offsets = .{ 11, 11, 2, 11, 11, 11, 11, 11 }, .source = "f(a, b=1, *)\n" },
    .{ .offsets = .{ 10, 10, 6, 10, 10, 10, 10, 10 }, .source = "x = f(a, *)\n" },
    .{ .offsets = .{ 12, 12, 8, 12, 12, 12, 12, 12 }, .source = "class A(B, *): pass\n" },
    .{ .offsets = .{ 7, 7, 2, 5, 5, 5, 5, 5 }, .source = "f(**k, *a)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 3, 3, 3, 3 }, .source = "f'{-}'\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 3, 3, 3, 3 }, .source = "f'{not}'\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 3, 3, 3, 3 }, .source = "f'{await}'\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 3, 3, 3, 3 }, .source = "f'{*}'\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 3, 3, 3, 3 }, .source = "f'{~}'\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 4, 4, 4, 4 }, .source = "f'{a.}'\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 4, 4, 4, 4 }, .source = "f'{a..b}'\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 4, 4, 4, 4 }, .source = "f'{a.!r}'\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 4, 4, 4, 4 }, .source = "f'{a.:x}'\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 7, 7, 7, 7 }, .source = "f'{x:{a.}}'\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f'{a if}'\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 9, 9, 9, 9 }, .source = "f'{yield from}'\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 1, 1, 4, 4 }, .source = "t'{a.}'\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 5, 5, 5, 5 }, .source = "f'{a +}'\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = [a not]\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "x = [a not not]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a lambda]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a lambda x]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a ~]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a await]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "f(a not)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a lambda)\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 5, 5, 5, 5 }, .source = "f'{a not}'\n" },
    .{ .offsets = .{ 3, 3, 3, 3, 5, 5, 5, 5 }, .source = "f'{a lambda}'\n" },
    .{ .offsets = .{ 11, 11, 5, 5, 5, 5, 5, 5 }, .source = "x = [a not b]\n" },
    .{ .offsets = .{ 7, 7, 5, 5, 5, 5, 5, 5 }, .source = "x = [a lambda: 1]\n" },
    .{ .offsets = .{ 9, 9, 8, 8, 8, 8, 8, 8 }, .source = "case.x():\n    pass\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "case .x:\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case x[0]:\n    pass\n" },
    .{ .offsets = .{ 8, 8, 7, 7, 7, 7, 7, 7 }, .source = "case *x:\n    pass\n" },
    .{ .offsets = .{ 10, 10, 9, 9, 9, 9, 9, 9 }, .source = "case (*x):\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case x y:\n    pass\n" },
    .{ .offsets = .{ 8, 8, 7, 7, 7, 7, 7, 7 }, .source = "case -x:\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case ...:\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case x.:\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case x | :\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "case x(1)(2):\n    pass\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 9 }, .source = "case 1 + 2:\n    pass\n" },
    .{ .offsets = .{ 5, 5, 13, 13, 13, 13, 13, 12 }, .source = "case x(a=1, b):\n    pass\n" },
    .{ .offsets = .{ 5, 5, 13, 13, 13, 13, 13, 12 }, .source = "case f(b=1, c)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 0 }, .source = "case x.y():\n    pass\n" },
    .{ .offsets = .{ 11, 11, 10, 10, 10, 10, 10, 0 }, .source = "case *x, y:\n    pass\n" },
    .{ .offsets = .{ 11, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = 0 +)\n" },
    .{ .offsets = .{ 9, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = -)\n" },
    .{ .offsets = .{ 11, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = not)\n" },
    .{ .offsets = .{ 14, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = lambda)\n" },
    .{ .offsets = .{ 12, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(True = 0 +)\n" },
    .{ .offsets = .{ 12, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = {a: })\n" },
    .{ .offsets = .{ 15, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = (1 if 2))\n" },
    .{ .offsets = .{ 14, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = 0 if a)\n" },
    .{ .offsets = .{ 8, 8, 2, 2, 2, 2, 2, 2 }, .source = "x[a + b = 1 +]\n" },
    .{ .offsets = .{ 5, 5, 3, 3, 3, 3, 3, 3 }, .source = "if x = 1 +: pass\n" },
    .{ .offsets = .{ 7, 7, 5, 5, 5, 5, 5, 5 }, .source = "x = [a = 1 +]\n" },
    .{ .offsets = .{ 10, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = 0 s1)\n" },
    .{ .offsets = .{ 10, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = 1 2)\n" },
    .{ .offsets = .{ 11, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(x.y = a +)\n" },
    .{ .offsets = .{ 14, 14, 5, 5, 5, 5, 14, 14 }, .source = "x = (\"\"\"a\n\"\"\" b\n'c')\n" },
    .{ .offsets = .{ 14, 14, 5, 5, 5, 5, 14, 14 }, .source = "x = (\"\"\"a\n\"\"\"\nb 'c')\n" },
    .{
        .offsets = .{ 27, 27, 5, 5, 5, 5, 27, 27 },
        .source = "x = ('a'\n    # comment\n    b\n    'c')\n",
    },
    .{
        .offsets = .{ 18, 18, 10, 10, 10, 10, 18, 18 },
        .source = "x = (\n    'a'\n    b\n    'c'\n)\n",
    },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 5 }, .source = "x = {**a +}\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 12 }, .source = "x = {**not a}\n" },
    .{ .offsets = .{ 13, 13, 9, 9, 9, 9, 9, 5 }, .source = "x = {**a for in b}\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = {**}\n" },
    .{ .offsets = .{ 5, 0, 0, 0, 0, 0, 0, 0 }, .source = "a, b c: d +\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "x = a if (1 + ) else c\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = a if not else c\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "x = a if - else c\n" },
    .{ .offsets = .{ 15, 15, 4, 4, 4, 4, 4, 4 }, .source = "x = a if (b) + else c\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 3, 3, 3, 3 }, .source = "f'{(a.)}'\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 8, 8, 8, 8 }, .source = "f'{a + b.}'\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 5, 5, 5, 5 }, .source = "f'{-a.}'\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 5, 5, 14, 14 }, .source = "f'{a if b else}'\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "x = [a not -]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a lambda x: ]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a ~ -]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 9 }, .source = "case 1 + 2\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 0 }, .source = "case 1 + 2j:\n    pass\n" },
    .{ .offsets = .{ 11, 11, 10, 10, 10, 10, 10, 0 }, .source = "case (*x,):\n    pass\n" },
    .{ .offsets = .{ 9, 2, 9, 9, 9, 9, 9, 9 }, .source = "f(x.y = 1_)\n" },
    .{ .offsets = .{ 7, 7, 5, 5, 5, 5, 5, 5 }, .source = "x = [a = 0 if b]\n" },
    .{ .offsets = .{ 7, 7, 11, 11, 11, 11, 11, 11 }, .source = "x = [a = {b: }]\n" },
    .{ .offsets = .{ 7, 7, 10, 10, 10, 10, 10, 10 }, .source = "x = [a = (1 if 2)]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [a = +]\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = (match.d b)\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = (_.x b)\n" },
    .{ .offsets = .{ 12, 12, 5, 5, 12, 12, 12, 12 }, .source = "x = (type.x b)\n" },
    .{ .offsets = .{ 12, 12, 5, 5, 5, 5, 5, 12 }, .source = "x = (lazy.x b)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 5, 5, 5, 5 }, .source = "x = (c b)\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 5, 5, 5, 5 }, .source = "x = (mat b)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 2, 2, 2, 2 }, .source = "f(c b)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 5, 5, 5, 5 }, .source = "x = (a f\"b\")\n" },
    .{ .offsets = .{ 7, 7, 5, 5, 5, 5, 5, 5 }, .source = "x = (a t\"b\")\n" },
    .{ .offsets = .{ 13, 13, 9, 9, 9, 9, 9, 9 }, .source = "x = (case[0] b)\n" },
    .{ .offsets = .{ 15, 15, 11, 11, 11, 11, 11, 11 }, .source = "x = (match + 1 b)\n" },
    .{ .offsets = .{ 15, 15, 11, 11, 11, 11, 11, 11 }, .source = "x = (match - 1 b)\n" },
    .{ .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 }, .source = "x = (match[0:1] b)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = (case(0) b)\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "x = (match * 1 b)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = (a \"b\" c)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "x = (match b c)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 12, 12, 12, 12 }, .source = "x = [b 'x', c d]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 9, 9, 9, 9 }, .source = "f(b 'x', c d)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 13, 13, 13, 13 }, .source = "x = (b 'x', [c d])\n" },
    .{ .offsets = .{ 9, 9, 17, 17, 14, 14, 14, 14 }, .source = "f(a=1, b 'x', c d)\n" },
    .{ .offsets = .{ 7, 7, 12, 12, 12, 12, 12, 12 }, .source = "x = [b 'x', p q]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [b 'x', c = 1]\n" },
    .{ .offsets = .{ 7, 7, 14, 14, 14, 14, 14, 14 }, .source = "x = [b 'x', {1: }]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x = [b 'x', (1 +)]\n" },
    .{ .offsets = .{ 7, 7, 13, 13, 13, 13, 13, 13 }, .source = "x = [b 'x', (1 if 2)]\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "x[[a] = 1]\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x[(a, b) = 1]\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "x[(a for a in b) = 1]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x[True = 1]\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x[False = 1]\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "x[None = 1]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "x[() = 1]\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "x = [[a].b = 1]\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "x = [True.x = 1]\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {True = 1}\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "if [a] = 1: pass\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "while (a, b) = 1: pass\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f([a] = 1)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x[a < b = 1]\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x[a is b = 1]\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x[a in b = 1]\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x[not a = 1]\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x[a or b = 1]\n" },
    .{ .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 }, .source = "x[a if b else c = 1]\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "x = [a == b = 1]\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "if a < b = 1: pass\n" },
    .{ .offsets = .{ 8, 8, 2, 2, 2, 2, 2, 2 }, .source = "x[a | b = 1]\n" },
    .{ .offsets = .{ 5, 5, 2, 2, 2, 2, 2, 2 }, .source = "x[-a = 1]\n" },
    .{ .offsets = .{ 10, 10, 2, 2, 2, 2, 2, 2 }, .source = "x[await a = 1]\n" },
    .{ .offsets = .{ 17, 17, 2, 2, 2, 2, 2, 2 }, .source = "x[[a for a in b] = 1]\n" },
    .{ .offsets = .{ 8, 8, 3, 3, 3, 3, 3, 3 }, .source = "x[([a]) = 1]\n" },
    .{ .offsets = .{ 7, 7, 2, 2, 2, 2, 2, 2 }, .source = "x[-[a] = 1]\n" },
    .{ .offsets = .{ 8, 4, 0, 0, 0, 0, 0, 0 }, .source = "x = 1, =\n" },
    .{ .offsets = .{ 10, 10, 0, 0, 0, 0, 0, 0 }, .source = "x = a, b =\n" },
    .{ .offsets = .{ 14, 14, 0, 0, 0, 0, 0, 0 }, .source = "x = a, b = c =\n" },
    .{ .offsets = .{ 11, 11, 3, 3, 3, 3, 3, 3 }, .source = "x, y = a, =\n" },
    .{ .offsets = .{ 10, 6, 0, 0, 0, 0, 0, 0 }, .source = "x.y = 1, =\n" },
    .{ .offsets = .{ 11, 11, 0, 0, 0, 0, 0, 0 }, .source = "x[0] = a, =\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "x = a, b = 1 +\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = a, b = 1 2\n" },
    .{ .offsets = .{ 12, 12, 0, 0, 0, 0, 0, 0 }, .source = "x = a, b = +\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = (1 +), =\n" },
    .{ .offsets = .{ 13, 13, 11, 11, 11, 11, 11, 11 }, .source = "x = a, b = (1\n" },
    .{ .offsets = .{ 15, 15, 0, 0, 0, 0, 0, 0 }, .source = "x = a, b = (1 +)\n" },
    .{ .offsets = .{ 18, 18, 12, 12, 12, 12, 12, 12 }, .source = "x = a, b = (1 if 2)\n" },
    .{ .offsets = .{ 10, 6, 6, 6, 6, 6, 6, 6 }, .source = "[a] = 1, =\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {\"a\": if}\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {\"a\": in}\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {\"a\": is}\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {\"a\": and}\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {\"a\": or}\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "x = {\"a\": :=}\n" },
    .{ .offsets = .{ 10, 10, 8, 8, 8, 8, 8, 8 }, .source = "x = {\"a\": }\n" },
    .{ .offsets = .{ 10, 10, 8, 8, 8, 8, 8, 8 }, .source = "x = {\"a\": , \"b\": 1}\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=.b)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=if)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=else)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=in)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=:=)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=:)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(a=;)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 2, 2, 2, 2 }, .source = "f(a=)\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "f(x := y = z)\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "f(a, x := y = 1)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "print(x := 1 = 2)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "f(x := y.a = z)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "(x := y = z)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "[x := y = z]\n" },
    .{ .offsets = .{ 3, 8, 8, 8, 8, 8, 8, 8 }, .source = "{x := y = z}\n" },
    .{ .offsets = .{ 4, 4, 9, 9, 9, 9, 9, 9 }, .source = "x[a := b = c]\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "if (x := y = z): pass\n" },
    .{ .offsets = .{ 2, 3, 3, 3, 3, 3, 3, 3 }, .source = "f((x := y) = z)\n" },
    .{ .offsets = .{ 10, 10, 2, 2, 2, 2, 2, 2 }, .source = "[(x := y) = z]\n" },
    .{ .offsets = .{ 19, 19, 17, 17, 17, 17, 17, 17 }, .source = "x = [a if b else p q]\n" },
    .{ .offsets = .{ 19, 19, 17, 17, 17, 17, 17, 17 }, .source = "x = (p if q else r s)\n" },
    .{ .offsets = .{ 19, 19, 17, 17, 17, 17, 17, 17 }, .source = "x = {p if q else r s}\n" },
    .{ .offsets = .{ 16, 16, 14, 14, 14, 14, 14, 14 }, .source = "f(p if q else r s)\n" },
    .{ .offsets = .{ 18, 18, 16, 16, 16, 16, 16, 16 }, .source = "f(k=p if q else r s)\n" },
    .{ .offsets = .{ 22, 22, 20, 20, 20, 20, 20, 20 }, .source = "x = {k: p if q else r s}\n" },
    .{ .offsets = .{ 19, 19, 19, 19, 19, 19, 19, 19 }, .source = "x = [a if b else c \"d\"]\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "f(a for a in b = 1)\n" },
    .{ .offsets = .{ 20, 20, 20, 20, 20, 20, 20, 20 }, .source = "f(a for a in b if c = 1)\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "f(a for a.b in c = 1)\n" },
    .{ .offsets = .{ 18, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, a for a in b = 1)\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "[a for a in b = 1]\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(lambda: a=1)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(lambda: a = 1)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(lambda: a.b=1)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(a, lambda x: x = 1)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(lambda x=1: x = 2)\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "f(lambda: = 1)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(lambda: lambda: a = 1)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f(a if b else lambda: x = 1)\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "f(a=lambda: x = 1)\n" },
    .{ .offsets = .{ 17, 2, 12, 12, 12, 12, 12, 12 }, .source = "f(lambda: x := y = z)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "(lambda: a = 1)\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "x[lambda: a = 1]\n" },
    .{ .offsets = .{ 8, 8, 4, 4, 7, 7, 7, 7 }, .source = "x = f'a}\n" },
    .{ .offsets = .{ 10, 10, 4, 4, 9, 9, 9, 9 }, .source = "x = f'{a}}\n" },
    .{ .offsets = .{ 9, 9, 4, 4, 7, 7, 7, 7 }, .source = "x = f'a}b\n" },
    .{ .offsets = .{ 10, 10, 4, 4, 4, 4, 4, 4 }, .source = "x = f'a}}b\n" },
    .{ .offsets = .{ 8, 8, 5, 5, 5, 5, 7, 7 }, .source = "x = t'a}\n" },
    .{ .offsets = .{ 10, 10, 5, 5, 5, 5, 9, 9 }, .source = "x = t'{a}}\n" },
    .{
        .offsets = .{ 36, 36, 36, 36, 36, 36, 36, 36 },
        .source = "def f():\n    if a:\n        if b:\n    x = 1\n",
    },
    .{
        .offsets = .{ 44, 44, 44, 44, 44, 44, 44, 44 },
        .source = "def f():\n    if a:\n        if b:\n    # c\n    x = 1\n",
    },
    .{
        .offsets = .{ 24, 24, 24, 24, 24, 24, 24, 24 },
        .source = "def f():\n\tif a:\n\t\tif b:\n\tx = 1\n",
    },
    .{
        .offsets = .{ 37, 37, 37, 37, 37, 37, 37, 37 },
        .source = "def f():\n    if a:\n        if b:\n\x0c    x = 1\n",
    },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "for x y:\n    pass\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "for a b in d: pass\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "for a.b c in d: pass\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "for a, b c: pass\n" },
    .{
        .offsets = .{ 31, 31, 31, 31, 31, 31, 31, 31 },
        .source = "async def f():\n    async for a b in d: pass\n",
    },
    .{ .offsets = .{ 8, 4, 4, 4, 4, 4, 4, 4 }, .source = "for f() b: pass\n" },
    .{ .offsets = .{ 6, 14, 6, 6, 6, 6, 6, 6 }, .source = "for a < b in x: pass\n" },
    .{ .offsets = .{ 6, 15, 6, 6, 6, 6, 6, 6 }, .source = "for a != b in x: pass\n" },
    .{ .offsets = .{ 6, 10, 6, 6, 6, 6, 6, 6 }, .source = "for a not b in x: pass\n" },
    .{ .offsets = .{ 6, 19, 6, 6, 6, 6, 6, 6 }, .source = "for a not in b in x: pass\n" },
    .{ .offsets = .{ 8, 8, 1, 1, 1, 1, 1, 1 }, .source = "f(a=1, b\n" },
    .{ .offsets = .{ 9, 9, 1, 1, 1, 1, 1, 1 }, .source = "f(a=1, b c\n" },
    .{ .offsets = .{ 9, 9, 12, 12, 12, 12, 12, 12 }, .source = "f(a=1, b 'x')\n" },
    .{ .offsets = .{ 9, 9, 15, 15, 15, 15, 15, 15 }, .source = "f(a=1, b 'x', c=2)\n" },
    .{ .offsets = .{ 15, 15, 18, 18, 18, 18, 18, 18 }, .source = "class C(a=1, b 'x'): pass\n" },
    .{
        .offsets = .{ 15, 15, 21, 21, 21, 21, 21, 21 },
        .source = "class C(a=1, b 'x', c=2): pass\n",
    },
    .{ .offsets = .{ 14, 14, 7, 7, 7, 7, 7, 7 }, .source = "class C(a=1, b\n" },
    .{ .offsets = .{ 13, 13, 14, 14, 14, 14, 14, 14 }, .source = "f(a=1, match b)\n" },
    .{ .offsets = .{ 9, 9, 13, 13, 13, 13, 13, 13 }, .source = "f(a=1, _ b, c=2)\n" },
    .{ .offsets = .{ 12, 12, 13, 13, 10, 10, 10, 10 }, .source = "f(a=1, b, c d)\n" },
    .{ .offsets = .{ 12, 12, 13, 13, 10, 10, 10, 10 }, .source = "f(**k, b, c d)\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "f(a=1, match.x b, c=2)\n" },
    .{ .offsets = .{ 9, 9, 18, 18, 18, 18, 18, 18 }, .source = "f(a=1, b 'x', (1 +))\n" },
    .{ .offsets = .{ 9, 9, 15, 15, 15, 15, 15, 15 }, .source = "f(a=1, b 'x', (1 if 2))\n" },
    .{ .offsets = .{ 10, 10, 9, 9, 9, 9, 9, 9 }, .source = "match.x():\n    pass\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "match.x:\n    case 1: pass\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "match = 1:\n    pass\n" },
    .{ .offsets = .{ 9, 9, 8, 8, 8, 8, 8, 8 }, .source = "match, x:\n    pass\n" },
    .{ .offsets = .{ 11, 11, 10, 10, 10, 10, 10, 10 }, .source = "match in x:\n    pass\n" },
    .{ .offsets = .{ 11, 11, 10, 10, 10, 10, 10, 10 }, .source = "match == x:\n    pass\n" },
    .{ .offsets = .{ 10, 10, 9, 9, 9, 9, 9, 9 }, .source = "match % x:\n    pass\n" },
    .{ .offsets = .{ 18, 18, 17, 17, 17, 17, 17, 17 }, .source = "match if x else y:\n    pass\n" },
    .{ .offsets = .{ 15, 15, 14, 14, 14, 14, 14, 14 }, .source = "match not in x:\n    pass\n" },
    .{ .offsets = .{ 9, 9, 8, 8, 8, 8, 8, 8 }, .source = "match *x:\n    pass\n" },
    .{ .offsets = .{ 12, 12, 17, 17, 17, 17, 17, 17 }, .source = "match *x, y:\n    pass\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "match[0] = 1:\n    pass\n" },
    .{ .offsets = .{ 12, 0, 6, 6, 6, 6, 6, 6 }, .source = "match(x) = 1:\n    pass\n" },
    .{ .offsets = .{ 10, 10, 15, 15, 15, 15, 15, 15 }, .source = "match + x:\n    pass\n" },
    .{ .offsets = .{ 10, 10, 15, 15, 15, 15, 15, 15 }, .source = "match - x:\n    pass\n" },
    .{ .offsets = .{ 10, 10, 17, 17, 17, 17, 17, 17 }, .source = "match not x:\n    pass\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = f'''{\n  (yield)}'''\n" },
    .{ .offsets = .{ 17, 17, 12, 12, 12, 12, 12, 12 }, .source = "x = f'''a\n{(yield)}'''\n" },
    .{
        .offsets = .{ 18, 18, 18, 18, 18, 18, 18, 18 },
        .source = "x = f'''a\n{b +\n  (yield)}'''\n",
    },
    .{ .offsets = .{ 6, 25, 16, 16, 16, 16, 16, 16 }, .source = "x = 'q' f'''a\n{(yield)}'''\n" },
    .{
        .offsets = .{ 7, 24, 20, 20, 20, 20, 20, 20 },
        .source = "x = ('q'\n   f'''a\n{(yield)}''')\n",
    },
    .{
        .offsets = .{ 24, 24, 19, 19, 19, 19, 19, 19 },
        .source = "x = f'''a\n{b + f\"{(yield)}\"}'''\n",
    },
    .{
        .offsets = .{ 27, 19, 17, 17, 17, 17, 17, 17 },
        .source = "x = f'''{f\"\"\"a\n{(yield)}\"\"\"}'''\n",
    },
    .{
        .offsets = .{ 28, 21, 21, 21, 23, 23, 23, 23 },
        .source = "x = f'''a\n  {b + f\"\"\"{(yield)\n}\"\"\"}'''\n",
    },
    .{
        .offsets = .{ 21, 21, 19, 19, 19, 19, 19, 19 },
        .source = "x = f'''{\n f\"\"\"a\n{(yield)}\"\"\"}'''\n",
    },
    .{ .offsets = .{ 23, 23, 18, 18, 18, 18, 18, 18 }, .source = "x = f'''a\n{f(a=1, a=2)}'''\n" },
    .{
        .offsets = .{ 20, 12, 20, 20, 20, 20, 20, 20 },
        .source = "x = f'''a\n{f(a=1,\n  a=2)}'''\n",
    },
    .{
        .offsets = .{ 17, 17, 22, 22, 22, 22, 22, 22 },
        .source = "x = f'''a\n{(lambda a, a: 1)}'''\n",
    },
};

test "integer digit limit ordering and juxtaposed huge literal across python 3.8 through 3.15" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const digits: [5000]u8 = @splat('1');
    const paren = "x = " ++ &digits ++ "\ny = )\n";
    const plus = "x = " ++ &digits ++ "\ny = 1 +\n";

    try std.testing.expectEqual(5009, try fixture.reconciled_offset(paren, .py38));
    try std.testing.expectEqual(0, try fixture.reconciled_offset(paren, .py39));
    try std.testing.expectEqual(5009, try fixture.reconciled_offset(paren, .py310));
    try std.testing.expectEqual(5009, try fixture.reconciled_offset(paren, .py315));

    try std.testing.expectEqual(5012, try fixture.reconciled_offset(plus, .py38));
    try std.testing.expectEqual(0, try fixture.reconciled_offset(plus, .py39));
    try std.testing.expectEqual(4, try fixture.reconciled_offset(plus, .py310));
    try std.testing.expectEqual(4, try fixture.reconciled_offset(plus, .py315));

    const quote = "x = " ++ &digits ++ "\ny = 'abc\n";

    try std.testing.expectEqual(5013, try fixture.reconciled_offset(quote, .py38));
    try std.testing.expectEqual(0, try fixture.reconciled_offset(quote, .py39));
    try std.testing.expectEqual(5009, try fixture.reconciled_offset(quote, .py310));
    try std.testing.expectEqual(5009, try fixture.reconciled_offset(quote, .py315));

    const indent = "x = " ++ &digits ++ "\nif x:\npass\n";

    try std.testing.expectEqual(5011, try fixture.reconciled_offset(indent, .py38));
    try std.testing.expectEqual(0, try fixture.reconciled_offset(indent, .py39));
    try std.testing.expectEqual(4, try fixture.reconciled_offset(indent, .py310));
    try std.testing.expectEqual(4, try fixture.reconciled_offset(indent, .py315));

    const juxta = "x 1 + " ++ &digits ++ "\n";

    try std.testing.expectEqual(2, try fixture.reconciled_offset(juxta, .py38));
    try std.testing.expectEqual(2, try fixture.reconciled_offset(juxta, .py39));
    try std.testing.expectEqual(6, try fixture.reconciled_offset(juxta, .py310));
    try std.testing.expectEqual(6, try fixture.reconciled_offset(juxta, .py315));
}

test "cpython 3.8 through 3.15 reconciled error offsets for parser and check fixes" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var mismatches: u32 = 0;

    for (reconciled_matrix_cases) |case| {
        for (reconciled_matrix_versions, 0..) |version, index| {
            const actual_raw = try fixture.reconciled_offset(case.source, version);
            const actual: ?u32 = if (actual_raw == reconciled_none) null else actual_raw;

            if (actual != case.offsets[index]) {
                std.debug.print(
                    "MISMATCH {s} {f}: expected {any}, actual {any}\n",
                    .{
                        @tagName(version),
                        std.zig.fmtString(case.source),
                        case.offsets[index],
                        actual,
                    },
                );

                mismatches += 1;
            }
        }
    }

    try std.testing.expectEqual(0, mismatches);
}

test "deep indentation limit placement across python 3.8 through 3.15" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var buffer: [8192]u8 = undefined;
    var length: usize = 0;

    for (0..100) |depth| {
        @memset(buffer[length .. length + depth], ' ');
        length += depth;

        const header = "if x:\n";

        @memcpy(buffer[length .. length + header.len], header);
        length += header.len;
    }

    const line_start: u32 = @intCast(length);

    for ([_]usize{ 100, 101 }) |extra| {
        var total = length;

        @memset(buffer[total .. total + extra], ' ');
        total += extra;

        const tail = "pass\n";

        @memcpy(buffer[total .. total + tail.len], tail);
        total += tail.len;

        const source = buffer[0..total];
        const line_end: u32 = @intCast(total - 1);

        try std.testing.expectEqual(line_end, try fixture.reconciled_offset(source, .py38));

        for (reconciled_matrix_versions[1..]) |version| {
            try std.testing.expectEqual(line_start, try fixture.reconciled_offset(source, version));
        }

        const kind = fixture.tree.diagnostic_slice()[0].kind;

        try std.testing.expectEqual(.depth_exceeded, kind);
    }
}

test "unicode 17 nfkc normalization aligns identifier duplicates in python 3.15" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const source = "def f(\xEA\x9F\xB1, S): pass\n";

    try std.testing.expectEqual(.complete, try fixture.completion_of(source, .py315));
    try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);
    try std.testing.expectEqual(1, fixture.errors.count());
    try std.testing.expectEqual(CheckKind.duplicate_parameter, fixture.errors.get(0).kind);

    try std.testing.expectEqual(.complete, try fixture.completion_of(source, .py314));
    try std.testing.expect(fixture.tree.diagnostic_slice().len > 0);
}

test "integer digit limit at 3.9 reports column 1 across negation, multiline, and underscores" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const digits: [5000]u8 = @splat('1');
    const negated = "x = -" ++ &digits ++ "\n";
    var separated_buffer: [8806]u8 = undefined;

    @memcpy(separated_buffer[0..4], "x = ");

    for (0..4400) |index| {
        separated_buffer[4 + index * 2] = '1';
        separated_buffer[5 + index * 2] = '_';
    }

    @memcpy(separated_buffer[8804..8806], "1\n");

    try std.testing.expectEqual(5, try fixture.reconciled_offset(negated, .py38));
    try std.testing.expectEqual(0, try fixture.reconciled_offset(negated, .py39));
    try std.testing.expectEqual(5, try fixture.reconciled_offset(negated, .py310));
    try std.testing.expectEqual(5, try fixture.reconciled_offset(negated, .py315));

    const multiline = "if a:\n    x = (1,\n         " ++ &digits ++ ")\n";

    try std.testing.expectEqual(27, try fixture.reconciled_offset(multiline, .py38));
    try std.testing.expectEqual(18, try fixture.reconciled_offset(multiline, .py39));
    try std.testing.expectEqual(27, try fixture.reconciled_offset(multiline, .py310));
    try std.testing.expectEqual(27, try fixture.reconciled_offset(multiline, .py315));

    const separated = &separated_buffer;

    try std.testing.expectEqual(4, try fixture.reconciled_offset(separated, .py38));
    try std.testing.expectEqual(0, try fixture.reconciled_offset(separated, .py39));
    try std.testing.expectEqual(4, try fixture.reconciled_offset(separated, .py310));
    try std.testing.expectEqual(4, try fixture.reconciled_offset(separated, .py315));
}

test "bare generator assignment does not produce invalid assignment target" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const cases = [_][]const u8{
        "f(a for a in b = 1)\n",
        "f(a for a in b if c = 1)\n",
        "f(a for a.b in c = 1)\n",
        "f(x, a for a in b = 1)\n",
    };

    for (cases) |source| {
        for (reconciled_matrix_versions) |version| {
            try std.testing.expectEqual(.complete, try fixture.completion_of(source, version));

            for (fixture.errors.const_slice()) |err| {
                try std.testing.expect(err.kind != .target_assign_invalid);
            }
        }
    }
}

test "promoted parse checks carry check message without found end of file" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const target_source = "x = 1\nf() = 1 2\n";
    var buffer: [256]u8 = undefined;

    try std.testing.expectEqual(6, try fixture.reconciled_offset(target_source, .py312));

    const target_diag = fixture.tree.diagnostic_slice()[0];

    try std.testing.expect(!target_diag.kind.includes_found());

    const target_reason = lex.MalformedReason.of_u8(target_diag.detail).?;
    var target_writer = std.Io.Writer.fixed(&buffer);

    try lex.diagnostic_write(target_reason, target_diag, target_source, &target_writer);
    try std.testing.expectEqualStrings("Invalid assignment target", target_writer.buffered());

    const alias_source = "type X = int\n";

    try std.testing.expectEqual(5, try fixture.reconciled_offset(alias_source, .py310));

    const alias_diag = fixture.tree.diagnostic_slice()[0];

    try std.testing.expect(!alias_diag.kind.includes_found());

    const alias_reason = lex.MalformedReason.of_u8(alias_diag.detail).?;
    var alias_writer = std.Io.Writer.fixed(&buffer);

    try lex.diagnostic_write(alias_reason, alias_diag, alias_source, &alias_writer);
    try std.testing.expectEqualStrings(
        "Cannot use `type` alias statement",
        alias_writer.buffered(),
    );

    const base_kinds = [_]CheckKind{
        .debug_assigned,
        .f_string_debug_nested,
        .f_string_unparenthesized_generator,
        .integer_digits_exceeded,
        .keyword_constant,
        .keyword_repeated,
        .lazy_future_import,
        .target_assign_invalid,
        .target_delete_invalid,
        .type_parameters_empty,
    };

    for (base_kinds) |kind| try expect_promoted_message(kind, &buffer);

    for (std.meta.tags(@FieldType(CheckKind, "type_parameter_bound"))) |bound| {
        try expect_promoted_message(.{ .type_parameter_bound = bound }, &buffer);
    }

    for (std.meta.tags(Feature)) |feature| {
        try expect_promoted_message(.{ .unsupported = feature }, &buffer);
    }
}

fn expect_promoted_message(kind: CheckKind, buffer: []u8) !void {
    assert(buffer.len >= 128);
    assert(kind.message().len > 0);

    var diagnostics: ArrayType(@import("../diagnostic.zig").Diagnostic) = try .init(
        std.testing.allocator,
        4,
    );

    defer diagnostics.deinit(std.testing.allocator);

    var checks: ArrayType(CheckError) = try .init(std.testing.allocator, 4);
    defer checks.deinit(std.testing.allocator);

    const err: CheckError = .{ .kind = kind, .span = .{ .offset = 0, .length = 1 } };

    checks.push(err);
    check_order.reconcile_errors("x\n", &diagnostics, &checks, .py38);

    if (diagnostics.count() == 0) {
        checks.truncate(0);
        checks.push(err);
        check_order.reconcile_errors("x\n", &diagnostics, &checks, .py312);
    }

    try std.testing.expectEqual(1, diagnostics.count());

    const diag = diagnostics.get(0);

    try std.testing.expect(!diag.kind.includes_found());

    const reason = lex.MalformedReason.of_u8(diag.detail).?;
    var writer = std.Io.Writer.fixed(buffer);

    try lex.diagnostic_write(reason, diag, "x\n", &writer);
    try std.testing.expectEqualStrings(kind.message(), writer.buffered());
}

const batch_6a_matrix_cases = [_]ReconciledMatrixCase{
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = [a async b]\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "f(a async b)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = (a async b)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = {a async b}\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "x = [a async def]\n" },
    .{ .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 }, .source = "x = {a: b async c}\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "x = [a async]\n" },
    .{ .offsets = .{ 24, 24, 24, 24, 24, 24, 24, 24 }, .source = "x = [a for b in c async d]\n" },
    .{
        .offsets = .{ 29, 29, 29, 29, 29, 29, 29, 29 },
        .source = "x = [a for b in c if d async e]\n",
    },
    .{ .offsets = .{ 12, 12, 4, 4, 4, 4, 4, 4 }, .source = "x = [a async\n" },
    .{ .offsets = .{ 13, 13, 7, 7, 7, 7, 7, 7 }, .source = "f(a, b async c)\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "x = a async b\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "[a, b async c]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "a[b async c]\n" },
    .{ .offsets = .{ 2, 6, 2, 2, 2, 2, 2, 2 }, .source = "x := 0\n" },
    .{ .offsets = .{ 2, 9, 2, 2, 2, 2, 2, 2 }, .source = "x := f(1)\n" },
    .{ .offsets = .{ 2, 6, 2, 2, 2, 2, 2, 2 }, .source = "x := 0; y = 1\n" },
    .{ .offsets = .{ 2, 7, 2, 2, 2, 2, 2, 2 }, .source = "x := 0 1\n" },
    .{ .offsets = .{ 2, 9, 2, 2, 2, 2, 2, 2 }, .source = "x := 0, 1\n" },
    .{ .offsets = .{ 2, 7, 2, 2, 2, 2, 2, 2 }, .source = "x := y := 0\n" },
    .{ .offsets = .{ 2, 4, 2, 2, 2, 2, 2, 2 }, .source = "x :=\n" },
    .{ .offsets = .{ 5, 9, 5, 5, 5, 5, 5, 5 }, .source = "a, x := 0\n" },
    .{ .offsets = .{ 11, 15, 11, 11, 11, 11, 11, 11 }, .source = "if True: x := 0\n" },
    .{ .offsets = .{ 15, 19, 15, 15, 15, 15, 15, 15 }, .source = "def f():\n    x := 0\n" },
    .{ .offsets = .{ 3, 5, 3, 3, 3, 3, 3, 3 }, .source = "f():=\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "y = x := 0\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "(a + := b)\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = (a + := b)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "[a +:= b]\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(a +:= b)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "(not := b)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "(a. := b)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "(await := b)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "(-:= b)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "(a and := b)\n" },
    .{
        .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 },
        .source = "f(\n    content +:= b\"\\n\"\n)\n",
    },
    .{ .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 }, .source = "if x:\n    y = 1 2\n  )\n" },
    .{
        .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 },
        .source = "if x:\n    y = 1 2\n  z\nw = )\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 },
        .source = "if x:\n    y = 1 2\n  z = 'abc\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 },
        .source = "if x:\n    y = 1 2\n  z = 0b2\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 16, 16, 16, 16, 16 },
        .source = "if x:\n    y = 1 2\n\tz\nw = )\n",
    },
    .{
        .offsets = .{ 29, 14, 14, 14, 14, 14, 14, 14 },
        .source = "if x:\n        f() : 1\n    ].y\n",
    },
    .{ .offsets = .{ 14, 9, 14, 14, 7, 7, 7, 7 }, .source = "x = f\"a}\"\ny = )\n" },
    .{ .offsets = .{ 15, 9, 15, 15, 7, 7, 7, 7 }, .source = "x = f\"a}\"\ny = 1_\n" },
    .{ .offsets = .{ 17, 12, 17, 17, 9, 9, 9, 9 }, .source = "x = f\"{a\\n}\"\ny = )\n" },
    .{
        .offsets = .{ 27, 22, 27, 27, 14, 14, 14, 14 },
        .source = "x = f\"{a:{b:{c:{d}}}}\"\ny = )\n",
    },
    .{ .offsets = .{ 11, 10, 11, 11, 8, 8, 8, 8 }, .source = "x = [f\"a}\"]]\n" },
    .{ .offsets = .{ 11, 11, 4, 4, 9, 9, 9, 9 }, .source = "x = (\nf\"a}\"\n" },
    .{ .offsets = .{ 10, 10, 4, 4, 8, 8, 8, 8 }, .source = "x = {f\"a}\"\n" },
    .{
        .offsets = .{ 29, 29, 12, 12, 18, 18, 18, 18 },
        .source = "level_key = {f\"key}_level{i}\"\n",
    },
    .{ .offsets = .{ 14, 11, 11, 11, 8, 8, 8, 8 }, .source = "x = {f\"a}\" + 1\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 9, 9, 9, 9 }, .source = "x = f\"{a(}\"\ny = 2\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 9, 9, 9, 9 }, .source = "x = f\"{a(}\"\ny = 2\nz = 3\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 9, 9, 9, 9 }, .source = "x = f\"{a(}\"; y = 2\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 9, 9, 9, 9 }, .source = "x = f\"{a[}\"\ny = 2\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 9, 9, 9, 9 }, .source = "x = f\"{(a}\"\ny = 2\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 10, 10, 10, 10 }, .source = "x = f\"{a{}\"\ny = 2\n" },
    .{ .offsets = .{ 4, 11, 11, 11, 9, 9, 9, 9 }, .source = "x = f'{a(}'\ny = 2\n" },
    .{ .offsets = .{ 4, 15, 15, 15, 11, 11, 11, 11 }, .source = "x = f\"\"\"{a(}\"\"\"\ny = 2\n" },
    .{ .offsets = .{ 17, 11, 17, 17, 9, 9, 9, 9 }, .source = "x = f\"{a(}\"\ny = 2)\nz = 3\n" },
    .{
        .offsets = .{ 22, 22, 22, 22, 22, 22, 25, 25 },
        .source = "try:\n    pass\nexcept E, F\n    pass\n",
    },
    .{
        .offsets = .{ 22, 22, 22, 22, 22, 22, 26, 26 },
        .source = "try:\n    pass\nexcept E, F G:\n    pass\n",
    },
    .{
        .offsets = .{ 22, 22, 22, 22, 22, 22, 26, 26 },
        .source = "try:\n    pass\nexcept E, F as e\n    pass\n",
    },
    .{
        .offsets = .{ 22, 22, 22, 22, 22, 22, 26, 26 },
        .source = "try:\n    pass\nexcept E, F as e x:\n    pass\n",
    },
    .{
        .offsets = .{ 20, 20, 20, 23, 23, 23, 26, 26 },
        .source = "try:\n    pass\nexcept* E, F\n    pass\n",
    },
    .{
        .offsets = .{ 22, 22, 21, 21, 21, 21, null, null },
        .source = "try:\n    pass\nexcept E, F:\n    pass\n",
    },
    .{
        .offsets = .{ 22, 22, 21, 21, 21, 21, 21, 21 },
        .source = "try:\n    pass\nexcept E, F as e:\n    pass\n",
    },
    .{
        .offsets = .{ 20, 20, 20, 23, 23, 23, 27, 27 },
        .source = "try:\n    pass\nexcept* E, F as e\n    pass\n",
    },
    .{ .offsets = .{ 17, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__: pass\n" },
    .{ .offsets = .{ 16, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__:\n    pass\n" },
    .{ .offsets = .{ 18, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__:  # c\n    pass\n" },
    .{ .offsets = .{ 18, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__:  \n    pass\n" },
    .{ .offsets = .{ 16, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__(): pass\n" },
    .{ .offsets = .{ 17, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__( ): pass\n" },
    .{ .offsets = .{ 20, 3, 3, 3, 3, 3, 3, 3 }, .source = "@d\nclass __debug__: pass\n" },
    .{ .offsets = .{ 6, 0, 0, 0, 0, 0, 0, 0 }, .source = "class __debug__(A): pass\n" },
    .{ .offsets = .{ 4, 0, 0, 0, 0, 0, 0, 0 }, .source = "def __debug__(): pass\n" },
    .{
        .offsets = .{ 6, 6, 19, 19, 19, 19, 19, 19 },
        .source = "match x:\n    case 1\n        pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case [1, 2]\n        pass\n",
    },
    .{
        .offsets = .{ 6, 6, 24, 24, 24, 24, 24, 24 },
        .source = "match x:\n    case 1 if y\n        pass\n",
    },
    .{ .offsets = .{ 6, 6, 17, 17, 17, 17, 17, 17 }, .source = "match x:\n    case\n" },
    .{ .offsets = .{ 6, 6, 18, 18, 18, 18, 18, 18 }, .source = "match x:\n    case = 1\n" },
    .{ .offsets = .{ 6, 6, 17, 17, 17, 17, 17, 17 }, .source = "match x:\n    case.y\n" },
    .{ .offsets = .{ 6, 6, 20, 20, 20, 20, 20, 20 }, .source = "match x:\n    case a b\n" },
    .{
        .offsets = .{ 6, 6, 42, 42, 42, 42, 42, 42 },
        .source = "match x:\n    case 1:\n        pass\n    case\n",
    },
    .{
        .offsets = .{ 6, 6, 20, 20, 20, 20, 20, 20 },
        .source = "match x:\n    case 1 2:\n        pass\n",
    },
    .{ .offsets = .{ 5, 5, 5, 5, 9, 11, 11, 11 }, .source = "type A[T = *int] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 9, null, null, null }, .source = "type A[T = not x] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 9, null, null, null }, .source = "type A[T = lambda: 1] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 9, 11, 11, 11 }, .source = "type A[T = ] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 13, 15, 15, 15 }, .source = "type Alias[T = *int] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 7, null, null, null }, .source = "type A[T = int] = int\n" },
    .{
        .offsets = .{ 5, 5, 5, 5, 7, null, null, null },
        .source = "type A[T = x if y else z] = int\n",
    },
    .{ .offsets = .{ 5, 5, 5, 5, 7, null, null, null }, .source = "type A[T = a and b] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 7, null, null, null }, .source = "type A[T = (not x)] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 9, 11, 11, 11 }, .source = "type A[T = yield x] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 9, 13, 13, 13 }, .source = "type A[T = a := b] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 11, 13, 13, 13 }, .source = "type A[*Ts = ] = int\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 7, null, null, null }, .source = "type A[*Ts = not x] = int\n" },
    .{ .offsets = .{ 5, 5, 5, null, null, null, null, null }, .source = "C[T, *a][b]\n" },
    .{ .offsets = .{ 2, 4, 2, null, null, null, null, null }, .source = "C[*a][b]\n" },
    .{ .offsets = .{ 9, 9, 9, null, null, null, null, null }, .source = "x = C[T, *a][b]\n" },
    .{ .offsets = .{ 5, 5, 5, null, null, null, null, null }, .source = "C[T, *a]()\n" },
    .{ .offsets = .{ 9, 9, 9, null, null, null, null, null }, .source = "f(C[1:2, *a])\n" },
    .{ .offsets = .{ 8, 8, 8, null, null, null, null, null }, .source = "[C[1:2, *a]]\n" },
    .{ .offsets = .{ 7, 7, 2, null, null, null, null, null }, .source = "f(C[T, *a])\n" },
    .{ .offsets = .{ 7, 7, 2, null, null, null, null, null }, .source = "f(C[T, *a][b])\n" },
    .{ .offsets = .{ 5, 5, 5, null, null, null, null, null }, .source = "C[T, *a].b\n" },
    .{ .offsets = .{ 8, 8, 3, null, null, null, null, null }, .source = "f(*A[b, *b])\n" },
    .{ .offsets = .{ 11, 11, 6, null, null, null, null, null }, .source = "x = [*A[b, *b]]\n" },
    .{ .offsets = .{ 8, 10, 6, null, null, null, null, null }, .source = "x = [*A[*b]]\n" },
    .{ .offsets = .{ 2, 8, 3, null, null, null, null, null }, .source = "A[*A[b, *b, b]]\n" },
    .{ .offsets = .{ 10, 10, 10, null, null, null, null, null }, .source = "f(*A[1:2, *b])\n" },
    .{ .offsets = .{ 4, 6, 4, null, null, null, null, null }, .source = "f(C[*a, 1:2])\n" },
    .{ .offsets = .{ 11, 11, 2, null, null, null, null, null }, .source = "f(1 + C[T, *a])\n" },
    .{ .offsets = .{ 7, 7, 2, null, null, null, null, null }, .source = "f(C[T, *a]())\n" },
    .{ .offsets = .{ 7, 7, 2, null, null, null, null, null }, .source = "f(C[T, *a].b)\n" },
    .{ .offsets = .{ 4, 10, 5, null, null, null, null, null }, .source = "f(A[*A[b, *b]])\n" },
    .{ .offsets = .{ 14, 14, 14, null, null, null, null, null }, .source = "x = [1, *A[b, *b]]\n" },
    .{ .offsets = .{ 11, 11, 6, null, null, null, null, null }, .source = "f(1, *A[b, *b])\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "a b print c\n" },
    .{ .offsets = .{ 2, 2, 8, 8, 8, 8, 8, 8 }, .source = "a b c d print e\n" },
    .{ .offsets = .{ 2, 2, 8, 8, 8, 8, 8, 8 }, .source = "a match b if c\n" },
    .{ .offsets = .{ 6, 6, 8, 8, 8, 8, 8, 8 }, .source = "x = a b print c\n" },
    .{ .offsets = .{ 9, 9, 11, 11, 11, 11, 11, 11 }, .source = "assert a b c if d\n" },
    .{ .offsets = .{ 6, 6, 8, 8, 8, 8, 8, 8 }, .source = "del a b c if d\n" },
    .{
        .offsets = .{ 3, 3, 11, 11, 11, 11, 11, 11 },
        .source = "eq must be true if order is true\n",
    },
    .{
        .offsets = .{ 5, 5, 18, 18, 18, 18, 18, 18 },
        .source = "Test basic remote exec functionality\n",
    },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(x y(z w\nv\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "[x y(z w\nv\n" },
    .{ .offsets = .{ 4, 4, 2, 2, 2, 2, 2, 2 }, .source = "f(x y(z w\nv\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(x y[z w\nv\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(x\ny\n((z1\nw2\nu((z1\nw0\n" },
    .{ .offsets = .{ 3, 3, 4, 4, 4, 4, 4, 4 }, .source = "(x y(z\nv\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(x y(z w\nv)\n" },
    .{ .offsets = .{ 3, 3, 4, 4, 4, 4, 4, 4 }, .source = "(x y(z, w\nv\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(x y(z + w u\nv\n" },
    .{ .offsets = .{ 3, 3, 1, 1, 1, 1, 1, 1 }, .source = "(x\ny(z w\nv\n" },
    .{ .offsets = .{ 3, 3, 0, 0, 0, 0, 0, 0 }, .source = "(x y(z)\nv\n" },
    .{ .offsets = .{ 4, 8, 4, 4, 4, 4, 4, 4 }, .source = "f() := +\n" },
    .{ .offsets = .{ 7, 7, 5, 5, 5, 5, 5, 5 }, .source = "(f() :=)\n" },
    .{ .offsets = .{ 9, 9, 5, 5, 5, 5, 5, 5 }, .source = "(f() := +)\n" },
    .{ .offsets = .{ 2, 4, 2, 2, 2, 2, 2, 2 }, .source = "1 :=\n" },
    .{ .offsets = .{ 4, 0, 7, 7, 7, 7, 7, 7 }, .source = "f() := a if b\n" },
    .{ .offsets = .{ 4, 0, 0, 0, 0, 0, 0, 0 }, .source = "f() := 1 +\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "((a +) := b)\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "(f(1 +) := b)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "([1 +] := b)\n" },
    .{
        .offsets = .{ 22, 22, 22, 22, 22, 22, 26, 26 },
        .source = "try:\n    pass\nexcept E, F as:\n    pass\n",
    },
    .{
        .offsets = .{ 22, 22, 21, 21, 21, 21, null, null },
        .source = "try:\n    pass\nexcept E, F,:\n    pass\n",
    },
    .{ .offsets = .{ 6, 6, 20, 20, 20, 20, 20, 20 }, .source = "match x:\n    case a = 1\n" },
    .{
        .offsets = .{ 6, 6, 19, 19, 19, 19, 19, 19 },
        .source = "match x:\n    case 1\n    pass\n",
    },
    .{ .offsets = .{ 6, 6, 17, 17, 17, 17, 17, 17 }, .source = "match x:\n    case" },
    .{ .offsets = .{ 12, 12, 12, null, null, null, null, null }, .source = "x = {**A[b, *b]}\n" },
    .{ .offsets = .{ 9, 9, 4, null, null, null, null, null }, .source = "f(**A[b, *b])\n" },
    .{ .offsets = .{ 5, 5, 5, null, null, null, null, null }, .source = "A[1, *A[b, *b]]\n" },
    .{ .offsets = .{ 7, 7, 7, null, null, null, null, null }, .source = "f(A[1, *A[b, *b]])\n" },
    .{ .offsets = .{ 2, 10, 2, null, null, null, null, null }, .source = "A[*A[1:2, *b]]\n" },
};

test "cpython 3.8 through 3.15 reconciled matrix for batch 6a issues" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var mismatches: u32 = 0;

    for (batch_6a_matrix_cases) |case| {
        for (reconciled_matrix_versions, 0..) |version, index| {
            const actual_raw = try fixture.reconciled_offset(case.source, version);
            const actual: ?u32 = if (actual_raw == reconciled_none) null else actual_raw;

            if (actual != case.offsets[index]) {
                std.debug.print(
                    "MISMATCH {s} {f}: expected {any}, actual {any}\n",
                    .{
                        @tagName(version),
                        std.zig.fmtString(case.source),
                        case.offsets[index],
                        actual,
                    },
                );

                mismatches += 1;
            }
        }
    }

    try std.testing.expectEqual(0, mismatches);
}

test "missing block at dedent keeps expected_block over later token error" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    const cases = [_]struct { offset: u32, source: []const u8 }{
        .{ .offset = 19, .source = "def f():\n    if x:\n, y\n" },
        .{ .offset = 19, .source = "def f():\n    if x:\n= y\n" },
        .{ .offset = 26, .source = "class A:\n    def f(self):\n. y\n" },
        .{ .offset = 21, .source = "def f():\n    with a:\n: y\n" },
        .{ .offset = 19, .source = "def f():\n    if x:\nelse:\n    pass\n" },
        .{ .offset = 19, .source = "def f():\n    if x:\ny\n" },
        .{ .offset = 36, .source = "def f():\n    if x:\n        if y:\n    , z\n" },
    };

    for (cases) |case| {
        for (reconciled_matrix_versions) |version| {
            const offset = try fixture.reconciled_offset(case.source, version);
            const diag = fixture.tree.diagnostic_slice()[0];

            try std.testing.expectEqual(case.offset, offset);
            try std.testing.expectEqual(
                @import("../diagnostic.zig").Diagnostic.Kind.expected_block,
                diag.kind,
            );
        }
    }

    const misindented = "def f():\n    if x:\n  y\n";

    for (reconciled_matrix_versions) |version| {
        const offset = try fixture.reconciled_offset(misindented, version);
        const diag = fixture.tree.diagnostic_slice()[0];

        try std.testing.expectEqual(22, offset);
        try std.testing.expect(
            diag.kind != @import("../diagnostic.zig").Diagnostic.Kind.expected_block,
        );
    }
}

test "with statement block nesting reports with header before 3.12" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, error_count_max_default);
    defer fixture.deinit();

    var plain_buffer: [512]u8 = undefined;
    var plain_w: std.Io.Writer = .fixed(&plain_buffer);

    try plain_w.writeAll("def f():\n    with ");

    for (0..21) |i| {
        if (i > 0) try plain_w.writeAll(", ");

        try plain_w.print("a as a{d}", .{i});
    }

    try plain_w.writeAll(": pass\n");

    const plain = plain_w.buffered();

    for ([_]PythonVersion{ .py39, .py310, .py311 }) |version| {
        try std.testing.expectEqual(13, try fixture.reconciled_offset(plain, version));
    }

    try std.testing.expectEqual(reconciled_none, try fixture.reconciled_offset(plain, .py312));

    var async_buffer: [512]u8 = undefined;
    var async_w: std.Io.Writer = .fixed(&async_buffer);

    try async_w.writeAll("async def f():\n    async with ");

    for (0..21) |i| {
        if (i > 0) try async_w.writeAll(", ");

        try async_w.writeAll("a");
    }

    try async_w.writeAll(": pass\n");

    const async_with = async_w.buffered();

    for ([_]PythonVersion{ .py39, .py310, .py311 }) |version| {
        try std.testing.expectEqual(19, try fixture.reconciled_offset(async_with, version));
    }

    for ([_]PythonVersion{ .py312, .py313, .py314, .py315 }) |version| {
        try std.testing.expectEqual(90, try fixture.reconciled_offset(async_with, version));
    }
}

test "names past 2048 bytes compare, mangle, and bind by their normal form" {
    const tail: [2_100]u8 = @splat('b');
    const composed = "\u{e9}" ++ tail;
    const decomposed = "e\u{301}" ++ tail;
    const marks_above: [300][4]u8 = @splat("\u{300}\u{316}".*);
    const marks_below: [300][4]u8 = @splat("\u{316}\u{300}".*);
    const above = "a" ++ std.mem.asBytes(&marks_above);
    const below = "a" ++ std.mem.asBytes(&marks_below);

    for ([_][]const u8{
        "def f(" ++ above ++ ", " ++ below ++ "): pass\n",
        "def f(" ++ composed ++ ", " ++ decomposed ++ "): pass\n",
        "class C:\n    def f(self, __" ++ composed ++ ", _C__" ++ decomposed ++ "): pass\n",
        "class C:\n    g = lambda _\u{ff3f}" ++ composed ++ ", _C__" ++ decomposed ++ ": 0\n",
        "class " ++ composed ++ ":\n    def f(self, __x, _" ++ decomposed ++ "__x): pass\n",
        "class _\u{ff3f}" ++ composed ++ ":\n    def f(self, __x, _" ++ decomposed ++
            "__x): pass\n",
    }) |source| {
        try kinds_expect(source, .py38, &.{.duplicate_parameter});
        try kinds_expect(source, .py315, &.{.duplicate_parameter});
    }

    for ([_][]const u8{
        "def f(" ++ above ++ ", " ++ below ++ "\u{300}): pass\n",
        "class C:\n    def f(self, " ++ composed ++ ", x): pass\n",
        "class C:\n    def f(self, __" ++ composed ++ "__, _C__" ++ decomposed ++ "__): pass\n",
        "class " ++ composed ++ ":\n    def f(self, __x, _" ++ decomposed ++ "c__x): pass\n",
        "def f():\n    [(" ++ composed ++ " := 1) for x in y]\n",
    }) |source| {
        try kinds_expect(source, .py38, &.{});
        try kinds_expect(source, .py315, &.{});
    }

    const walrus = "[(" ++ composed ++ " := 1) for " ++ decomposed ++ " in y]\n";
    const global = "class C:\n    __" ++ composed ++ " = 1\n    global _C__" ++ decomposed ++ "\n";
    const nonlocal = "def o():\n    _" ++ composed ++ "__x = 1\n    class " ++ decomposed ++
        ":\n        def f(self):\n            nonlocal __x\n";

    try kinds_expect(walrus, .py38, &.{.walrus_rebinds_comprehension_variable});
    try kinds_expect(walrus, .py315, &.{.walrus_rebinds_comprehension_variable});
    try kinds_expect(global, .py38, &.{.global_after_use});
    try kinds_expect(global, .py315, &.{.global_after_use});
    try kinds_expect(nonlocal, .py38, &.{});
    try kinds_expect(nonlocal, .py315, &.{});

    const walrus_mangled = "class " ++ composed ++ ":\n    def f(self):\n        global _" ++
        decomposed ++ "__x\n        [(__x := 1) for x in y]\n";

    try kinds_expect(walrus_mangled, .py310, &.{.nonlocal_without_binding});
    try kinds_expect(walrus_mangled, .py311, &.{});
}

test "a bare await marks its scope as a coroutine as in cpython" {
    const versions = std.enums.values(PythonVersion);
    const comprehension = "[await x for y in z]\nawait w\n";
    const nested = "class A:\n    [x async for x in y]\n    await w\n";
    const lone = "[await x for y in z]\n(await w for y in z)\nlambda: await w\n";
    const asynchronous = "[await x for y in z]\nasync def f(): await w\n";
    const returned = "def f():\n    return 1\n    yield 2\n    await x\n";
    const inlined = "def f():\n    return x\n    yield\n    [await x for y in z]\n";
    const bare = "def f():\n    return\n    yield 2\n    await x\n";
    const managed = "def f():\n    return 1\n    yield 2\n    async with a: pass\n";
    const outer = "def f():\n    return 1\n    yield 2\n    def g(): await x\n";

    for (versions) |version| {
        const is_dropped = !version.at_least(.py311);
        const is_returned = !version.at_least(.py314);

        try location_expect_first(comprehension, version, if (is_dropped) 21 else 0);
        try location_expect_first(nested, version, if (is_dropped) 38 else 13);
        try location_expect_first(lone, version, 0);
        try location_expect_first(asynchronous, version, 0);
        try location_expect_first(returned, version, if (is_returned) 13 else 38);

        const is_inlined = version.at_least(.py311) and is_returned;
        const offset_inlined: u32 = if (version.at_least(.py310)) 36 else 0;

        try location_expect_first(inlined, version, if (is_inlined) 13 else offset_inlined);
        try location_expect_first(bare, version, 36);
        try location_expect_first(managed, version, 38);
        try location_expect_first(outer, version, 47);
    }
}

test "a full table keeps the errors cpython raises first" {
    const breaks: [1_024][6]u8 = @splat("break\n".*);
    const lead = std.mem.asBytes(&breaks);

    for (std.enums.values(PythonVersion)) |version| {
        const parameter: u32 = if (version.at_least(.py310)) lead.len + 9 else lead.len;

        try location_expect_first(lead, version, 0);
        try location_expect_first(lead ++ "def g():\n    nonlocal q\n", version, lead.len + 13);
        try location_expect_first(lead ++ "break\ndef g(a, a): pass\n", version, parameter + 6);
        try location_expect_first(lead ++ "def g(a, a): pass\n" ++ lead, version, parameter);
        try location_expect_first(
            lead ++ "def g():\n    x = 1\n    global x\n",
            version,
            lead.len + 23,
        );
    }
}

test "wide patterns and parameter lists find each repeat as narrow ones do" {
    const cases = [_]struct { kind: ?CheckKind, source: []const u8 }{
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 1: _, 1.0: _}:\n        pass\n",
        },
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 0: _, -0.0: _}:\n        pass\n",
        },
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 0: _, False: _}:\n        pass\n",
        },
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 'a': _, '\\x61': _}:\n        pass\n",
        },
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 1j: _, 0+1j: _}:\n        pass\n",
        },
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 0x64: _, 1: _}:\n        pass\n",
        },
        .{
            .kind = .pattern_key_repeated,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, None: _, None: _}:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 1: _, '1': _}:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 'a': _, b'a': _}:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 9007199254740993: _, 9007199254740992.0: _}:\n     " ++
                "   pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, y.z: _, y.z: _}:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case {100: _, 101: _, 102: _, 103: _, 104: _, 105: _, " ++
                "106: _, 107: _, 108: _, 109: _, 110: _, 111: _, 112: _, 113: _, 114: " ++
                "_, 115: _, 116: _, 1: _, 2: _}:\n        pass\n",
        },
        .{
            .kind = .pattern_attribute_repeated,
            .source = "match x:\n    case C(a0=_, a1=_, a2=_, a3=_, a4=_, a5=_, a6=_, a7=_, " ++
                "a8=_, a9=_, a10=_, a11=_, a12=_, a13=_, a14=_, a15=_, a16=_, a3=_):\n " ++
                "       pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case C(a0=_, a1=_, a2=_, a3=_, a4=_, a5=_, a6=_, a7=_, " ++
                "a8=_, a9=_, a10=_, a11=_, a12=_, a13=_, a14=_, a15=_, a16=_, b=_):\n  " ++
                "      pass\n",
        },
        .{
            .kind = .pattern_attribute_repeated,
            .source = "match x:\n    case C(a0=_, a1=_, a2=_, a3=_, a4=_, a5=_, a6=_, a7=_, " ++
                "a8=_, a9=_, a10=_, a11=_, a12=_, a13=_, a14=_, a15=_, a16=_, é=_, " ++
                "é=_):\n        pass\n",
        },
        .{
            .kind = .pattern_name_repeated,
            .source = "match x:\n    case [a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, " ++
                "a12, a13, a14, a15, a16, a5]:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case [a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, " ++
                "a12, a13, a14, a15, a16, b]:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case [a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, " ++
                "a12, a13, a14, a15, a16, _, _]:\n        pass\n",
        },
        .{
            .kind = .pattern_name_repeated,
            .source = "match x:\n    case [a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, " ++
                "a12, a13, a14, a15, a16, é, é]:\n        pass\n",
        },
        .{
            .kind = null,
            .source = "match x:\n    case [a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, " ++
                "a12, a13, a14, a15, a16] | [a16, a15, a14, a13, a12, a11, a10, a9, " ++
                "a8, a7, a6, a5, a4, a3, a2, a1, a0]:\n        pass\n",
        },
        .{
            .kind = .pattern_alternatives_differ,
            .source = "match x:\n    case [a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, " ++
                "a12, a13, a14, a15, a16] | [a16, a15, a14, a13, a12, a11, a10, a9, " ++
                "a8, a7, a6, a5, a4, a3, a2, a1, a0, b]:\n        pass\n",
        },
        .{
            .kind = .pattern_name_repeated,
            .source = "match x:\n    case [[a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, " ++
                "a11, a12, a13, a14, a15, a16], ([a0, a1, a2, a3, a4, a5, a6, a7, a8, " ++
                "a9, a10, a11, a12, a13, a14, a15, a16] | [a16, a15, a14, a13, a12, " ++
                "a11, a10, a9, a8, a7, a6, a5, a4, a3, a2, a1, a0])]:\n        pass\n",
        },
        .{
            .kind = .type_parameter_duplicate,
            .source = "def f[T0, T1, T2, T3, T4, T5, T6, T7, T8, T9, T10, T11, T12, T13, " ++
                "T14, T15, T16, T5](): pass\n",
        },
        .{
            .kind = null,
            .source = "def f[T0, T1, T2, T3, T4, T5, T6, T7, T8, T9, T10, T11, T12, T13, " ++
                "T14, T15, T16, S](): pass\n",
        },
        .{
            .kind = .type_parameter_duplicate,
            .source = "def f[T0, T1, T2, T3, T4, T5, T6, T7, T8, T9, T10, T11, T12, T13, " ++
                "T14, T15, T16, é, é](): pass\n",
        },
    };

    for (cases) |held| {
        const expected: []const CheckKind = if (held.kind) |kind| &.{kind} else &.{};

        try kinds_expect(held.source, .py312, expected);
        try kinds_expect(held.source, .py315, expected);
    }
}

comptime {
    _ = @import("parity_test.zig");
}

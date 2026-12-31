const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Category = @import("category.zig").Category;
const Front = @import("front.zig").Front;
const Language = @import("language.zig").Language;
const Capacity = @import("front.zig").Front.Capacity;
const Options = @import("front.zig").Front.Options;
const Parameter = @import("view.zig").View.Parameter;
const Scratch = @import("front.zig").Front.Scratch;
const Span = @import("../stdx.zig").bounded.Span;
const Token = @import("token.zig");
const View = @import("view.zig").View;
const parameter_count_max = @import("view.zig").parameter_count_max;
const python = @import("grammars.zig").python;
const rust = @import("grammars.zig").rust;

const Built = struct {
    front: Front,
    scratch: Scratch,
    source: []const u8,

    fn init(built: *Built, language: Language, source: []const u8) !void {
        const gpa = std.testing.allocator;

        assert(source.len <= std.math.maxInt(u32));
        assert(language != .css);

        built.source = source;

        try built.scratch.init(gpa, &capacity_test, .initOne(language));
        errdefer built.scratch.deinit(gpa);

        try built.front.init(gpa, &capacity_test, language);
        errdefer built.front.deinit(gpa);

        try built.front.parse(&built.scratch, .of(language), source, &options_test);
    }

    fn deinit(built: *Built) void {
        const gpa = std.testing.allocator;

        assert(built.front.tokens().len <= capacity_test.token_count_max);
        assert(built.source.len <= std.math.maxInt(u32));

        built.front.deinit(gpa);
        built.scratch.deinit(gpa);
        built.* = undefined;
    }

    fn count(built: *const Built) u32 {
        const node_count = built.front.node_count();

        assert(node_count > 0);
        assert(built.front.outcome.? == .complete);
        assert(node_count <= capacity_test.node_count_max);

        return node_count;
    }

    fn first(built: *const Built, category: Category) View {
        assert(category != .other);

        const positions = built.index_of(category);

        assert(positions.len > 0);
        assert(positions[0] < built.count());

        return built.view(positions[0]);
    }

    fn index_of(built: *const Built, category: Category) []const u32 {
        assert(category != .other);

        const positions = built.front.nodes_of(category);

        assert(positions.len <= built.count());
        if (positions.len > 0) assert(positions[positions.len - 1] < built.count());

        return positions;
    }

    fn nth(built: *const Built, category: Category, ordinal: u32) View {
        assert(category != .other);

        const positions = built.index_of(category);

        assert(ordinal < positions.len);
        assert(positions[ordinal] < built.count());

        return built.view(positions[ordinal]);
    }

    fn text_at(built: *const Built, position: u32) []const u8 {
        const held = built.tokens();

        assert(position < held.len);
        assert(held[position].end() <= built.source.len);

        return held[position].text(built.source);
    }

    fn tokens(built: *const Built) []const Token {
        const held = built.front.tokens();

        assert(held.len > 0);
        assert(held.len <= capacity_test.token_count_max);

        return held;
    }

    fn view(built: *const Built, node: u32) View {
        assert(node < built.count());

        const held = built.front.view(node).?;

        assert(held.index() == node);

        return held;
    }
};

const Fixture = struct {
    directory: []const u8,
    extension: []const u8,
    language: Language,
};

const fixtures = [_]Fixture{
    .{ .directory = "tests/fixtures/go", .extension = ".go", .language = .go },
    .{ .directory = "tests/fixtures/javascript", .extension = ".js", .language = .javascript },
    .{ .directory = "tests/fixtures/odin", .extension = ".odin", .language = .odin },
    .{ .directory = "tests/fixtures/python", .extension = ".py", .language = .python },
    .{ .directory = "tests/fixtures/rust", .extension = ".rs", .language = .rust },
    .{ .directory = "tests/fixtures/typescript", .extension = ".ts", .language = .typescript },
    .{ .directory = "tests/fixtures/zig", .extension = ".zig", .language = .zig },
};

const fixture_bytes_max = 1 << 20;
const fixture_count_max = 1 << 8;

const capacity_test: Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 18,
    .node_count_max = 1 << 16,
    .semantic = .{
        .binding_count_max = 1 << 12,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 12,
        .scope_count_max = 1 << 10,
    },
    .tag_count_max = 1 << 10,
    .token_count_max = 1 << 16,
};

const options_test: Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = .empty,
};

const source_javascript = "import { join } from \"path\";\n\nclass Held {\n" ++
    "  constructor(one, two = 2, ...rest) {\n    this.items.push(one);\n  }\n}\n\n" ++
    "const value = 1;\n";

const source_nested_rust = "fn outer(a: u32) -> u32 {\n    let held = |b: u32| b + a;\n\n" ++
    "    match a {\n        0 => 1,\n        _ => held(2),\n    }\n}\n";

fn ancestor_climbed(view: View, wanted: Category) ?u32 {
    assert(view.index() < view.node_count());
    assert(wanted != .other);

    var above = view.ancestors();

    for (0..above.remaining) |_| {
        const held = above.next() orelse return null;
        if (held.category() == wanted) return held.index();
    }

    return null;
}

fn boundary_climbed(view: View, wanted: Category) ?u32 {
    assert(view.index() < view.node_count());
    assert(View.boundary_categories.contains(wanted));

    var above = view.boundary_above();

    for (0..view.index()) |_| {
        const held = above orelse return null;

        assert(held.index() < view.index());

        if (held.category() == wanted) return held.index();

        above = held.boundary_above();
    }

    return null;
}

fn calls_answer(name: []const u8, built: *const Built) !void {
    assert(name.len > 0);
    assert(built.count() > 0);

    for (built.index_of(.call)) |position| {
        const call = built.view(position).as_call() orelse return error.CallUncast;

        if (call.callee() == null) {
            if (call.name_token() == null) return error.CallUnnamed;
        }

        _ = call.receiver();
        _ = call.arguments().count();
    }
}

fn clauses_expect(
    built: *const Built,
    statement: View.Statement,
    expected: []const []const u8,
) !void {
    assert(built.count() > 0);
    assert(statement.view.index() < built.count());

    var clauses = statement.clauses();

    try std.testing.expectEqual(expected.len, clauses.count());

    for (expected) |wanted| {
        const clause = clauses.next() orelse return error.ClauseMissing;

        try std.testing.expectEqualStrings(wanted, clause.text(built.source));
    }

    const rest = clauses.next();

    try std.testing.expectEqual(null, rest);
}

fn declarations_answer(built: *const Built) !void {
    assert(built.count() > 0);
    assert(built.tokens().len > 0);

    for (built.index_of(.declaration)) |position| {
        const held = built.view(position);

        if (held.as_declaration()) |declaration| {
            _ = declaration.names().count();
            _ = declaration.type_of();
            _ = declaration.value();
            _ = declaration.is_constant();
        }

        if (held.as_field()) |field| {
            _ = field.name_token();
            _ = field.type_of();
        }
    }

    for (built.index_of(.@"struct")) |position| {
        const container = built.view(position).as_container() orelse continue;

        _ = container.name_token();
        _ = container.fields().count();
        _ = container.members().count();
    }

    try imports_answer(built);
}

fn every_node_answers(name: []const u8, built: *const Built) !void {
    assert(name.len > 0);
    assert(built.source.len > 0);

    for (0..built.count()) |node| {
        const held = built.view(@intCast(node));

        try std.testing.expectEqual(node, held.index());
        try std.testing.expect(held.token_start() <= held.token_end());

        if (held.as_statement()) |statement| {
            _ = statement.header();
            _ = statement.body();
            _ = statement.clauses().count();
        }

        if (held.as_constant()) |constant| _ = constant.literal_class(built.source);
    }

    assert(built.view(0).parent() == null);
}

fn fixture_answers(gpa: std.mem.Allocator, fixture: *const Fixture, path: []const u8) !void {
    const io = std.testing.io;

    assert(path.len > 0);
    assert(std.mem.endsWith(u8, path, fixture.extension));

    const source = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(fixture_bytes_max));
    defer gpa.free(source);

    var built: Built = undefined;

    try built.init(fixture.language, source);
    defer built.deinit();

    try functions_answer(path, &built);
    try calls_answer(path, &built);
    try declarations_answer(&built);
    try every_node_answers(path, &built);
    try covering_answers(&built);
    _ = try generics_answer(&built);
    try siblings_answer(&built);
}

fn fixtures_answer(gpa: std.mem.Allocator, fixture: *const Fixture) !u32 {
    assert(fixture.directory.len <= std.math.maxInt(u32));

    const io = std.testing.io;
    var directory = try std.Io.Dir.cwd().openDir(io, fixture.directory, .{ .iterate = true });
    defer directory.close(io);

    var walker = try directory.walk(gpa);
    defer walker.deinit();

    var found: u32 = 0;

    for (0..fixture_count_max * 16) |_| {
        const entry = try walker.next(io) orelse break;
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.basename, fixture.extension)) continue;

        found += 1;

        assert(found <= fixture_count_max);

        const path = try std.Io.Dir.path.join(gpa, &.{ fixture.directory, entry.path });
        defer gpa.free(path);

        try fixture_answers(gpa, fixture, path);
    }

    assert(found <= fixture_count_max);

    return found;
}

fn function_at(built: *const Built, needle: []const u8) View.Function {
    assert(built.count() > 0);
    assert(needle.len > 0);

    const start = offset_of(&.{ .needle = needle, .source = built.source });

    for (0..built.count()) |position| {
        const held = built.view(@intCast(position));
        if (held.span().offset != start) continue;

        const function = held.as_function() orelse continue;

        assert(function.view.index() == position);

        return function;
    }

    std.debug.panic("the tree holds no function at {s}", .{needle});
}

fn functions_answer(name: []const u8, built: *const Built) !void {
    assert(name.len > 0);
    assert(built.count() > 0);

    for (built.index_of(.function)) |position| {
        const function = built.view(position).as_function() orelse return error.FunctionUncast;

        try std.testing.expect(function.parameters().count() <= parameter_count_max);

        var parameters = function.parameters();

        for (0..parameter_count_max) |_| {
            const parameter = parameters.next() orelse break;
            const token = parameter.name orelse continue;

            switch (built.tokens()[token].kind) {
                .identifier, .keyword => {},
                else => return error.ParameterNameUnworded,
            }
        }

        _ = function.body();
        _ = function.returns();
        _ = function.receiver();
        _ = function.parameter_nodes().count();
    }
}

fn imports_answer(built: *const Built) !void {
    const gpa = std.testing.allocator;
    var segments: ArrayType(Span) = try .init(gpa, 64);
    defer segments.deinit(gpa);

    assert(segments.capacity() == 64);
    assert(built.count() > 0);

    for (built.index_of(.import)) |position| {
        const import = built.view(position).as_import() orelse continue;

        import.segments(&segments) catch |err| switch (err) {
            error.Truncated => {},
        };

        _ = import.is_wildcard();
    }
}

fn names_expect(built: *const Built, held: View, expected: []const []const u8) !void {
    assert(held.index() < held.node_count());

    const declaration = held.as_declaration().?;
    var names = declaration.names();

    assert(expected.len > 0);
    assert(expected.len < parameter_count_max);

    for (expected) |text| {
        const position = names.next() orelse return error.NameMissing;

        try std.testing.expectEqualStrings(text, built.text_at(position));
    }

    const rest = names.next();

    try std.testing.expectEqual(null, rest);
}

fn nth_declaration(built: *const Built, category: Category, ordinal: u32) ?View {
    var seen: u32 = 0;

    assert(ordinal < parameter_count_max);
    assert(category != .other);
    assert(built.count() > 0);

    for (built.index_of(category)) |position| {
        const held = built.view(position);
        if (held.as_declaration() == null) continue;
        if (seen == ordinal) return held;

        seen += 1;
    }

    return null;
}

const NeedleSearch = struct {
    needle: []const u8,
    source: []const u8,
};

fn offset_of(search: *const NeedleSearch) u32 {
    assert(search.source.len <= std.math.maxInt(u32));
    assert(search.needle.len > 0);

    const at = std.mem.find(u8, search.source, search.needle).?;

    assert(at + search.needle.len <= search.source.len);

    return @intCast(at);
}

fn operation_first(built: *const Built) View.Operation {
    assert(built.count() > 0);
    assert(built.source.len > 0);

    for (0..built.count()) |position| {
        const held = built.view(@intCast(position));
        const operation = held.as_operation() orelse continue;

        assert(operation.view.index() == position);

        return operation;
    }

    std.debug.panic("the tree holds no operation", .{});
}

fn operators_expect(
    built: *const Built,
    operation: View.Operation,
    expected: []const []const u8,
) !void {
    assert(built.count() > 0);
    assert(operation.view.index() < built.count());
    assert(expected.len > 0);

    var operators = operation.operator_tokens();

    try std.testing.expectEqual(expected.len, operators.count());

    for (expected) |wanted| {
        const position = operators.next() orelse return error.OperatorMissing;

        try std.testing.expectEqualStrings(wanted, built.text_at(position));
    }

    const rest = operators.next();

    try std.testing.expectEqual(null, rest);
}

fn parameters_collect(function: anytype, out: []Parameter) u32 {
    comptime assert(@hasDecl(@TypeOf(function), "parameters"));

    var parameters = function.parameters();
    var total: u32 = 0;

    assert(out.len > 0);

    for (0..out.len + 1) |_| {
        const parameter = parameters.next() orelse break;

        assert(total < out.len);

        out[total] = parameter;
        total += 1;
    }

    assert(total <= out.len);

    return total;
}

fn covering_answers(built: *const Built) !void {
    assert(built.count() > 0);
    assert(built.tokens().len > 0);

    const root = built.view(0);
    var random: std.Random.DefaultPrng = .init(built.count());

    for (built.tokens(), 0..) |token, position| {
        const reach = random.random().uintLessThan(u64, 8);
        const last = built.tokens()[@min(position + reach, built.tokens().len - 1)];
        const wanted: Span = .between(.{ .start = token.offset, .stop = last.end() });
        if (wanted.length == 0) continue;

        const expected = covering_scan(root, wanted);
        const found = root.covering(wanted);

        try std.testing.expectEqual(expected == null, found == null);
        if (expected) |held| try std.testing.expectEqual(held.index(), found.?.index());

        try child_answers(built.view(random.random().uintLessThan(u32, built.count())), wanted);
        try child_answers(expected orelse root, wanted);
    }
}

fn child_answers(view: View, wanted: Span) !void {
    assert(view.index() < view.node_count());
    assert(wanted.length > 0);

    var current = view;

    for (0..view.index() + 1) |_| {
        const expected = child_scan(current, wanted);
        const found = current.child_covering(wanted);

        try std.testing.expectEqual(expected == null, found == null);
        if (expected) |held| try std.testing.expectEqual(held.index(), found.?.index());

        current = current.parent() orelse return;
    }

    unreachable;
}

fn child_scan(view: View, wanted: Span) ?View {
    assert(view.index() < view.node_count());
    assert(wanted.length > 0);

    var children = view.children();

    for (0..children.remaining) |_| {
        const child = children.next() orelse return null;
        const held = child.span();
        const holds = held.offset <= wanted.offset and held.end() >= wanted.end();
        if (holds) return child;
    }

    return null;
}

fn covering_scan(root: View, wanted: Span) ?View {
    assert(root.index() == 0);
    assert(wanted.length > 0);

    const held = root.span();
    const outside = held.offset > wanted.offset or held.end() < wanted.end();
    if (outside) return null;

    var current = root;

    for (0..root.node_count()) |_| {
        current = child_scan(current, wanted) orelse return current;
    }

    unreachable;
}

fn generics_answer(built: *const Built) !u32 {
    assert(built.count() > 0);
    assert(built.tokens().len > 0);

    var list_count: u32 = 0;

    for (0..built.count()) |node| {
        switch (built.view(@intCast(node))) {
            .javascript => |held| list_count += try generics_match(held, .type_parameters),
            .python => |held| list_count += try generics_match(held, .type_params),
            .rust => |held| list_count += try generics_match(held, .generics),
            .go, .odin, .zig => return 0,
        }
    }

    assert(list_count < built.count());

    return list_count;
}

fn generics_match(held: anytype, wanted: @TypeOf(held.kind())) !u32 {
    assert(held.node < held.tree.count());
    assert(wanted.is_node());

    var lists = held.children_of(wanted);
    const found = held.child_first_of(wanted);

    const expected = lists.next() orelse {
        try std.testing.expectEqual(null, found);

        return 0;
    };

    try std.testing.expectEqual(expected.node, (found orelse return error.ListMissing).node);

    return 1;
}

fn siblings_answer(built: *const Built) !void {
    assert(built.count() > 0);
    assert(built.view(0).parent() == null);

    for (0..built.count()) |node| {
        const held = built.view(@intCast(node));
        var attribute_count: u32 = 0;
        var child_last: ?View = null;
        var children = held.children();
        var previous: ?View = null;

        for (0..children.remaining) |_| {
            child_last = children.next() orelse break;
        }

        const found_last = held.child_last();

        try std.testing.expectEqual(child_last == null, found_last == null);

        if (child_last) |expected| {
            try std.testing.expectEqual(expected.index(), found_last.?.index());
        }

        if (held.parent()) |parent| {
            var siblings = parent.children();

            for (0..siblings.remaining) |_| {
                const sibling = siblings.next() orelse break;
                if (sibling.index() == held.index()) break;

                attribute_count = if (sibling.category() == .attribute) attribute_count + 1 else 0;
                previous = sibling;
            }
        }

        const found = held.sibling_previous();

        try std.testing.expectEqual(previous == null, found == null);

        if (previous) |expected| {
            try std.testing.expectEqual(expected.index(), found.?.index());
            try std.testing.expectEqual(held.index(), expected.sibling_next().?.index());
        }

        if (child_last) |child| try std.testing.expect(child.sibling_next() == null);

        var attributes = held.attributes_before();
        var last: ?View = null;

        try std.testing.expectEqual(attribute_count, attributes.count());

        for (0..attribute_count) |_| {
            const attribute = attributes.next() orelse return error.AttributeMissing;

            try std.testing.expectEqual(.attribute, attribute.category());

            last = attribute;
        }

        if (last) |attribute| try std.testing.expectEqual(found.?.index(), attribute.index());

        const after = attributes.next();

        try std.testing.expect(after == null);
    }
}

fn statement_at(built: *const Built, needle: []const u8) View.Statement {
    assert(built.count() > 0);
    assert(needle.len > 0);

    const start = offset_of(&.{ .needle = needle, .source = built.source });

    for (0..built.count()) |position| {
        const held = built.view(@intCast(position));
        if (held.span().offset != start) continue;

        const statement = held.as_statement() orelse continue;

        assert(statement.view.index() == position);

        return statement;
    }

    std.debug.panic("the tree holds no statement at {s}", .{needle});
}

test "a go function reads its name parameters receiver and body" {
    const source = "package main\n\nfunc (s *Server) Run(one, two int, three string) error {\n" ++
        "\treturn nil\n}\n";

    var built: Built = undefined;

    try built.init(.go, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("Run", built.text_at(held.name_token().?));
    try std.testing.expectEqual(3, parameter_count);
    try std.testing.expectEqualStrings("one", built.text_at(parameters[0].name.?));
    try std.testing.expectEqualStrings("two", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("three", built.text_at(parameters[2].name.?));
    try std.testing.expectEqualStrings("int", parameters[1].type_of.?.text(source));
    try std.testing.expect(held.receiver() != null);
    try std.testing.expect(held.body() != null);
    try std.testing.expectEqualStrings("error", held.returns().?.text(source));
}

test "a go function returns the list behind its parameters and never its type parameters" {
    const Case = struct {
        returns: ?[]const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .returns = null, .source = "package p\n\nfunc f(a int) {}\n" },
        .{ .returns = "[]int", .source = "package p\n\nfunc f(a int) []int { return nil }\n" },
        .{ .returns = "[2]int", .source = "package p\n\nfunc f(a int) (r [2]int) { return }\n" },
        .{ .returns = null, .source = "package p\n\nfunc f[T any](a T) {}\n" },
        .{ .returns = "[]T", .source = "package p\n\nfunc f[T any](a T) []T { return nil }\n" },
        .{ .returns = null, .source = "package p\n\nfunc (s *S[T]) f(a []T) {}\n" },
        .{ .returns = "[]T", .source = "package p\n\nfunc (s *S[T]) f() []T { return nil }\n" },
        .{ .returns = "*T", .source = "package p\n\nfunc f[T any]() *T { return nil }\n" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.go, case.source);
        defer built.deinit();

        const held = built.first(.function).as_function().?;

        const spelled: ?[]const u8 = if (held.returns()) |list|
            std.mem.trim(u8, list.text(case.source), "(r )")
        else
            null;

        try std.testing.expectEqualDeep(case.returns, spelled);
    }
}

test "a rust struct container lists its fields as members" {
    const source = "struct Outer {\n    inner: Inner,\n    count: u32,\n}\n";
    var built: Built = undefined;

    try built.init(.rust, source);
    defer built.deinit();

    const held = built.first(.@"struct").as_container().?;
    var members = held.body().children();
    const member_count = members.count();
    const member = members.next().?;
    const spelled = member.type_of().?;

    try std.testing.expectEqual(2, member_count);
    try std.testing.expectEqualStrings("inner", built.text_at(member.name_token().?));
    try std.testing.expectEqualStrings("Inner", spelled.span().text(source));
}

test "a rust parameter reads its type" {
    const source = "fn run(other: &Outer) {}\n";
    var built: Built = undefined;

    try built.init(.rust, source);
    defer built.deinit();

    const held = built.first(.declaration);
    const spelled = held.type_of().?;

    try std.testing.expectEqualStrings("&Outer", spelled.span().text(source));
}

test "a go call reads its receiver name and arguments" {
    const source = "package main\n\nfunc run() {\n\tserver.Start(one, two)\n}\n";
    var built: Built = undefined;

    try built.init(.go, source);
    defer built.deinit();

    const held = built.first(.call).as_call().?;

    try std.testing.expectEqualStrings("Start", built.text_at(held.name_token().?));
    try std.testing.expectEqualStrings("server", held.receiver().?.text(source));
    try std.testing.expectEqual(2, held.arguments().count());
}

test "a go declaration reads its names and constness" {
    const source = "package main\n\nconst one, two = 1, 2\n\nvar three = 3\n";
    var built: Built = undefined;

    try built.init(.go, source);
    defer built.deinit();

    const constant = nth_declaration(&built, .declaration, 0).?;
    const declaration = constant.as_declaration().?;

    try names_expect(&built, constant, &.{ "one", "two" });
    try std.testing.expect(declaration.is_constant());
    try std.testing.expectEqualStrings("1", declaration.value().?.text(source));
}

test "a go declaration reads the type it spells" {
    const source = "package main\n\nvar direct trackingWriter\nvar pointed *trackingWriter\n" ++
        "var buffer bytes.Buffer\nvar listed []trackingWriter\nvar one, two int = 1, 2\n" ++
        "var held = 3\nvar callback func(a, b int) int\nvar generic List[int]\n" ++
        "var grouped (int)\nvar anonymous struct{ count int }\nvar empty interface{}\n" ++
        "var channel chan int\nvar table map[string]int\n\nconst (\n\tfirst = iota\n" ++
        "\tsecond\n)\n\nfunc main() {\n\tshort := held\n}\n";

    const expected = [_]?[]const u8{
        "trackingWriter",
        "*trackingWriter",
        "bytes.Buffer",
        "[]trackingWriter",
        "int",
        null,
        "func(a, b int) int",
        "List[int]",
        "(int)",
        "struct{ count int }",
        "interface{}",
        "chan int",
        "map[string]int",
        null,
        null,
    };

    var built: Built = undefined;

    try built.init(.go, source);
    defer built.deinit();

    for (expected, 0..) |wanted, ordinal| {
        const held = nth_declaration(&built, .declaration, @intCast(ordinal)).?;
        const spelled = held.as_declaration().?.type_of();

        if (wanted) |text| {
            const found = spelled orelse return error.TypeMissing;

            try std.testing.expectEqualStrings(text, found.text(source));
        } else {
            try std.testing.expectEqual(null, spelled);
        }
    }

    const extra = nth_declaration(&built, .declaration, expected.len);
    const short = built.first(.assignment).as_declaration().?;

    try std.testing.expectEqual(null, extra);
    try std.testing.expectEqualStrings("short", built.text_at(short.name_token().?));
    try std.testing.expectEqual(null, short.type_of());
}

test "a rust function reads its name parameters return and body" {
    const source = "pub fn run(&self, one: u32, mut two: &[u8]) -> bool {\n    true\n}\n";
    var built: Built = undefined;

    try built.init(.rust, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("run", built.text_at(held.name_token().?));
    try std.testing.expectEqual(3, parameter_count);
    try std.testing.expectEqualStrings("self", built.text_at(parameters[0].name.?));
    try std.testing.expectEqualStrings("one", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("u32", parameters[1].type_of.?.text(source));
    try std.testing.expectEqualStrings("two", built.text_at(parameters[2].name.?));
    try std.testing.expect(held.receiver() != null);
    try std.testing.expect(held.is_public());
    try std.testing.expectEqualStrings("bool", held.returns().?.text(source));
    try std.testing.expect(held.body() != null);
}

test "a rust declaration and a method call read through the view" {
    const source = "fn run() {\n    let mut held: u32 = 1;\n    let (one, two) = pair();" ++
        "\n    held.push(one, two);\n}\n";

    var built: Built = undefined;

    try built.init(.rust, source);
    defer built.deinit();

    const local = built.first(.declaration);
    const declaration = local.as_declaration().?;

    try names_expect(&built, local, &.{"held"});
    try std.testing.expect(declaration.is_mutable());
    try std.testing.expect(!declaration.is_constant());
    try std.testing.expectEqualStrings("u32", declaration.type_of().?.text(source));
    try std.testing.expectEqualStrings("1", declaration.value().?.text(source));

    const pair = nth_declaration(&built, .declaration, 1).?;

    try names_expect(&built, pair, &.{ "one", "two" });

    const call = for (built.index_of(.call)) |position| {
        const found = built.view(position).as_call().?;
        if (found.receiver() != null) break found;
    } else return error.MethodCallMissing;

    try std.testing.expectEqualStrings("push", built.text_at(call.name_token().?));
    try std.testing.expectEqualStrings("held", call.receiver().?.text(source));
    try std.testing.expectEqual(2, call.arguments().count());
}

test "a rust constant or static is named by the token its names yield" {
    const source =
        \\#[allow(unused)]
        \\pub const MAX: u32 = 4;
        \\const _: () = ();
        \\const _: u8 = { const INNER: u8 = 3; INNER };
        \\pub(crate) const r#match: u8 = 1;
        \\static COUNT: u32 = 0;
        \\pub static mut SEEN: u32 = 0;
        \\#[doc = "a"] pub(in crate) static NAMED: &str = "NAMED";
        \\pub trait Held { const GIVEN: u8 = 1; #[allow(unused)] const ASKED: u8; type Item; }
        \\impl Held for u8 { const ASKED: u8 = 2; type Item = u8; }
        \\impl Plain { pub const OWN: u8 = 3; const LAST: [u8; 1] = [Self::OWN]; }
        \\unsafe extern "C" { static errno: i32; pub static mut environ: *const u8; }
        \\
    ;

    const expected = [_][]const u8{
        "MAX",
        "_",
        "_",
        "INNER",
        "r#match",
        "COUNT",
        "SEEN",
        "NAMED",
        "GIVEN",
        "ASKED",
        "ASKED",
        "OWN",
        "LAST",
        "errno",
        "environ",
    };

    var built: Built = undefined;
    var found: u32 = 0;

    try built.init(.rust, source);
    defer built.deinit();

    for (built.index_of(.declaration)) |position| {
        const view = built.view(position);

        switch (view.rust.kind()) {
            .foreign_item_static,
            .impl_item_const,
            .item_const,
            .item_static,
            .trait_item_const,
            => {},
            else => continue,
        }

        const declaration: View.Declaration = .{ .view = view };
        const name = declaration.name_token().?;
        var names = declaration.names();
        const count = names.count();
        const yielded = names.next();

        try std.testing.expect(found < expected.len);
        try std.testing.expectEqualStrings(expected[found], built.text_at(name));
        try std.testing.expectEqual(1, count);
        try std.testing.expectEqual(name, yielded);

        found += 1;
    }

    try std.testing.expectEqual(expected.len, found);
}

test "a rust declaration gives its value without the attributes before it" {
    const cases = [_]struct { source: []const u8, value: ?[]const u8 }{
        .{ .source = "const HELD: fn() = #[cold] || go();\n", .value = "|| go()" },
        .{ .source = "#[a(b = 1)] static HELD: u8 = #[a] #[b = 1] (2);\n", .value = "(2)" },
        .{ .source = "const HELD: Held<Item = u8> = 3;\n", .value = "3" },
        .{ .source = "fn f() { let held = #[cold] |a| a; }\n", .value = "|a| a" },
        .{ .source = "fn f() { let held; }\n", .value = null },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        var built: Built = undefined;

        try built.init(.rust, case.source);
        defer built.deinit();

        const value = built.first(.declaration).as_declaration().?.value();
        const text = if (value) |held| held.text(case.source) else null;

        try std.testing.expectEqualDeep(case.value, text);
    }
}

test "a rust local is named only when it binds one name" {
    const cases = [_]struct { name: ?[]const u8, source: []const u8 }{
        .{ .name = "held", .source = "fn f() { let held = 1; }\n" },
        .{ .name = "held", .source = "fn f() { let mut held: u8; }\n" },
        .{ .name = "held", .source = "fn f() { let held @ Some(_) = g() else { return }; }\n" },
        .{ .name = null, .source = "fn f() { let (held, _) = g(); }\n" },
        .{ .name = null, .source = "fn f() { let Some(held) = g() else { return }; }\n" },
        .{ .name = null, .source = "fn f() { let _ = g(); }\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        var built: Built = undefined;

        try built.init(.rust, case.source);
        defer built.deinit();

        const name = built.first(.declaration).as_declaration().?.name_token();
        const wanted = case.name orelse {
            try std.testing.expectEqual(null, name);
            continue;
        };

        try std.testing.expectEqualStrings(wanted, built.text_at(name.?));
    }
}

test "grouping parentheses around a rust pattern change nothing a local answers" {
    const cases = [_]struct { count: u32, mutable: bool, name: ?[]const u8, pattern: []const u8 }{
        .{ .count = 1, .mutable = false, .name = "held", .pattern = "held" },
        .{ .count = 1, .mutable = true, .name = "held", .pattern = "mut held" },
        .{ .count = 1, .mutable = false, .name = "held", .pattern = "ref held" },
        .{ .count = 1, .mutable = true, .name = "held", .pattern = "ref mut held" },
        .{ .count = 1, .mutable = false, .name = "held", .pattern = "held @ (_)" },
        .{ .count = 2, .mutable = false, .name = null, .pattern = "(held, mut other)" },
        .{ .count = 0, .mutable = false, .name = null, .pattern = "_" },
    };

    const groups = [_][2][]const u8{ .{ "", "" }, .{ "(", ")" }, .{ "((", "))" } };

    inline for (cases) |case| {
        inline for (groups) |group| {
            const pattern = group[0] ++ case.pattern ++ group[1];
            const source = "fn f() { let " ++ pattern ++ ": Held = g(); }\n";

            errdefer std.debug.print("{s}", .{source});

            var built: Built = undefined;

            try built.init(.rust, source);
            defer built.deinit();

            const declaration = built.first(.declaration).as_declaration().?;
            const name = if (declaration.name_token()) |found| built.text_at(found) else null;

            try std.testing.expectEqual(case.count, declaration.names().count());
            try std.testing.expectEqual(case.mutable, declaration.is_mutable());
            try std.testing.expectEqualDeep(case.name, name);
            try std.testing.expectEqualStrings("Held", declaration.type_of().?.text(source));
            try std.testing.expectEqualStrings("g()", declaration.value().?.text(source));
        }
    }
}

test "a rust macro call names its path as the callee in tail and statement position" {
    const sources = [_][]const u8{
        "fn check(x: i32) {\n    if x < 0 { panic!() }\n}\n",
        "fn check(x: i32) {\n    if x < 0 { panic!(); }\n}\n",
        "fn check() {\n    let held = std::vec![1, 2];\n}\n",
        "fn check() {\n    std::vec![1, 2];\n}\n",
    };

    const paths = [_][]const u8{ "panic", "panic", "std::vec", "std::vec" };
    const names = [_][]const u8{ "panic", "panic", "vec", "vec" };

    for (sources, paths, names) |source, path, name| {
        var built: Built = undefined;

        try built.init(.rust, source);
        defer built.deinit();

        const calls = built.index_of(.call);

        try std.testing.expect(calls.len > 0);

        for (calls) |position| {
            const call = built.view(position).as_call().?;

            try std.testing.expectEqualStrings(path, call.callee().?.text(source));
            try std.testing.expectEqualStrings(name, built.text_at(call.name_token().?));
        }
    }
}

test "a rust container and use read through the view" {
    const gpa = std.testing.allocator;

    const source = "use std::collections::HashMap;\n\npub struct Held {\n    one: u32,\n" ++
        "    two: bool,\n}\n\nimpl Held {\n    fn run(&self) {}\n}\n";

    var built: Built = undefined;

    try built.init(.rust, source);
    defer built.deinit();

    const import = built.first(.import).as_import().?;
    var segments: ArrayType(Span) = try .init(gpa, 16);
    defer segments.deinit(gpa);

    try import.segments(&segments);
    try std.testing.expectEqual(3, segments.count());
    try std.testing.expectEqualStrings("HashMap", segments.get(2).text(source));
    try std.testing.expect(!import.is_wildcard());

    const held = built.first(.@"struct").as_container().?;

    try std.testing.expectEqualStrings("Held", built.text_at(held.name_token().?));
    try std.testing.expectEqual(2, held.fields().count());

    const block = built.nth(.@"struct", 1).as_container().?;

    try std.testing.expectEqual(1, block.members().count());
}

test "a python function reads its parameters defaults and annotations" {
    const source = "def run(self, one: int, two=2, *rest, **named) -> bool:\n    return True\n";
    var built: Built = undefined;

    try built.init(.python, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("run", built.text_at(held.name_token().?));
    try std.testing.expectEqual(5, parameter_count);
    try std.testing.expectEqualStrings("one", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("int", parameters[1].type_of.?.text(source));
    try std.testing.expectEqualStrings("2", parameters[2].default.?.text(source));
    try std.testing.expectEqualStrings("bool", held.returns().?.text(source));
    try std.testing.expect(held.body() != null);
}

test "a python generic function reads its parameters past the type parameters" {
    const source = "def f[T](a, b):\n    pass\n";
    var built: Built = undefined;

    try built.init(.python, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("(a, b)", held.parameters_span().?.text(source));
    try std.testing.expectEqual(2, parameter_count);
    try std.testing.expectEqualStrings("b", built.text_at(parameters[1].name.?));
}

test "a python class call and import read through the view" {
    const source = "from os.path import join\n\nclass Held:\n    def run(self):\n" ++
        "        self.items.append(1)\n\n    def stop(self):\n        pass\n\nvalue = 1\n";

    var built: Built = undefined;

    try built.init(.python, source);
    defer built.deinit();

    const class = built.first(.@"struct").as_container().?;

    try std.testing.expectEqualStrings("Held", built.text_at(class.name_token().?));
    try std.testing.expectEqual(2, class.members().count());

    const call = built.first(.call).as_call().?;

    try std.testing.expectEqualStrings("append", built.text_at(call.name_token().?));
    try std.testing.expectEqualStrings("self.items", call.receiver().?.text(source));
    try std.testing.expectEqual(1, call.arguments().count());

    const gpa = std.testing.allocator;
    const import = built.first(.import).as_import().?;
    var segments: ArrayType(Span) = try .init(gpa, 16);
    defer segments.deinit(gpa);

    try import.segments(&segments);
    try std.testing.expectEqual(2, segments.count());
    try std.testing.expectEqualStrings("path", segments.get(1).text(source));

    const value = nth_declaration(&built, .declaration, 0).?;

    try names_expect(&built, value, &.{"value"});
}

test "a zig function reads its parameters from the prototype" {
    const source = "pub fn run(one: u32, two: []const u8, comptime T: type) !void {\n" ++
        "    _ = one;\n}\n";

    var built: Built = undefined;

    try built.init(.zig, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("run", built.text_at(held.name_token().?));
    try std.testing.expectEqual(3, parameter_count);
    try std.testing.expectEqualStrings("one", built.text_at(parameters[0].name.?));
    try std.testing.expectEqualStrings("u32", parameters[0].type_of.?.text(source));
    try std.testing.expectEqualStrings("two", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("T", built.text_at(parameters[2].name.?));
    try std.testing.expect(held.is_public());
    try std.testing.expect(held.returns() != null);
    try std.testing.expect(held.body() != null);
}

test "a zig parameter span ends at the list before align addrspace linksection and callconv" {
    const source = "fn wide(_: u8) callconv(.c) void {}\n" ++
        "fn aligned(_: u8) align(4) void {}\n" ++
        "fn spaced(_: u8) addrspace(.generic) void {}\n" ++
        "fn linked(_: u8) linksection(\".text\") void {}\n" ++
        "fn every(_: fn (u8) callconv(.c) void, _: [2]u8) align(8) addrspace(.generic) " ++
        "linksection(\".t\") callconv(.c) void {}\n" ++
        "fn bare() callconv(.c) void {}\n";

    const expected = [_][]const u8{
        "(_: u8)",
        "(_: u8)",
        "(_: u8)",
        "(_: u8)",
        "(_: fn (u8) callconv(.c) void, _: [2]u8)",
        "()",
    };

    var built: Built = undefined;

    try built.init(.zig, source);
    defer built.deinit();

    const positions = built.index_of(.function);

    try std.testing.expectEqual(expected.len, positions.len);

    for (positions, expected) |position, wanted| {
        const function = built.view(position).as_function().?;
        const span = function.parameters_span().?;

        try std.testing.expectEqualStrings(wanted, span.text(source));
    }
}

test "a zig container call and declaration read through the view" {
    const source = "const Held = struct {\n    one: u32 = 0,\n    fn run(self: Held) void {\n" ++
        "        std.debug.print(\"{}\", .{self.one});\n    }\n};\n";

    var built: Built = undefined;

    try built.init(.zig, source);
    defer built.deinit();

    const container = built.first(.@"struct").as_container().?;

    try std.testing.expectEqualStrings("Held", built.text_at(container.name_token().?));
    try std.testing.expectEqual(1, container.fields().count());
    try std.testing.expectEqual(1, container.members().count());

    const call = built.first(.call).as_call().?;

    try std.testing.expectEqualStrings("print", built.text_at(call.name_token().?));
    try std.testing.expectEqualStrings("std.debug", call.receiver().?.text(source));
    try std.testing.expectEqual(2, call.arguments().count());

    const declaration = built.first(.declaration);

    try names_expect(&built, declaration, &.{"Held"});
    try std.testing.expect(declaration.as_declaration().?.is_constant());
}

test "an odin procedure reads its parameters and returns" {
    const source = "package main\n\nrun :: proc(one, two: int, three: string = \"\") -> bool {\n" ++
        "    return true\n}\n";

    var built: Built = undefined;

    try built.init(.odin, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("run", built.text_at(held.name_token().?));
    try std.testing.expectEqual(3, parameter_count);
    try std.testing.expectEqualStrings("one", built.text_at(parameters[0].name.?));
    try std.testing.expectEqualStrings("two", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("int", parameters[1].type_of.?.text(source));
    try std.testing.expect(parameters[2].default != null);
    try std.testing.expectEqualStrings("bool", held.returns().?.text(source));
    try std.testing.expect(held.body() != null);
}

test "an odin default value names no parameter" {
    const source = "package main\n\nLIMIT :: 1\n\n" ++
        "run :: proc(one: int = LIMIT, two, three: int = LIMIT, four := LIMIT) {}\n";

    var built: Built = undefined;

    try built.init(.odin, source);
    defer built.deinit();

    const names = [_][]const u8{ "one", "two", "three", "four" };
    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;

    try std.testing.expectEqual(names.len, parameters_collect(held, &parameters));

    for (names, parameters[0..names.len]) |name, parameter| {
        try std.testing.expectEqualStrings(name, built.text_at(parameter.name.?));
        try std.testing.expectEqualStrings("LIMIT", parameter.default.?.text(source));
    }
}

test "a typescript parameter property keeps its name behind every modifier" {
    const source = "class Child extends Base {\n    constructor(override readonly one: string, " ++
        "public override two: string, private three = \"\", @held() four?: string) {\n" ++
        "        super();\n    }\n}\n";

    const names = [_][]const u8{ "one", "two", "three", "four" };
    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;

    try std.testing.expectEqual(names.len, parameters_collect(held, &parameters));

    for (names, parameters[0..names.len]) |name, parameter| {
        try std.testing.expectEqualStrings(name, built.text_at(parameter.name.?));
    }
}

test "a javascript function call and class read through the view" {
    var built: Built = undefined;

    try built.init(.javascript, source_javascript);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqual(3, parameter_count);
    try std.testing.expectEqualStrings("one", built.text_at(parameters[0].name.?));
    try std.testing.expectEqualStrings("two", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("2", parameters[1].default.?.text(source_javascript));
    try std.testing.expectEqualStrings("rest", built.text_at(parameters[2].name.?));
    try std.testing.expect(held.body() != null);

    const call = built.first(.call).as_call().?;

    try std.testing.expectEqualStrings("push", built.text_at(call.name_token().?));
    try std.testing.expectEqualStrings("this.items", call.receiver().?.text(source_javascript));
    try std.testing.expectEqual(1, call.arguments().count());
}

test "a javascript class import and declaration read through the view" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(.javascript, source_javascript);
    defer built.deinit();

    const class = built.first(.@"struct").as_container().?;

    try std.testing.expectEqualStrings("Held", built.text_at(class.name_token().?));
    try std.testing.expectEqual(1, class.members().count());

    const import = built.first(.import).as_import().?;
    var segments: ArrayType(Span) = try .init(gpa, 16);
    defer segments.deinit(gpa);

    try import.segments(&segments);
    try std.testing.expectEqual(1, segments.count());

    const value = nth_declaration(&built, .declaration, 0).?;

    try names_expect(&built, value, &.{"value"});
    try std.testing.expect(value.as_declaration().?.is_constant());
}

test "a typescript function reads typed parameters" {
    const source = "export function run(one: number, two?: string, three = 3): boolean {\n" ++
        "  return true;\n}\n";

    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    const held = built.first(.function).as_function().?;
    var parameters: [8]Parameter = undefined;
    const parameter_count = parameters_collect(held, &parameters);

    try std.testing.expectEqualStrings("run", built.text_at(held.name_token().?));
    try std.testing.expectEqual(3, parameter_count);
    try std.testing.expectEqualStrings("one", built.text_at(parameters[0].name.?));
    try std.testing.expect(parameters[0].type_of != null);
    try std.testing.expectEqualStrings("two", built.text_at(parameters[1].name.?));
    try std.testing.expectEqualStrings("three", built.text_at(parameters[2].name.?));
    try std.testing.expectEqualStrings("3", parameters[2].default.?.text(source));
    try std.testing.expect(held.returns() != null);
}

test "a typescript function reads a type predicate or an assertion as its return type" {
    const Case = struct { source: []const u8, returns: []const u8 };

    const cases = [_]Case{
        .{
            .source = "function a(page: P): boolean {\n  return true;\n}\n",
            .returns = ": boolean",
        },
        .{
            .source = "function b(page: P): page is Q {\n  return true;\n}\n",
            .returns = ": page is Q",
        },
        .{
            .source = "function c(page: P): asserts page is Q {}\n",
            .returns = ": asserts page is Q",
        },
        .{ .source = "function d(page: P): asserts page {}\n", .returns = ": asserts page" },
        .{ .source = "function e(page: P) {}\n", .returns = "" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.typescript, case.source);
        defer built.deinit();

        const held = built.first(.function).as_function().?;
        const span = held.returns_span() orelse Span{ .offset = 0, .length = 0 };

        try std.testing.expectEqualStrings(case.returns, span.text(case.source));
    }
}

test "a parameter reads whether it gathers the remaining arguments" {
    const Case = struct { language: Language, source: []const u8, variadic: []const bool };

    const cases = [_]Case{
        .{
            .language = .python,
            .source = "def run(self, one, *rest, two=2, **named):\n    pass\n",
            .variadic = &.{ false, false, true, false, true },
        },
        .{
            .language = .python,
            .source = "def run(one, *, two):\n    pass\n",
            .variadic = &.{ false, false },
        },
        .{
            .language = .javascript,
            .source = "function run(one, ...rest) {}\n",
            .variadic = &.{ false, true },
        },
        .{
            .language = .typescript,
            .source = "function run(one: number, ...rest: number[]) {}\n",
            .variadic = &.{ false, true },
        },
        .{
            .language = .go,
            .source = "package main\n\nfunc run(one int, rest ...int) {}\n",
            .variadic = &.{ false, true },
        },
        .{
            .language = .odin,
            .source = "package main\n\nrun :: proc(one: int, rest: ..int) {}\n",
            .variadic = &.{ false, true },
        },
        .{
            .language = .rust,
            .source = "fn run(one: u32, rest: &[u32]) {}\n",
            .variadic = &.{ false, false },
        },
        .{
            .language = .zig,
            .source = "fn run(one: u32, rest: []const u32) void {}\n",
            .variadic = &.{ false, false },
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const held = built.first(.function).as_function().?;
        var parameters: [8]Parameter = undefined;
        const parameter_count = parameters_collect(held, &parameters);

        try std.testing.expectEqual(case.variadic.len, parameter_count);

        for (case.variadic, parameters[0..parameter_count]) |variadic, parameter| {
            try std.testing.expectEqual(variadic, parameter.variadic);
        }
    }
}

test "a spread argument names the call it unpacks into and nothing else does" {
    const Case = struct { language: Language, source: []const u8, spread: []const []const u8 };

    const cases = [_]Case{
        .{
            .language = .python,
            .source = "def run(*rest, **named):\n    work(1, *rest, key=rest, **named)\n" ++
                "    return [*rest]\n",
            .spread = &.{ "rest", "named" },
        },
        .{
            .language = .javascript,
            .source = "function run(...rest) {\n  work(1, ...rest);\n  return [...rest];\n}\n",
            .spread = &.{"rest"},
        },
        .{
            .language = .typescript,
            .source = "function run(...rest: number[]) {\n  work(...rest);\n  work(rest);\n}\n",
            .spread = &.{"rest"},
        },
        .{
            .language = .go,
            .source = "package main\n\nfunc run(rest ...int) {\n\twork(1, rest...)\n" ++
                "\twork(rest)\n}\n",
            .spread = &.{"rest"},
        },
        .{
            .language = .odin,
            .source = "package main\n\nrun :: proc(rest: ..int) {\n\twork(1, ..rest)\n" ++
                "\twork(rest)\n}\n",
            .spread = &.{"rest"},
        },
        .{
            .language = .rust,
            .source = "fn run(rest: &[u32]) {\n    work(rest);\n}\n",
            .spread = &.{},
        },
        .{
            .language = .zig,
            .source = "fn run(rest: []const u32) void {\n    work(rest);\n}\n",
            .spread = &.{},
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        var found: u32 = 0;

        for (0..built.count()) |position| {
            const held = built.view(@intCast(position));
            const call = held.spread_call() orelse continue;

            try std.testing.expect(found < case.spread.len);
            try std.testing.expectEqualStrings(case.spread[found], held.text(case.source));
            try std.testing.expect(call.view.index() < held.index());
            try std.testing.expectEqualStrings("work", built.text_at(call.name_token().?));

            found += 1;
        }

        try std.testing.expectEqual(case.spread.len, found);
    }
}

test "a class container reads the bases it derives from" {
    const Case = struct { language: Language, source: []const u8, bases: []const []const u8 };

    const cases = [_]Case{
        .{
            .language = .python,
            .source = "class Held(Base, mixins.Other, metaclass=Meta):\n    pass\n",
            .bases = &.{ "Base", "mixins.Other" },
        },
        .{
            .language = .python,
            .source = "class Held:\n    pass\n",
            .bases = &.{},
        },
        .{
            .language = .javascript,
            .source = "class Held extends Base {}\n",
            .bases = &.{"Base"},
        },
        .{
            .language = .typescript,
            .source = "class Held extends Base<number> implements Shape {}\n",
            .bases = &.{"Base"},
        },
        .{
            .language = .rust,
            .source = "struct Held {\n    one: u32,\n}\n",
            .bases = &.{},
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const class = built.first(.@"struct").as_container().?;
        var bases = class.bases();

        try std.testing.expectEqual(case.bases.len, bases.count());

        for (case.bases) |expected| {
            const base = bases.next() orelse return error.TestUnexpectedResult;

            try std.testing.expectEqualStrings(expected, base.text(case.source));
        }

        const past = bases.next();

        try std.testing.expectEqual(null, past);
    }
}

test "parameters past the bound are cut and the cut is reported" {
    var buffer: [4096]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);

    try writer.writeAll("def wide(");

    for (0..parameter_count_max + 1) |index| {
        try writer.print("p{d}, ", .{index});
    }

    try writer.writeAll("):\n    pass\n");

    var built: Built = undefined;

    try built.init(.python, writer.buffered());
    defer built.deinit();

    const function = built.first(.function).as_function().?;
    var parameters = function.parameters();

    try std.testing.expectEqual(parameter_count_max, parameters.count());
    try std.testing.expect(!parameters.truncated());

    for (0..parameter_count_max) |_| {
        _ = parameters.next().?;
    }

    try std.testing.expect(parameters.truncated());

    const parameters_next = parameters.next();

    try std.testing.expectEqual(null, parameters_next);
}

test "a statement reads its clauses in every language" {
    const Case = struct { language: Language, source: []const u8, category: Category, count: u32 };

    const cases = [_]Case{
        .{
            .language = .go,
            .source = "package main\n\nfunc run(one int) {\n\tswitch one {\n\tcase 1:\n" ++
                "\tcase 2:\n\tdefault:\n\t}\n}\n",
            .category = .match,
            .count = 3,
        },
        .{
            .language = .rust,
            .source = "fn run(one: u32) {\n    match one {\n        1 => {}\n        2 => {}\n" ++
                "        _ => {}\n    }\n}\n",
            .category = .match,
            .count = 3,
        },
        .{
            .language = .python,
            .source = "def run(one):\n    try:\n        pass\n    except ValueError:\n" ++
                "        pass\n    except KeyError:\n        pass\n    finally:\n        pass\n",
            .category = .@"try",
            .count = 3,
        },
        .{
            .language = .zig,
            .source = "fn run(one: u32) void {\n    switch (one) {\n        1 => {},\n" ++
                "        2 => {},\n        else => {},\n    }\n}\n",
            .category = .match,
            .count = 3,
        },
        .{
            .language = .javascript,
            .source = "function run(one) {\n  if (one) {\n  } else {\n  }\n}\n",
            .category = .branch,
            .count = 1,
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const held = built.first(case.category).as_statement().?;

        try std.testing.expectEqual(case.count, held.clauses().count());
    }
}

test "every fixture answers the typed questions without panicking" {
    const gpa = std.testing.allocator;

    for (&fixtures) |*fixture| {
        const found = try fixtures_answer(gpa, fixture);

        try std.testing.expect(found > 0);
    }
}

test "a climb over the boundaries finds what a climb over every ancestor finds" {
    const cases = [_]struct { language: Language, source: []const u8 }{
        .{
            .language = .go,
            .source =
            \\package p
            \\
            \\type T struct{ a int }
            \\
            \\func f(a int) int {
            \\    g := func(b int) int {
            \\        for i := range b {
            \\            if a.b.c(i) == 1 {
            \\                return -(i + 2*b)
            \\            } else if b == 2 {
            \\                type U struct{ f func() }
            \\                return U{}.f()[1]
            \\            } else {
            \\                switch b {
            \\                case 3:
            \\                    return b
            \\                }
            \\            }
            \\        }
            \\        return 0
            \\    }
            \\    return g(a)
            \\}
            ,
        },
        .{
            .language = .javascript,
            .source =
            \\class A extends B {
            \\    static { let a = 1; }
            \\    b(c) {
            \\        while (c) {
            \\            if (c.d(1)) { return (e) => e + 1 + 2; }
            \\            else if (c) { for (const f of c) { f?.g[1](2); } }
            \\            else { return class { h() { return !c; } }; }
            \\        }
            \\    }
            \\}
            ,
        },
        .{
            .language = .odin,
            .source =
            \\package p
            \\
            \\T :: struct { a: int }
            \\
            \\f :: proc(a: int) -> int {
            \\    g := proc(b: int) -> int {
            \\        for i in 0..<b {
            \\            if i == 1 {
            \\                return -(i + 2 * b)
            \\            } else if b == 2 {
            \\                return a.b[1]
            \\            } else {
            \\                switch b {
            \\                case 3:
            \\                    return b
            \\                }
            \\            }
            \\        }
            \\        return 0
            \\    }
            \\    return g(a)
            \\}
            ,
        },
        .{
            .language = .python,
            .source =
            \\class A(B):
            \\    def f(self, a):
            \\        for b in a:
            \\            if b.c(1) == 2:
            \\                return lambda d: d + 1 + 2
            \\            elif b:
            \\                with a as e:
            \\                    class C:
            \\                        def g(self): return not e[1](2)
            \\            else:
            \\                while a:
            \\                    return [b for b in a if b]
            ,
        },
        .{
            .language = .rust,
            .source =
            \\mod m {
            \\    struct T { a: u32 }
            \\
            \\    impl T {
            \\        fn f(&self, a: u32) -> u32 {
            \\            for b in 0..a {
            \\                if b.c(1) == 2 {
            \\                    return (|d: u32| d + 1 + 2)(3);
            \\                } else if b == 3 {
            \\                    fn g(e: u32) -> u32 { match e { 0 => 1, _ => !e } }
            \\                    loop { return g(b)?; }
            \\                } else {
            \\                    while a > 1 { return -a.d[1]; }
            \\                }
            \\            }
            \\            0
            \\        }
            \\    }
            \\}
            ,
        },
        .{
            .language = .zig,
            .source =
            \\const T = struct {
            \\    a: u32,
            \\
            \\    fn f(a: u32) u32 {
            \\        for (0..a) |b| {
            \\            if (b.c(1) == 2) {
            \\                return -(b + 2 * a);
            \\            } else if (b == 3) {
            \\                const U = struct {
            \\                    fn g(e: u32) u32 {
            \\                        return switch (e) { 0 => 1, else => e.*.d[1].? };
            \\                    }
            \\                };
            \\                while (a > 1) return U.g(try b catch 0);
            \\            } else {
            \\                comptime { return if (a == 1) 1 else if (a == 2) 2 else 3; }
            \\            }
            \\        }
            \\        return 0;
            \\    }
            \\};
            \\
            \\test "t" { _ = T; }
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("CASE {t}\n", .{case.language});

        var built: Built = undefined;
        try built.init(case.language, case.source);
        defer built.deinit();

        try std.testing.expect(!built.front.has_diagnostics());

        var found: std.EnumSet(Category) = .empty;

        for (0..built.count()) |node| {
            const view = built.view(@intCast(node));

            for (std.enums.values(Category)) |wanted| {
                if (wanted == .other) continue;

                const climbed = ancestor_climbed(view, wanted);
                const held = view.ancestor_of(wanted);

                try std.testing.expectEqual(climbed, if (held) |above| above.index() else null);

                if (climbed != null) found.insert(wanted);
                if (!View.boundary_categories.contains(wanted)) continue;

                try std.testing.expectEqual(climbed, boundary_climbed(view, wanted));
            }
        }

        const covered: std.EnumSet(Category) = .initMany(&.{
            .block,
            .branch,
            .function,
            .loop,
            .@"struct",
        });

        try std.testing.expect(found.supersetOf(covered));
        try std.testing.expectEqual(case.language != .zig, found.contains(.lambda));
    }
}

test "the enclosing function is the nearest function or lambda" {
    var built: Built = undefined;

    try built.init(.rust, source_nested_rust);
    defer built.deinit();

    const outer = built.first(.function);
    const lambda = built.first(.lambda);
    const call = built.first(.call);
    const inner = lambda.children().last().?;

    try std.testing.expectEqual(outer.index(), lambda.enclosing_function().?.index());
    try std.testing.expectEqual(outer.index(), call.enclosing_function().?.index());
    try std.testing.expectEqual(lambda.index(), inner.enclosing_function().?.index());
    try std.testing.expectEqual(null, outer.enclosing_function());
}

test "a python generic function and a bound lambda span their parameter lists" {
    const source = "def pick[T](first, second):\n    return first\n\n\n" ++
        "bound = lambda left, right: left\n";

    var built: Built = undefined;

    try built.init(.python, source);
    defer built.deinit();

    const function = built.first(.function).as_function().?;
    const lambda = built.first(.lambda).as_function().?;
    const generic = function.parameters_span().?;
    const bound = lambda.parameters_span().?;

    try std.testing.expectEqualStrings("(first, second)", source[generic.offset..generic.end()]);
    try std.testing.expectEqualStrings("left, right", source[bound.offset..bound.end()]);
    try std.testing.expectEqual(@as(u32, 2), function.parameters().count());
    try std.testing.expectEqual(@as(u32, 2), lambda.parameters().count());
}

test "an arm sits under a match in rust and zig" {
    const source_zig = "fn run(value: u32) u32 {\n    return switch (value) {\n" ++
        "        0 => 1,\n        else => 2,\n    };\n}\n";

    const Case = struct { language: Language, source: []const u8 };

    const cases = [_]Case{
        .{ .language = .rust, .source = source_nested_rust },
        .{ .language = .zig, .source = source_zig },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const held = built.first(.match);
        var children = held.children();
        var arms: u32 = 0;

        for (0..children.count()) |_| {
            if (children.next().?.is_an_arm()) arms += 1;
        }

        try std.testing.expect(arms >= 2);
        try std.testing.expect(!held.is_an_arm());
        try std.testing.expect(!built.first(.function).is_an_arm());
    }
}

test "a parameter sits inside a signature and a local does not" {
    var built: Built = undefined;

    try built.init(.rust, source_nested_rust);
    defer built.deinit();

    var children = built.first(.parameters).children();

    const parameter = for (0..children.count()) |_| {
        const held = children.next().?;

        if (held.span().offset == offset_of(&.{
            .needle = "a: u32",
            .source = source_nested_rust,
        })) break held;
    } else return error.ParameterMissing;

    try std.testing.expect(parameter.is_inside_signature());

    const local = for (built.index_of(.declaration)) |position| {
        const held = built.view(position);

        if (held.span().offset == offset_of(&.{
            .needle = "let held",
            .source = source_nested_rust,
        })) break held;
    } else return error.LocalMissing;

    try std.testing.expect(!local.is_inside_signature());
}

const SignatureCase = struct { language: Language, source: []const u8 };

const signature_cases = [_]SignatureCase{
    .{
        .language = .go,
        .source = "package p\nfunc f(a, b int, c ...string) (d int, err error) {\n" ++
            "\tg := func(x int) int { return x }\n\treturn g(a), nil\n}\n" ++
            "func (r *T) m(a int) {}\ntype F func(int, string) bool\n" ++
            "type I interface { M(a int) error }\n",
    },
    .{
        .language = .javascript,
        .source = "function f(a, b = (1), {c, d}, ...e) {\n" ++
            "    const g = x => x;\n    const h = (y, z) => (y);\n" ++
            "    return async w => w;\n}\nclass K { m(a) {} set v(q) {} constructor(z) {} }\n",
    },
    .{
        .language = .odin,
        .source = "package p\nf :: proc(a, b: int, c: string = \"x\", d: ..any) -> (r: int) {\n" ++
            "    g := proc(x: int) -> int { return x }\n    return g(a)\n}\n" ++
            "h :: proc \"c\" ($T: typeid, x: T) where size_of(T) > 1 {}\n",
    },
    .{
        .language = .python,
        .source = "def f[T](a, b=(1), *c: int, d, **e) -> int:\n" ++
            "    g = lambda x, y=(2), *z: (x)\n    h = lambda: (1)\n" ++
            "    return lambda k=lambda j: j: k\n",
    },
    .{
        .language = .rust,
        .source = "extern \"C\" fn f<A>(a: u8, (b, c): (u8, u8),) -> (u8) where A: B {\n" ++
            "    let g = |x, y: u8, &z| -> u8 { x };\n    let h = || 1;\n" ++
            "    let i = for<'a> move |w: &'a u8,| (w);\n    let j = || -> u8 { 1 };\n    1\n}\n" ++
            "impl T { fn m<A>(&self, #[b] q: fn(u8) -> A) where A: B {} }\n",
    },
    .{
        .language = .typescript,
        .source = "function f<T>(this: A, a: T, b?: number): (q: number) => void {\n" ++
            "    const g = <U,>(x: U): U => x;\n    return (q) => {};\n}\n" ++
            "interface I { m(a: number): void; (b: string): number; new (c: number): I }\n" ++
            "abstract class K { constructor(private a: number) {} abstract n(z: string): void }\n",
    },
    .{
        .language = .zig,
        .source = "fn f(a: u8, comptime T: type, b: (T), _: anytype) callconv(.c) (u8) {\n" ++
            "    const S = struct {\n        const held = 1;\n\n" ++
            "        fn g(x: *const fn (u8, y: u16) callconv(.c) void) !void {}\n    };\n" ++
            "    return a;\n}\nextern fn h(u8, ...) align(4) addrspace(.x) void;\n" ++
            "fn i(\n    // c\n    noalias a: struct { b: u8 },\n) linksection(\"x\") T {}\n" ++
            "const P = fn (u8, noalias p: *u8) error{A}!u8;\n",
    },
};

fn is_spanned(view: View) bool {
    assert(view.index() < view.node_count());

    const offset = view.span().offset;
    var current = view.parent();

    for (0..view.node_count()) |_| {
        const held = current orelse return false;

        if (held.as_function()) |function| {
            const covered: Span = function.parameters_span() orelse .{ .length = 0, .offset = 0 };
            const inside = covered.offset <= offset and offset < covered.end();

            if (inside) return true;
        }

        current = held.parent();
    }

    unreachable;
}

test "a view sits inside a signature exactly when a parameter span covers it" {
    for (signature_cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const count = built.view(0).node_count();
        var inside_count: u32 = 0;

        for (0..count) |index| {
            const view = built.view(@intCast(index));
            const expected = view.is_inside_parameters() or is_spanned(view);

            try std.testing.expectEqual(expected, view.is_inside_signature());

            inside_count += @intFromBool(expected);
        }

        try std.testing.expect(inside_count >= 8);
        try std.testing.expect(inside_count + 8 <= count);
    }
}

test "a signature covers the offsets before the body opens" {
    var built: Built = undefined;

    try built.init(.rust, source_nested_rust);
    defer built.deinit();

    const outer = built.first(.function);
    const end: u32 = @intCast(source_nested_rust.len);

    try std.testing.expect(outer.signature_covers(offset_of(&.{
        .needle = "a: u32",
        .source = source_nested_rust,
    })));
    try std.testing.expect(outer.signature_covers(offset_of(&.{
        .needle = "-> u32",
        .source = source_nested_rust,
    })));
    try std.testing.expect(!outer.signature_covers(offset_of(&.{
        .needle = "let held",
        .source = source_nested_rust,
    })));
    try std.testing.expect(!outer.signature_covers(end));
    try std.testing.expect(!built.first(.match).signature_covers(0));
}

test "function at names the innermost function covering an offset" {
    var built: Built = undefined;

    try built.init(.rust, source_nested_rust);
    defer built.deinit();

    const front = &built.front;
    const outer = built.first(.function);
    const lambda = built.first(.lambda);
    const inside_lambda = offset_of(&.{ .needle = "b + a", .source = source_nested_rust });
    const inside_match = offset_of(&.{ .needle = "match a", .source = source_nested_rust });

    try std.testing.expectEqual(lambda.index(), front.function_at(inside_lambda).?.index());
    try std.testing.expectEqual(outer.index(), front.function_at(inside_match).?.index());
    try std.testing.expectEqual(outer.index(), front.function_at(0).?.index());
    try std.testing.expectEqual(null, front.function_at(std.math.maxInt(u32)));
}

test "a front names a declaration and a view at an offset" {
    const source = "const Held = struct {\n    one: u32 = 0,\n};\n\nconst other = Held;\n";
    var built: Built = undefined;

    try built.init(.zig, source);
    defer built.deinit();

    const front = &built.front;
    const declaration = built.first(.declaration);
    const declared = front.declaration_of("Held").?;
    const held = front.view_at(.declaration, 0).?;

    try std.testing.expect(declared < front.node_count());
    try std.testing.expectEqual(null, front.declaration_of("missing"));
    try std.testing.expectEqual(declaration.index(), held.index());
    try std.testing.expectEqual(null, front.view_at(.declaration, 1));
    try std.testing.expectEqual(0, front.root().?.index());
    try std.testing.expectEqual(0, front.diagnostics().len);
    try std.testing.expect(front.tokens().len > 0);
}

test "a zig function reads its return type and span past modifiers" {
    const Case = struct {
        needle: []const u8,
        returns: []const u8,
        returns_span: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .needle = "fn run()",
            .returns = "u8",
            .returns_span = "u8",
            .source = "fn run() callconv(.c) u8 {}\n",
        },
        .{
            .needle = "fn run(a: u32)",
            .returns = "u16",
            .returns_span = "!u16",
            .source = "fn run(a: u32) align(16) addrspace(.generic) " ++
                "linksection(\".text\") callconv(.c) !u16 {\n    return a;\n}\n",
        },
        .{
            .needle = "extern fn run()",
            .returns = "u8",
            .returns_span = "u8",
            .source = "extern fn run() align(16) u8;\n",
        },
        .{
            .needle = "fn () linksection",
            .returns = "u8",
            .returns_span = "u8",
            .source = "const Callback = fn () linksection(\".text\") u8;\n",
        },
        .{
            .needle = "fn run() align",
            .returns = "choose: { break :choose u8; }",
            .returns_span = "choose: { break :choose u8; }",
            .source = "fn run() align(16) choose: { break :choose u8; } {}\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.zig, case.source);
        defer built.deinit();

        const function = function_at(&built, case.needle);

        try std.testing.expectEqualStrings(case.returns, function.returns().?.text(case.source));

        try std.testing.expectEqualStrings(
            case.returns_span,
            function.returns_span().?.text(case.source),
        );
    }
}

test "a zig if statement reads its body and else clause by position" {
    const Case = struct {
        body: []const u8,
        clauses: []const []const u8,
        needle: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .body = "{ start(); }",
            .clauses = &.{"{ wait(); }"},
            .needle = "if (ready)",
            .source = "fn run(ready: bool) void {\n" ++
                "    if (ready) { start(); } else { wait(); }\n}\n",
        },
        .{
            .body = "start()",
            .clauses = &.{"{ wait(); }"},
            .needle = "if (ready)",
            .source = "fn run(ready: bool) void {\n" ++
                "    if (ready) start() else { wait(); }\n}\n",
        },
        .{
            .body = "start()",
            .clauses = &.{"wait()"},
            .needle = "if (ready)",
            .source = "fn run(ready: bool) void {\n    if (ready) start() else wait();\n}\n",
        },
        .{
            .body = "return",
            .clauses = &.{},
            .needle = "if (done)",
            .source = "fn run(done: bool) void {\n    if (done) return;\n}\n",
        },
        .{
            .body = "use(val)",
            .clauses = &.{"if (other) retry() else stop()"},
            .needle = "if (opt)",
            .source = "fn run(opt: ?u8) void {\n" ++
                "    if (opt) |val| use(val) else if (other) retry() else stop();\n}\n",
        },
        .{
            .body = "retry()",
            .clauses = &.{"stop()"},
            .needle = "if (other)",
            .source = "fn run(opt: ?u8) void {\n" ++
                "    if (opt) |val| use(val) else if (other) retry() else stop();\n}\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.zig, case.source);
        defer built.deinit();

        const statement = statement_at(&built, case.needle);

        try std.testing.expectEqualStrings(case.body, statement.body().?.text(case.source));
        try clauses_expect(&built, statement, case.clauses);
    }
}

test "a zig loop defer block and test read their body and clauses" {
    const Case = struct {
        body: ?[]const u8,
        clauses: []const []const u8,
        needle: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .body = "use(item)",
            .clauses = &.{},
            .needle = "for (items)",
            .source = "fn run(items: []const u8) void {\n    for (items) |item| use(item);\n}\n",
        },
        .{
            .body = "{ use(item); }",
            .clauses = &.{"{ fallback(); }"},
            .needle = "for (items)",
            .source = "fn run(items: []const u8) void {\n" ++
                "    for (items) |item| { use(item); } else { fallback(); }\n}\n",
        },
        .{
            .body = "if (item.ready) use(item)",
            .clauses = &.{},
            .needle = "for (items)",
            .source = "fn run(items: []const u8) void {\n" ++
                "    for (items) |item| if (item.ready) use(item);\n}\n",
        },
        .{
            .body = "work(index)",
            .clauses = &.{},
            .needle = "while (index",
            .source = "fn run() void {\n" ++
                "    while (index < 10) : ({ index += 1; }) work(index);\n}\n",
        },
        .{
            .body = "{ use(v); }",
            .clauses = &.{"handle(err)"},
            .needle = "outer: while",
            .source = "fn run() void {\n" ++
                "    outer: while (next()) |v| : ({ index += 1; }) { use(v); } " ++
                "else |err| handle(err);\n}\n",
        },
        .{
            .body = "close()",
            .clauses = &.{},
            .needle = "defer close()",
            .source = "fn run() void {\n    defer close();\n}\n",
        },
        .{
            .body = "undo()",
            .clauses = &.{},
            .needle = "errdefer undo()",
            .source = "fn run() void {\n    errdefer undo();\n}\n",
        },
        .{
            .body = null,
            .clauses = &.{},
            .needle = "{ if (ready)",
            .source = "fn run(ready: bool) void {\n    { if (ready) start(); }\n}\n",
        },
        .{
            .body = "{\n    if (ready) start();\n}",
            .clauses = &.{},
            .needle = "test ",
            .source = "test \"sample\" {\n    if (ready) start();\n}\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.zig, case.source);
        defer built.deinit();

        const statement = statement_at(&built, case.needle);

        if (case.body) |expected| {
            try std.testing.expectEqualStrings(expected, statement.body().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, statement.body());
        }

        try clauses_expect(&built, statement, case.clauses);
    }
}

test "a python statement yields only true statement clauses" {
    const Case = struct {
        count: u32,
        needle: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .count = 0,
            .needle = "for ",
            .source = "for item in first if ready else second:\n    pass\n",
        },
        .{
            .count = 0,
            .needle = "raise ",
            .source = "raise exc from a if ready else b\n",
        },
        .{
            .count = 1,
            .needle = "for ",
            .source = "for item in items:\n    pass\nelse:\n    pass\n",
        },
        .{
            .count = 1,
            .needle = "while ",
            .source = "while ready:\n    pass\nelse:\n    pass\n",
        },
        .{
            .count = 1,
            .needle = "if first:",
            .source = "if first:\n    pass\nelif second:\n    pass\nelse:\n    pass\n",
        },
        .{
            .count = 1,
            .needle = "elif second:",
            .source = "if first:\n    pass\nelif second:\n    pass\nelse:\n    pass\n",
        },
        .{
            .count = 3,
            .needle = "try:",
            .source = "try:\n    pass\nexcept ValueError:\n    pass\nelse:\n    pass\n" ++
                "finally:\n    pass\n",
        },
        .{
            .count = 2,
            .needle = "match ",
            .source = "match value:\n    case 1:\n        pass\n    case _:\n        pass\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.python, case.source);
        defer built.deinit();

        const statement = statement_at(&built, case.needle);

        try std.testing.expectEqual(case.count, statement.clauses().count());
    }
}

test "a zig binary or wrapping negation expression casts as an operation" {
    const Case = struct {
        operands: u32,
        operator: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .operands = 2, .operator = "==", .source = "fn f() void { _ = a == b; }\n" },
        .{ .operands = 2, .operator = "+", .source = "fn f() void { _ = a + b; }\n" },
        .{ .operands = 2, .operator = "and", .source = "fn f() void { _ = a and b; }\n" },
        .{ .operands = 2, .operator = "<<", .source = "fn f() void { _ = a << b; }\n" },
        .{ .operands = 2, .operator = "catch", .source = "fn f() void { _ = a catch b; }\n" },
        .{ .operands = 2, .operator = "orelse", .source = "fn f() void { _ = a orelse b; }\n" },
        .{ .operands = 1, .operator = "-%", .source = "fn f() void { _ = -%a; }\n" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.zig, case.source);
        defer built.deinit();

        const operation = operation_first(&built);

        try std.testing.expectEqual(case.operands, operation.operands().count());
        try operators_expect(&built, operation, &.{case.operator});
    }
}

test "zig enum and tagged union members read their names without types" {
    const source_enum = "const State = enum { first, second = 2 };\n";
    var built_enum: Built = undefined;

    try built_enum.init(.zig, source_enum);
    defer built_enum.deinit();

    var enum_fields = built_enum.first(.@"struct").as_container().?.fields();
    const enum_first = enum_fields.next().?.as_field().?;
    const enum_second = enum_fields.next().?.as_field().?;

    try std.testing.expectEqualStrings("first", built_enum.text_at(enum_first.name_token().?));
    try std.testing.expectEqual(null, enum_first.type_of());
    try std.testing.expectEqual(null, enum_first.value());
    try std.testing.expectEqualStrings("second", built_enum.text_at(enum_second.name_token().?));
    try std.testing.expectEqual(null, enum_second.type_of());
    try std.testing.expectEqualStrings("2", enum_second.value().?.text(source_enum));

    const source_union = "const Value = union(enum) { first, second: u8 };\n";
    var built_union: Built = undefined;

    try built_union.init(.zig, source_union);
    defer built_union.deinit();

    var union_fields = built_union.first(.@"struct").as_container().?.fields();
    const union_first = union_fields.next().?.as_field().?;
    const union_second = union_fields.next().?.as_field().?;

    try std.testing.expectEqualStrings("first", built_union.text_at(union_first.name_token().?));
    try std.testing.expectEqual(null, union_first.type_of());
    try std.testing.expectEqualStrings("second", built_union.text_at(union_second.name_token().?));
    try std.testing.expectEqualStrings("u8", union_second.type_of().?.text(source_union));

    const source_tuple = "const Pair = struct { u8, u16 = 4 };\n";
    var built_tuple: Built = undefined;

    try built_tuple.init(.zig, source_tuple);
    defer built_tuple.deinit();

    var tuple_fields = built_tuple.first(.@"struct").as_container().?.fields();
    const tuple_first = tuple_fields.next().?.as_field().?;
    const tuple_second = tuple_fields.next().?.as_field().?;

    try std.testing.expectEqual(null, tuple_first.name_token());
    try std.testing.expectEqualStrings("u8", tuple_first.type_of().?.text(source_tuple));
    try std.testing.expectEqual(null, tuple_second.name_token());
    try std.testing.expectEqualStrings("u16", tuple_second.type_of().?.text(source_tuple));
    try std.testing.expectEqualStrings("4", tuple_second.value().?.text(source_tuple));
}

test "a zig function type has no body and takes no parameter as its name" {
    const Case = struct {
        anonymous: bool,
        body: ?[]const u8,
        name: ?[]const u8,
        needle: []const u8,
        returns: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .anonymous = true,
            .body = null,
            .name = null,
            .needle = "fn (count: u8)",
            .returns = "void",
            .source = "const Callback = fn (count: u8) void;\n",
        },
        .{
            .anonymous = true,
            .body = null,
            .name = null,
            .needle = "fn () choose",
            .returns = "choose: { break :choose u8; }",
            .source = "const Computed = fn () choose: { break :choose u8; };\n",
        },
        .{
            .anonymous = false,
            .body = null,
            .name = "close",
            .needle = "extern \"c\" fn",
            .returns = "c_int",
            .source = "extern \"c\" fn close(handle: c_int) c_int;\n",
        },
        .{
            .anonymous = false,
            .body = "{ return 1; }",
            .name = "run",
            .needle = "fn run()",
            .returns = "choose: { break :choose u8; }",
            .source = "fn run() choose: { break :choose u8; } { return 1; }\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.zig, case.source);
        defer built.deinit();

        const function = function_at(&built, case.needle);

        try std.testing.expectEqual(case.anonymous, function.is_anonymous());
        try std.testing.expectEqualStrings(case.returns, function.returns().?.text(case.source));

        if (case.name) |expected| {
            try std.testing.expectEqualStrings(expected, built.text_at(function.name_token().?));
        } else {
            try std.testing.expectEqual(null, function.name_token());
        }

        if (case.body) |expected| {
            try std.testing.expectEqualStrings(expected, function.body().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, function.body());
        }
    }
}

test "a zig function reads variadic and unnamed anytype parameters" {
    const source =
        "export fn print(format: [*:0]const u8, ...) callconv(.c) c_int { return 0; }\n" ++
        "fn dump(anytype) void {}\n" ++
        "fn pair(anytype, u8) void {}\n" ++
        "fn trailing(a: u8,) void {}\n" ++
        "fn commented(a: u8, // note\n) void {}\n" ++
        "fn register(cb: fn (c_int, ...) callconv(.c) c_int) void {}\n";

    var built: Built = undefined;

    try built.init(.zig, source);
    defer built.deinit();

    var parameters: [8]Parameter = undefined;
    const print_fn = function_at(&built, "export fn print");

    try std.testing.expectEqual(2, parameters_collect(print_fn, &parameters));
    try std.testing.expectEqualStrings("format", built.text_at(parameters[0].name.?));
    try std.testing.expect(!parameters[0].variadic);
    try std.testing.expectEqual(null, parameters[1].name);
    try std.testing.expectEqual(null, parameters[1].type_of);
    try std.testing.expectEqualStrings("...", parameters[1].type_span.?.text(source));
    try std.testing.expectEqualStrings("...", parameters[1].span.text(source));
    try std.testing.expect(parameters[1].variadic);

    const dump_fn = function_at(&built, "fn dump");

    try std.testing.expectEqual(1, parameters_collect(dump_fn, &parameters));
    try std.testing.expectEqual(null, parameters[0].name);
    try std.testing.expectEqual(null, parameters[0].type_of);
    try std.testing.expectEqualStrings("anytype", parameters[0].type_span.?.text(source));
    try std.testing.expect(!parameters[0].variadic);

    const pair_fn = function_at(&built, "fn pair");

    try std.testing.expectEqual(2, parameters_collect(pair_fn, &parameters));
    try std.testing.expectEqualStrings("anytype", parameters[0].type_span.?.text(source));
    try std.testing.expectEqualStrings("u8", parameters[1].type_of.?.text(source));

    const trailing_fn = function_at(&built, "fn trailing");
    const commented_fn = function_at(&built, "fn commented");
    const register_fn = function_at(&built, "fn register");

    try std.testing.expectEqual(1, parameters_collect(trailing_fn, &parameters));
    try std.testing.expectEqual(1, parameters_collect(commented_fn, &parameters));
    try std.testing.expectEqual(1, parameters_collect(register_fn, &parameters));
    try std.testing.expectEqualStrings("cb", built.text_at(parameters[0].name.?));
    try std.testing.expect(!parameters[0].variadic);
}

test "a zig container lists extern prototypes among its members" {
    const source =
        "const Api = struct {\n" ++
        "    one: u32 = 0,\n" ++
        "    const limit: u32 = 4;\n" ++
        "    extern fn close(handle: c_int) c_int;\n" ++
        "    fn open() void {}\n" ++
        "    test \"inner\" {}\n" ++
        "};\n";

    var built: Built = undefined;

    try built.init(.zig, source);
    defer built.deinit();

    const container = built.first(.@"struct").as_container().?;
    var members = container.members();

    try std.testing.expectEqual(2, members.count());

    const first = members.next().?;
    const second = members.next().?;
    const rest = members.next();

    try std.testing.expectEqual(null, rest);
    try std.testing.expectEqualStrings("close", built.text_at(first.name_token().?));
    try std.testing.expectEqualStrings("c_int", first.as_function().?.returns().?.text(source));
    try std.testing.expectEqual(null, first.as_function().?.body());
    try std.testing.expectEqualStrings("open", built.text_at(second.name_token().?));
    try std.testing.expect(second.as_function().?.body() != null);
}

test "a python assignment lists only the names bound by its targets" {
    const Case = struct {
        name: ?[]const u8,
        names: []const []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .name = "total", .names = &.{"total"}, .source = "total: int = other\n" },
        .{ .name = "total", .names = &.{"total"}, .source = "total: int\n" },
        .{ .name = "first", .names = &.{"first"}, .source = "first = second\n" },
        .{ .name = null, .names = &.{ "first", "rest" }, .source = "first, *rest = values\n" },
        .{
            .name = null,
            .names = &.{ "first", "second", "third" },
            .source = "(first, (second, third)) = value\n",
        },
        .{ .name = "total", .names = &.{"total"}, .source = "(total) = 5\n" },
        .{ .name = "total", .names = &.{"total"}, .source = "((total)) = 5\n" },
        .{ .name = "total", .names = &.{"total"}, .source = "(total): int = 5\n" },
        .{ .name = null, .names = &.{"total"}, .source = "items[0] = total = value\n" },
        .{
            .name = null,
            .names = &.{ "first", "second", "third", "fourth" },
            .source = "(first, second) = [third, fourth] = value\n",
        },
        .{
            .name = null,
            .names = &.{"d"},
            .source = "a.b, items[c], (d, *e.f) = values\n",
        },
        .{ .name = null, .names = &.{}, .source = "items[0] = 1\n" },
        .{ .name = null, .names = &.{}, .source = "self.x: int = 1\n" },
        .{ .name = null, .names = &.{}, .source = "[] = values\n" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.python, case.source);
        defer built.deinit();

        const held = built.first(.declaration);
        const declaration = held.as_declaration().?;

        if (case.name) |expected| {
            try std.testing.expectEqualStrings(expected, built.text_at(declaration.name_token().?));
        } else {
            try std.testing.expectEqual(null, declaration.name_token());
        }

        if (case.names.len > 0) {
            try names_expect(&built, held, case.names);
        } else {
            var names = declaration.names();

            try std.testing.expectEqual(0, names.count());

            const rest = names.next();

            try std.testing.expectEqual(null, rest);
        }
    }
}

test "a python call unwraps parentheses and leaves dynamic callees unnamed" {
    const Case = struct {
        name: ?[]const u8,
        receiver: ?[]const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .name = null, .receiver = null, .source = "handlers[0](value)\n" },
        .{ .name = null, .receiver = null, .source = "build()(value)\n" },
        .{ .name = null, .receiver = null, .source = "(first or second)(value)\n" },
        .{ .name = "parse", .receiver = null, .source = "(parse)(value)\n" },
        .{ .name = "parse", .receiver = null, .source = "((parse))(value)\n" },
        .{ .name = "step", .receiver = "parser", .source = "(parser.step)(value)\n" },
        .{ .name = "step", .receiver = "parser", .source = "((parser.step))(value)\n" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.python, case.source);
        defer built.deinit();

        const call = built.first(.call).as_call().?;

        if (case.name) |expected| {
            try std.testing.expectEqualStrings(expected, built.text_at(call.name_token().?));
        } else {
            try std.testing.expectEqual(null, call.name_token());
        }

        if (case.receiver) |expected| {
            try std.testing.expectEqualStrings(expected, call.receiver().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, call.receiver());
        }
    }
}

test "a python lambda has no name even when its body is a name" {
    const sources = [_][]const u8{
        "lambda value: value\n",
        "lambda: default\n",
        "lambda x=default: 1\n",
        "bound = lambda left, right: left\n",
    };

    for (sources) |source| {
        var built: Built = undefined;

        try built.init(.python, source);
        defer built.deinit();

        const lambda = built.first(.lambda);
        const function = lambda.as_function().?;

        try std.testing.expectEqual(null, function.name_token());
        try std.testing.expectEqual(null, lambda.name_token());
        try std.testing.expect(function.is_anonymous());
    }
}

test "operation operator tokens skip comments between operands" {
    const Case = struct {
        language: Language,
        operators: []const []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .language = .python,
            .operators = &.{"+"},
            .source = "held = (first # note\n + second)\n",
        },
        .{
            .language = .python,
            .operators = &.{ "<", "is", "not" },
            .source = "held = (first # a\n < second # b\n is # c\n not third)\n",
        },
        .{
            .language = .python,
            .operators = &.{"not"},
            .source = "held = (not # note\n first)\n",
        },
        .{
            .language = .zig,
            .operators = &.{"orelse"},
            .source = "fn run() void {\n    const held = one orelse // fallback\n" ++
                "        two;\n    _ = held;\n}\n",
        },
        .{
            .language = .zig,
            .operators = &.{"+"},
            .source = "fn run() void {\n    const held = one // left\n" ++
                "        + // right\n        two;\n    _ = held;\n}\n",
        },
        .{
            .language = .rust,
            .operators = &.{"+"},
            .source = "fn run() -> u32 {\n    return one /* note */ + two;\n}\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const operation = operation_first(&built);

        try operators_expect(&built, operation, case.operators);
    }
}

test "a python import reports whether it uses a wildcard" {
    const Case = struct {
        source: []const u8,
        wildcard: bool,
    };

    const cases = [_]Case{
        .{ .source = "from package import *\n", .wildcard = true },
        .{ .source = "from . import *\n", .wildcard = true },
        .{ .source = "from package import item\n", .wildcard = false },
        .{ .source = "from package import item as other\n", .wildcard = false },
        .{ .source = "import package\n", .wildcard = false },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.python, case.source);
        defer built.deinit();

        const import = built.first(.import).as_import().?;

        try std.testing.expectEqual(case.wildcard, import.is_wildcard());
    }
}

test "a javascript arrow with a bare parameter reads its parameter and span" {
    const Case = struct {
        is_async: bool,
        name: ?[]const u8,
        source: []const u8,
        span: []const u8,
    };

    const cases = [_]Case{
        .{
            .is_async = false,
            .name = "sector",
            .source = "export const read = sector => { return sector * 2; };\n",
            .span = "sector",
        },
        .{
            .is_async = true,
            .name = "item",
            .source = "const load = async item => item + 1;\n",
            .span = "item",
        },
        .{
            .is_async = false,
            .name = "async",
            .source = "const plain = async => async + 1;\n",
            .span = "async",
        },
        .{
            .is_async = false,
            .name = "sector",
            .source = "export const read = (sector) => { return sector * 2; };\n",
            .span = "(sector)",
        },
        .{
            .is_async = false,
            .name = null,
            .source = "const zero = () => 1;\n",
            .span = "()",
        },
    };

    for ([_]Language{ .javascript, .typescript }) |language| {
        for (cases) |case| {
            var built: Built = undefined;

            try built.init(language, case.source);
            defer built.deinit();

            const arrow = built.first(.lambda);
            const function = arrow.as_function().?;
            var parameters: [4]Parameter = undefined;
            const count = parameters_collect(function, &parameters);

            try std.testing.expectEqual(case.is_async, function.is_async());
            try std.testing.expectEqualStrings(
                case.span,
                function.parameters_span().?.text(case.source),
            );

            if (case.name) |expected| {
                try std.testing.expectEqual(1, count);
                try std.testing.expectEqualStrings(expected, built.text_at(parameters[0].name.?));
                try std.testing.expectEqualStrings(expected, parameters[0].node.text(case.source));
                try std.testing.expect(parameters[0].node.is_inside_signature());
                try std.testing.expect(!function.body().?.is_inside_signature());
            } else {
                try std.testing.expectEqual(0, count);
            }
        }
    }
}

test "a destructured parameter stays unnamed and undefined keeps its name" {
    const Case = struct {
        default: ?[]const u8,
        name: ?[]const u8,
        source: []const u8,
        variadic: bool,
    };

    const cases = [_]Case{
        .{
            .default = null,
            .name = null,
            .source = "export function sum([first, second]) { return first + second; }\n",
            .variadic = false,
        },
        .{
            .default = null,
            .name = null,
            .source = "const f = ([s = 1]) => s;\n",
            .variadic = false,
        },
        .{
            .default = null,
            .name = null,
            .source = "const f = ([...rest]) => rest;\n",
            .variadic = false,
        },
        .{
            .default = null,
            .name = null,
            .source = "const f = ({ ...rest }) => rest;\n",
            .variadic = false,
        },
        .{
            .default = "[1]",
            .name = null,
            .source = "const f = ([a] = [1]) => a;\n",
            .variadic = false,
        },
        .{
            .default = null,
            .name = null,
            .source = "const f = (...[a]) => a;\n",
            .variadic = true,
        },
        .{
            .default = "1",
            .name = "undefined",
            .source = "const f = (undefined = 1) => undefined;\n",
            .variadic = false,
        },
        .{
            .default = null,
            .name = "undefined",
            .source = "const f = (...undefined) => undefined;\n",
            .variadic = true,
        },
    };

    for ([_]Language{ .javascript, .typescript }) |language| {
        for (cases) |case| {
            var built: Built = undefined;

            try built.init(language, case.source);
            defer built.deinit();

            const holder = if (built.index_of(.function).len > 0)
                built.first(.function)
            else
                built.first(.lambda);

            var parameters: [4]Parameter = undefined;

            try std.testing.expectEqual(1, parameters_collect(holder.as_function().?, &parameters));
            try std.testing.expectEqual(case.variadic, parameters[0].variadic);

            if (case.name) |expected| {
                try std.testing.expectEqualStrings(expected, built.text_at(parameters[0].name.?));
            } else {
                try std.testing.expectEqual(null, parameters[0].name);
            }

            if (case.default) |expected| {
                try std.testing.expectEqualStrings(
                    expected,
                    parameters[0].default.?.text(case.source),
                );
            } else {
                try std.testing.expectEqual(null, parameters[0].default);
            }
        }
    }
}

test "a javascript parameter named undefined stays named alongside plain parameters" {
    const source = "(function (window, undefined) { return window; })();\n";

    for ([_]Language{ .javascript, .typescript }) |language| {
        var built: Built = undefined;

        try built.init(language, source);
        defer built.deinit();

        const function = built.first(.function).as_function().?;
        var parameters: [4]Parameter = undefined;

        try std.testing.expectEqual(2, parameters_collect(function, &parameters));
        try std.testing.expectEqualStrings("window", built.text_at(parameters[0].name.?));
        try std.testing.expectEqualStrings("undefined", built.text_at(parameters[1].name.?));
    }
}

test "a typescript async overload signature reads as async" {
    const source =
        "export abstract class H {\n" ++
        "    async go(url: string): Promise<void>;\n" ++
        "    async go(url: string, kind: number): Promise<void>;\n" ++
        "    async go(url: string, kind?: number): Promise<void> {}\n" ++
        "    syncGo(url: string): void;\n" ++
        "    syncGo(url: string): void {}\n" ++
        "    abstract async load(): Promise<void>;\n" ++
        "    async(): void {}\n" ++
        "}\n" ++
        "export async function f(a: string): Promise<void>;\n" ++
        "export async function f(a: string): Promise<void> {}\n" ++
        "export function g(a: string): void;\n" ++
        "export function g(a: string): void {}\n";

    const expected = [_]bool{
        true,
        true,
        true,
        false,
        false,
        true,
        false,
        true,
        true,
        false,
        false,
    };

    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    const positions = built.index_of(.function);

    try std.testing.expectEqual(expected.len, positions.len);

    for (positions, expected) |position, wanted| {
        const function = built.view(position).as_function().?;

        try std.testing.expectEqual(wanted, function.is_async());
    }
}

test "a typescript type level import does not cast as a call" {
    const source =
        "export function load(): Promise<typeof import(\"node:fs\")> {\n" ++
        "    return import(\"node:fs\");\n" ++
        "}\n" ++
        "export let cache: typeof import(\"node:path\") | undefined;\n" ++
        "export let prop: import(\"node:path\").ParsedPath | undefined;\n" ++
        "export let generic: typeof import(\"node:path\").join<string>;\n" ++
        "export const cast = val as import(\"node:fs\").Stats;\n" ++
        "export const runtimeCast = import(\"node:fs\") as Promise<unknown>;\n" ++
        "export const angle = <import(\"node:fs\").Stats>val;\n" ++
        "export const runtimeAngle = <unknown>import(\"node:fs\");\n" ++
        "export type Mod = import(\"node:fs\");\n" ++
        "export const sat = val satisfies import(\"node:fs\").Stats;\n" ++
        "export const runtimeSat = import(\"node:fs\") satisfies Promise<unknown>;\n";

    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    var runtime_calls: u32 = 0;
    var type_imports: u32 = 0;

    for (built.index_of(.call)) |position| {
        try std.testing.expect(built.view(position).as_call() != null);
        runtime_calls += 1;
    }

    for (built.index_of(.type)) |position| {
        if (built.view(position).javascript.kind() == .import_type) type_imports += 1;
    }

    try std.testing.expectEqual(4, runtime_calls);
    try std.testing.expectEqual(8, type_imports);
}

test "a typescript field keeps its name past modifiers and decorators" {
    const source =
        "class Tree {\n" ++
        "    private parent: Tree | undefined;\n" ++
        "    public override readonly label = \"\";\n" ++
        "    protected count: number;\n" ++
        "    private readonly onComponentEnter;\n" ++
        "    @Input() @Output() private title?: string;\n" ++
        "    @Input() tag = \"x\";\n" ++
        "    private = 1;\n" ++
        "}\n";

    const Expected = struct { name: []const u8, typed: bool, value: ?[]const u8 };

    const expected = [_]Expected{
        .{ .name = "parent", .typed = true, .value = null },
        .{ .name = "label", .typed = false, .value = "\"\"" },
        .{ .name = "count", .typed = true, .value = null },
        .{ .name = "onComponentEnter", .typed = false, .value = null },
        .{ .name = "title", .typed = true, .value = null },
        .{ .name = "tag", .typed = false, .value = "\"x\"" },
        .{ .name = "private", .typed = false, .value = "1" },
    };

    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    var fields = built.first(.@"struct").as_container().?.fields();

    try std.testing.expectEqual(expected.len, fields.count());

    for (expected) |wanted| {
        const field = fields.next().?.as_field().?;

        try std.testing.expectEqualStrings(wanted.name, built.text_at(field.name_token().?));
        try std.testing.expectEqual(wanted.typed, field.type_of() != null);

        if (wanted.value) |value| {
            try std.testing.expectEqualStrings(value, field.value().?.text(source));
        } else {
            try std.testing.expectEqual(null, field.value());
        }
    }
}

test "a javascript decorated field keeps its name and has no value without equal" {
    const source =
        "class Held {\n" ++
        "    @Annotateme() property;\n" ++
        "    @decorators[0];\n" ++
        "    @Tag() value = 2;\n" ++
        "}\n";

    var built: Built = undefined;

    try built.init(.javascript, source);
    defer built.deinit();

    var fields = built.first(.@"struct").as_container().?.fields();
    const first = fields.next().?.as_field().?;
    const second = fields.next().?.as_field().?;
    const third = fields.next().?.as_field().?;

    try std.testing.expectEqualStrings("property", built.text_at(first.name_token().?));
    try std.testing.expectEqual(null, first.value());
    try std.testing.expectEqualStrings("[", built.text_at(second.name_token().?));
    try std.testing.expectEqual(null, second.value());
    try std.testing.expectEqualStrings("value", built.text_at(third.name_token().?));
    try std.testing.expectEqualStrings("2", third.value().?.text(source));
}

test "typescript classes abstract classes interfaces and enums report their names" {
    const source =
        "class Declared {}\n" ++
        "const expr = class Named {};\n" ++
        "const anon = class {};\n" ++
        "abstract class Base {}\n" ++
        "interface Shape {}\n" ++
        "enum Color { Red }\n";

    const expected = [_]?[]const u8{ "Declared", "Named", null, "Base", "Shape", "Color" };
    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    var seen: usize = 0;

    for (built.index_of(.@"struct")) |position| {
        const held = built.view(position);
        const container = held.as_container() orelse continue;
        const wanted = expected[seen];

        seen += 1;

        if (wanted) |name| {
            try std.testing.expectEqualStrings(name, built.text_at(container.name_token().?));
            try std.testing.expectEqualStrings(name, built.text_at(held.name_token().?));
        } else {
            try std.testing.expectEqual(null, container.name_token());
            try std.testing.expectEqual(null, held.name_token());
        }
    }

    try std.testing.expectEqual(expected.len, seen);
}

test "a javascript declaration lists every destructured binding and skips initializers" {
    const Case = struct {
        names: []const []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .names = &.{ "a", "c", "rest" },
            .source = "const { a, b: c, ...rest } = source;\n",
        },
        .{
            .names = &.{ "x", "y", "z" },
            .source = "let [x, [y], z = 1] = list;\n",
        },
        .{
            .names = &.{"first"},
            .source = "const first = second;\n",
        },
        .{
            .names = &.{ "bound", "d", "f", "h" },
            .source = "const { [key]: bound, d = fallback, e: { f, g: h = 0 } = alt } = obj;\n",
        },
        .{
            .names = &.{ "second", "tail" },
            .source = "const [, second, , ...tail] = arr;\n",
        },
        .{
            .names = &.{ "one", "three", "four" },
            .source = "var one = a, { two: three } = b, [four] = c;\n",
        },
        .{ .names = &.{}, .source = "const {} = source;\n" },
        .{ .names = &.{}, .source = "const [] = list;\n" },
    };

    for ([_]Language{ .javascript, .typescript }) |language| {
        for (cases) |case| {
            var built: Built = undefined;

            try built.init(language, case.source);
            defer built.deinit();

            const statement = nth_declaration(&built, .declaration, 0).?;

            if (case.names.len > 0) {
                try names_expect(&built, statement, case.names);
            } else {
                var names = statement.as_declaration().?.names();

                try std.testing.expectEqual(0, names.count());

                const extra = names.next();

                try std.testing.expectEqual(null, extra);
            }

            if (built.index_of(.declaration).len == 2) {
                const declarator = nth_declaration(&built, .declaration, 1).?;

                if (case.names.len > 0) {
                    try names_expect(&built, declarator, case.names);
                } else {
                    try std.testing.expectEqual(0, declarator.as_declaration().?.names().count());
                }
            }
        }
    }
}

test "a typescript interface container reads the bases it extends" {
    const Case = struct {
        bases: []const []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .bases = &.{}, .source = "interface Plain { a: number; }\n" },
        .{ .bases = &.{ "I", "K" }, .source = "interface J extends I, K { b: number; }\n" },
        .{
            .bases = &.{ "Ns.Base", "Generic" },
            .source = "interface Sub extends Ns.Base, Generic<number> {}\n",
        },
        .{
            .bases = &.{"Ns.Generic"},
            .source = "interface Deep extends Ns.Generic<string, number> {}\n",
        },
        .{ .bases = &.{}, .source = "class A implements I { a = 1; }\n" },
        .{ .bases = &.{"A"}, .source = "class B extends A implements I, J { b = 2; }\n" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.typescript, case.source);
        defer built.deinit();

        const container = built.first(.@"struct").as_container().?;
        var bases = container.bases();

        try std.testing.expectEqual(case.bases.len, bases.count());

        for (case.bases) |wanted| {
            const base = bases.next() orelse return error.TestUnexpectedResult;

            try std.testing.expectEqualStrings(wanted, base.text(case.source));
        }

        const extra = bases.next();

        try std.testing.expectEqual(null, extra);
    }
}

test "a typescript enum lists both plain and initialized members as fields" {
    const source =
        "enum Empty {}\n" ++
        "enum Plain { Red, Green }\n" ++
        "enum Mixed { Red, Green = 2, Blue }\n" ++
        "const enum Flags { None, Read = 1 }\n";

    var built: Built = undefined;

    try built.init(.typescript, source);
    defer built.deinit();

    const empty = built.nth(.@"struct", 0).as_container().?;
    const plain = built.nth(.@"struct", 1).as_container().?;
    const mixed = built.nth(.@"struct", 2).as_container().?;
    const flags = built.nth(.@"struct", 3).as_container().?;

    try std.testing.expectEqual(0, empty.fields().count());
    try std.testing.expectEqual(2, plain.fields().count());
    try std.testing.expectEqual(3, mixed.fields().count());
    try std.testing.expectEqual(2, flags.fields().count());

    var mixed_fields = mixed.fields();
    const red = mixed_fields.next().?.as_field().?;
    const green = mixed_fields.next().?.as_field().?;

    try std.testing.expectEqualStrings("Red", built.text_at(red.name_token().?));
    try std.testing.expectEqual(null, red.type_of());
    try std.testing.expectEqual(null, red.value());
    try std.testing.expectEqualStrings("Green", built.text_at(green.name_token().?));
    try std.testing.expectEqual(null, green.type_of());
    try std.testing.expectEqualStrings("2", green.value().?.text(source));

    const blue = mixed_fields.next().?.as_field().?;

    try std.testing.expectEqualStrings("Blue", built.text_at(blue.name_token().?));
    try std.testing.expectEqual(null, blue.value());
}

test "javascript using and await using declarations read as constant" {
    const source =
        "async function run() {\n" ++
        "    const a = 1;\n" ++
        "    using b = open();\n" ++
        "    await using c = openAsync();\n" ++
        "    let d = 2;\n" ++
        "    var e = 3;\n" ++
        "}\n";

    const expected = [_]bool{ true, true, true, true, true, true, false, false, false, false };

    for ([_]Language{ .javascript, .typescript }) |language| {
        var built: Built = undefined;

        try built.init(language, source);
        defer built.deinit();

        var seen: usize = 0;

        for (built.index_of(.declaration)) |position| {
            const declaration = built.view(position).as_declaration() orelse continue;

            try std.testing.expectEqual(expected[seen], declaration.is_constant());
            try std.testing.expectEqual(!expected[seen], declaration.is_mutable());

            seen += 1;
        }

        try std.testing.expectEqual(expected.len, seen);
    }
}

test "a javascript new expression without parentheses has no arguments" {
    const source =
        "const a = new Map;\n" ++
        "const b = new Map();\n" ++
        "const c = new x.Y;\n" ++
        "const d = new Map([1]);\n";

    const counts = [_]u32{ 0, 0, 0, 1 };
    const names = [_][]const u8{ "Map", "Map", "Y", "Map" };

    for ([_]Language{ .javascript, .typescript }) |language| {
        var built: Built = undefined;

        try built.init(language, source);
        defer built.deinit();

        const calls = built.index_of(.call);

        try std.testing.expectEqual(counts.len, calls.len);

        for (calls, counts, names) |position, wanted_count, wanted_name| {
            const call = built.view(position).as_call().?;

            try std.testing.expectEqual(wanted_count, call.arguments().count());
            try std.testing.expectEqualStrings(wanted_name, built.text_at(call.name_token().?));
        }
    }
}

test "a javascript call unwraps callee wrappers and leaves subscripts unnamed" {
    const Case = struct {
        language: Language,
        name: ?[]const u8,
        receiver: ?[]const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .language = .javascript,
            .name = "walk",
            .receiver = null,
            .source = "(walk)(n - 1);\n",
        },
        .{ .language = .javascript, .name = "walk", .receiver = null, .source = "((walk))(n);\n" },
        .{
            .language = .typescript,
            .name = "walk",
            .receiver = null,
            .source = "(walk as Step)(n - 1);\n",
        },
        .{
            .language = .typescript,
            .name = "walk",
            .receiver = null,
            .source = "(<Step>walk)(n - 1);\n",
        },
        .{
            .language = .typescript,
            .name = "walk",
            .receiver = null,
            .source = "(walk satisfies Step)(n - 1);\n",
        },
        .{ .language = .typescript, .name = "walk", .receiver = null, .source = "walk!(n - 1);\n" },
        .{
            .language = .typescript,
            .name = "walk",
            .receiver = null,
            .source = "(walk<number>)(n - 1);\n",
        },
        .{
            .language = .typescript,
            .name = "walk",
            .receiver = "obj",
            .source = "(obj.walk as Step)!(n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = null,
            .receiver = null,
            .source = "table[walk](n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = "\"run\"",
            .receiver = "obj",
            .source = "obj[\"run\"](n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = "run",
            .receiver = "obj",
            .source = "obj[`run`](n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = null,
            .receiver = null,
            .source = "obj[`a${b}`](n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = null,
            .receiver = null,
            .source = "obj[\"\"](n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = null,
            .receiver = null,
            .source = "build()(n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = null,
            .receiver = null,
            .source = "(first || second)(n - 1);\n",
        },
        .{
            .language = .javascript,
            .name = null,
            .receiver = null,
            .source = "(0, obj.walk)(n - 1);\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const call = built.first(.call).as_call().?;

        if (case.name) |expected| {
            try std.testing.expectEqualStrings(expected, built.text_at(call.name_token().?));
        } else {
            try std.testing.expectEqual(null, call.name_token());
        }

        if (case.receiver) |expected| {
            try std.testing.expectEqualStrings(expected, call.receiver().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, call.receiver());
        }
    }

    const subscript_calls =
        "obj[\"publish\"](e); obj['reduce'](f, {}); obj[`deepEqual`](a, b);\n" ++
        "obj?.[\"set\"](e); a?.b['get'](e); obj?.[`add`]?.(e); obj?.[(\"has\")](e);\n" ++
        "obj[`'a'`](e);\n";

    var built: Built = undefined;

    try built.init(.javascript, subscript_calls);
    defer built.deinit();

    const expected_names = [_][]const u8{
        "publish",
        "reduce",
        "deepEqual",
        "set",
        "get",
        "add",
        "has",
        "'a'",
    };

    var seen: u32 = 0;

    for (built.index_of(.call)) |position| {
        const call = built.view(position).as_call().?;

        try std.testing.expectEqualStrings(expected_names[seen], call.name_text(built.source).?);

        seen += 1;
    }

    try std.testing.expectEqual(expected_names.len, seen);
}

const RustClosureCase = struct {
    body: []const u8,
    count: u32,
    is_async: bool = false,
    names: []const ?[]const u8,
    returns: ?[]const u8 = null,
    source: []const u8,
    span: []const u8,
    types: []const ?[]const u8,
};

fn rust_closure_expect(case: *const RustClosureCase) !void {
    assert(case.count == case.names.len);
    assert(case.count == case.types.len);

    var built: Built = undefined;

    try built.init(.rust, case.source);
    defer built.deinit();

    const closure = built.first(.lambda).as_function().?;
    var parameters: [8]Parameter = undefined;
    const count = parameters_collect(closure, &parameters);

    try std.testing.expectEqual(case.is_async, closure.is_async());
    try std.testing.expectEqual(null, closure.name_token());
    try std.testing.expectEqual(case.count, count);
    try std.testing.expectEqualStrings(case.span, closure.parameters_span().?.text(case.source));
    try std.testing.expectEqualStrings(case.body, closure.body().?.text(case.source));
    try std.testing.expect(!closure.body().?.is_inside_signature());

    if (case.returns) |wanted| {
        try std.testing.expectEqualStrings(wanted, closure.returns().?.text(case.source));
        try std.testing.expectEqualStrings(wanted, closure.returns_span().?.text(case.source));
    } else {
        try std.testing.expectEqual(null, closure.returns());
        try std.testing.expectEqual(null, closure.returns_span());
    }

    for (0..count) |index| {
        try std.testing.expect(parameters[index].node.is_inside_signature());

        if (case.names[index]) |wanted| {
            try std.testing.expectEqualStrings(wanted, built.text_at(parameters[index].name.?));
        } else {
            try std.testing.expectEqual(null, parameters[index].name);
        }

        if (case.types[index]) |wanted| {
            try std.testing.expectEqualStrings(
                wanted,
                parameters[index].type_of.?.text(case.source),
            );
        } else {
            try std.testing.expectEqual(null, parameters[index].type_of);
        }
    }
}

test "a rust closure spans its bars and reads typed untyped and pattern parameters" {
    const cases = [_]RustClosureCase{
        .{
            .body = "{ a }",
            .count = 8,
            .names = &.{ "a", "b", "c", "d", "e", "f", "g", "h" },
            .returns = "u8",
            .source = "fn main() { let wide = " ++
                "|a: u8, b: u8, c: u8, d: u8, e: u8, f: u8, g: u8, h: u8| -> u8 { a }; }\n",
            .span = "|a: u8, b: u8, c: u8, d: u8, e: u8, f: u8, g: u8, h: u8|",
            .types = &.{ "u8", "u8", "u8", "u8", "u8", "u8", "u8", "u8" },
        },
        .{
            .body = "{ start + end }",
            .count = 2,
            .names = &.{ "start", "end" },
            .returns = "u32",
            .source = "fn main() { let pair = " ++
                "|start: u32, end: u32| -> u32 { start + end }; }\n",
            .span = "|start: u32, end: u32|",
            .types = &.{ "u32", "u32" },
        },
        .{
            .body = "a + b",
            .count = 2,
            .names = &.{ "a", "b" },
            .source = "fn main() { let f = |a, b| a + b; }\n",
            .span = "|a, b|",
            .types = &.{ null, null },
        },
        .{
            .body = "{ a + b }",
            .count = 2,
            .names = &.{ "a", "b" },
            .returns = "u32",
            .source = "fn main() { let f = |a, b: u32,| -> u32 { a + b }; }\n",
            .span = "|a, b: u32,|",
            .types = &.{ null, "u32" },
        },
        .{
            .body = "e",
            .count = 4,
            .names = &.{ null, null, null, "e" },
            .source = "fn main() { let f = |(a, b): (u32, u32), _, (c, d), mut e| e; }\n",
            .span = "|(a, b): (u32, u32), _, (c, d), mut e|",
            .types = &.{ "(u32, u32)", null, null, null },
        },
    };

    for (cases) |case| try rust_closure_expect(&case);
}

test "a zero-parameter rust closure spans its bars across qualifiers" {
    const cases = [_]RustClosureCase{
        .{
            .body = "1",
            .count = 0,
            .names = &.{},
            .source = "fn main() { let f = || 1; }\n",
            .span = "||",
            .types = &.{},
        },
        .{
            .body = "1",
            .count = 0,
            .is_async = true,
            .names = &.{},
            .source = "fn main() { let f = async move || 1; }\n",
            .span = "||",
            .types = &.{},
        },
        .{
            .body = "{ \"\" }",
            .count = 0,
            .names = &.{},
            .returns = "&'a str",
            .source = "fn main() { let f = for<'a> || -> &'a str { \"\" }; }\n",
            .span = "||",
            .types = &.{},
        },
        .{
            .body = "1",
            .count = 0,
            .names = &.{},
            .source = "fn main() { let f = static || 1; }\n",
            .span = "||",
            .types = &.{},
        },
        .{
            .body = "1",
            .count = 0,
            .names = &.{},
            .source = "fn main() { let f = | | 1; }\n",
            .span = "| |",
            .types = &.{},
        },
    };

    for (cases) |case| try rust_closure_expect(&case);
}

test "a rust call leaves its type arguments and attributes out of its arguments" {
    const cases = [_]struct { arguments: []const []const u8, source: []const u8 }{
        .{
            .arguments = &.{ "a", "b" },
            .source = "fn main() { held.method::<u8, 3>(a, b); }\n",
        },
        .{ .arguments = &.{}, .source = "fn main() { held.collect::<Vec<_>>(); }\n" },
        .{ .arguments = &.{"a"}, .source = "fn main() { held.method(a,); }\n" },
        .{ .arguments = &.{"a"}, .source = "fn main() { helper::<fn(u8) -> u8>(a); }\n" },
        .{ .arguments = &.{ "a", "(b, 1)" }, .source = "fn main() { (helper)(a, (b, 1)); }\n" },
        .{ .arguments = &.{ "a", "b" }, .source = "fn main() { helper(#[cfg(x)] a, b); }\n" },
        .{
            .arguments = &.{ "|a| a", "&b" },
            .source = "fn main() { held.method(|a| a, #[rustfmt::skip] &b); }\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        var built: Built = undefined;

        try built.init(.rust, case.source);
        defer built.deinit();

        var arguments = built.first(.call).as_call().?.arguments();

        try std.testing.expectEqual(case.arguments.len, arguments.count());

        for (case.arguments) |wanted| {
            const argument = arguments.next().?;

            try std.testing.expectEqualStrings(wanted, argument.span().text(case.source));
        }
    }
}

test "a rust closure body is the block a fn body is" {
    const cases = [_]struct { kind: rust.Kind = .block, source: []const u8 }{
        .{ .source = "fn main() { let f = || { a(); b(); return 1; }; }\n" },
        .{ .source = "fn main() { let f = move |x: u32| -> u32 { a(); b(); return x; }; }\n" },
        .{ .source = "fn main() { let f = |x| 'a: { a(); b(); return x; }; }\n" },
        .{ .source = "fn main() { let f = async |x| { a(); b(); return x; }; }\n" },
        .{ .kind = .expr_unsafe, .source = "fn main() { let f = || unsafe { a() }; }\n" },
        .{ .kind = .expr_async, .source = "fn main() { let f = || async { a() }; }\n" },
        .{ .kind = .expr_call, .source = "fn main() { let f = || a(); }\n" },
    };

    const reference = "fn f() { a(); b(); return 1; }\n";
    var fn_built: Built = undefined;

    try fn_built.init(.rust, reference);
    defer fn_built.deinit();

    const whole = fn_built.view(fn_built.index_of(.function)[0]).as_function().?.body().?;

    try std.testing.expectEqual(rust.Kind.block, whole.rust.kind());

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        var built: Built = undefined;

        try built.init(.rust, case.source);
        defer built.deinit();

        const body = built.view(built.index_of(.lambda)[0]).as_function().?.body().?;

        try std.testing.expectEqual(case.kind, body.rust.kind());

        if (case.kind == .block) {
            var children = body.children();
            var wanted = whole.children();

            try std.testing.expectEqual(wanted.count(), children.count());
        }
    }
}

test "a rust closure keeps its own bars and return type separate from nested forms" {
    const nested = "fn main() {\n" ++
        "    let f = |a: [u8; 1 | 2]| |b| a[0] | b;\n" ++
        "    let g = |f: fn(u32) -> u32| f(1);\n" ++
        "    let h = |x: u32| -> u32 { x };\n" ++
        "    let k = |x: u32| x;\n" ++
        "    let m = || a || b;\n" ++
        "}\n";

    var built: Built = undefined;

    try built.init(.rust, nested);
    defer built.deinit();

    const lambdas = built.index_of(.lambda);

    try std.testing.expectEqual(6, lambdas.len);

    const outer = built.view(lambdas[0]).as_function().?;
    const inner = built.view(lambdas[1]).as_function().?;

    try std.testing.expectEqualStrings("|a: [u8; 1 | 2]|", outer.parameters_span().?.text(nested));
    try std.testing.expectEqual(1, outer.parameters().count());
    try std.testing.expectEqual(null, outer.returns());

    try std.testing.expectEqualStrings("|b|", inner.parameters_span().?.text(nested));
    try std.testing.expectEqual(1, inner.parameters().count());
    try std.testing.expectEqual(null, inner.returns());

    const fn_parameter = built.view(lambdas[2]).as_function().?;

    try std.testing.expectEqualStrings(
        "|f: fn(u32) -> u32|",
        fn_parameter.parameters_span().?.text(nested),
    );
    try std.testing.expectEqual(null, fn_parameter.returns());

    const typed_returned = built.view(lambdas[3]).as_function().?;

    try std.testing.expectEqualStrings("|x: u32|", typed_returned.parameters_span().?.text(nested));
    try std.testing.expectEqualStrings("u32", typed_returned.returns().?.text(nested));
    try std.testing.expectEqualStrings("u32", typed_returned.returns_span().?.text(nested));

    const bare_returned = built.view(lambdas[4]).as_function().?;

    try std.testing.expectEqualStrings("|x: u32|", bare_returned.parameters_span().?.text(nested));
    try std.testing.expectEqual(null, bare_returned.returns());
    try std.testing.expectEqual(null, bare_returned.returns_span());

    const or_body = built.view(lambdas[5]).as_function().?;

    try std.testing.expectEqualStrings("||", or_body.parameters_span().?.text(nested));
    try std.testing.expectEqual(0, or_body.parameters().count());
    try std.testing.expectEqualStrings("a || b", or_body.body().?.text(nested));
}

test "TIGER-1865 a type parameter list is found on every node that holds one" {
    const cases = [_]struct { language: Language, list_count: u32, source: []const u8 }{
        .{
            .language = .python,
            .list_count = 4,
            .source = "type Pair[T] = tuple[T, T]\n\n\nclass Held[T](list[T]):\n" ++
                "    def first[U](self, other: U) -> T:\n        return self[0]\n\n" ++
                "    async def last[U](self, other: U) -> T:\n        return self[-1]\n",
        },
        .{
            .language = .rust,
            .list_count = 11,
            .source = "struct One<T>(T);\n\nunion Two<T: Copy> {\n    a: T,\n}\n\n" ++
                "enum Three<T> {\n    A(T),\n    B,\n}\n\ntype Four<T> = One<T>;\n\n" ++
                "trait Five<T>: Sized {\n    type Item<U>;\n\n" ++
                "    fn act<U>(&self, held: U);\n}\n\n" ++
                "impl<T> Five<T> for One<T> {\n    type Item<U> = U;\n\n" ++
                "    fn act<U>(&self, held: U) {}\n}\n\n" ++
                "impl One<u8> {\n    fn plain(&self) {}\n\n" ++
                "    fn typed<U>(&self, held: U) {}\n}\n",
        },
        .{
            .language = .typescript,
            .list_count = 18,
            .source = "type A<T> = <U>(held: U) => T;\ntype B = new <T>(held: T) => T;\n\n" ++
                "interface C<T> {\n    <U>(held: U): T;\n    new <U>(held: U): T;\n" ++
                "    act<U>(held: U): T;\n}\n\nabstract class D<T> {\n" ++
                "    abstract act<U>(held: U): T;\n\n    run<U>(held: U): void {}\n}\n\n" ++
                "class E<T> {}\n\nconst f = class<T> {};\n\n" ++
                "function g<T>(held: T): void;\nfunction g<T>(held: T) {}\n\n" ++
                "function* h<T>(held: T) {}\n\nconst i = function <T>(held: T) {};\n" ++
                "const j = function* <T>(held: T) {};\nconst k = <T>(held: T) => held;\n",
        },
    };

    for (&cases) |*case| {
        var built: Built = undefined;

        try built.init(case.language, case.source);
        defer built.deinit();

        const list_count = try generics_answer(&built);

        try std.testing.expectEqual(case.list_count, list_count);
    }
}

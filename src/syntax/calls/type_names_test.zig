const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const Span = @import("../../stdx.zig").bounded.Span;
const TypeNames = @import("type_names.zig").TypeNames;
const View = @import("../view.zig").View;
const container_name_of = @import("../calls.zig").container_name_of;
const javascript = @import("javascript.zig");
const namespaces = @import("namespaces.zig");
const none = @import("type_names.zig").none;
const python_scope_of = @import("../front.zig").python_scope_of;
const types_named = @import("type_names.zig").types_named;

const Program = struct {
    depth: u32,
    form: *const Form,
    gpa: std.mem.Allocator,
    opened: [depth_max]Opened,
    out: std.ArrayList(u8),
    random: std.Random,

    const Opened = struct {
        close: []const u8,
        statements: u32,
    };

    fn body_write(program: *Program) !void {
        assert(program.depth == 0);
        assert(program.form.wrappers.len > 0);

        const leaves = program.form.leaves;
        const wrappers = program.form.wrappers;
        var statements = program.random.intRangeAtMost(u32, 1, statement_count_max);

        for (0..step_count_max) |_| {
            if (statements == 0) {
                if (program.depth == 0) return;

                statements = try program.wrapper_close();
                continue;
            }

            const chosen = program.random.uintLessThan(u32, @intCast(leaves.len + wrappers.len));
            const is_leaf = chosen < leaves.len;
            const is_deepest = program.depth == depth_max;

            statements -= 1;

            if (is_leaf) {
                try program.line_write(leaves[chosen]);
            } else if (is_deepest) {
                try program.line_write(leaves[0]);
            } else {
                try program.wrapper_open(&wrappers[chosen - leaves.len], statements);

                statements = program.random.intRangeAtMost(u32, 1, statement_count_max);
            }
        }

        unreachable;
    }

    fn line_write(program: *Program, line: []const u8) !void {
        assert(line.len > 0);
        assert(program.depth <= depth_max);

        try program.out.appendNTimes(program.gpa, ' ', program.depth * 4);

        for (line) |byte| {
            if (byte == '#') {
                const name = names[program.random.uintLessThan(u32, names.len)];

                try program.out.appendSlice(program.gpa, name);
            } else {
                try program.out.append(program.gpa, byte);
            }
        }

        try program.out.append(program.gpa, '\n');
    }

    fn wrapper_close(program: *Program) !u32 {
        assert(program.depth > 0);
        assert(program.depth <= depth_max);

        program.depth -= 1;

        const opened = program.opened[program.depth];

        if (opened.close.len > 0) try program.line_write(opened.close);

        assert(opened.statements < statement_count_max);

        return opened.statements;
    }

    fn wrapper_open(program: *Program, wrapper: *const Wrapper, statements: u32) !void {
        assert(program.depth < depth_max);
        assert(statements < statement_count_max);
        assert(wrapper.open.len > 0);

        try program.line_write(wrapper.open);

        program.opened[program.depth] = .{ .close = wrapper.close, .statements = statements };
        program.depth += 1;
    }
};

const Form = struct {
    language: Language,
    leaves: []const []const u8,
    roles: []const TypeNames.Role,
    wrappers: []const Wrapper,
};

const Wrapper = struct {
    close: []const u8,
    open: []const u8,
};

const Answers = struct {
    count: u32 = 0,
    held: [node_count_max]Answer = undefined,

    const Answer = struct {
        node: u32,
        scope: ?u32,
    };

    fn add(answers: *Answers, answer: Answer) void {
        assert(answers.count < node_count_max);

        answers.held[answers.count] = answer;
        answers.count += 1;
    }

    fn within(answers: *const Answers, scope: ?u32) Nodes {
        assert(answers.count <= node_count_max);
        if (scope) |node| assert(node < none);

        var nodes: Nodes = .{};

        for (answers.held[0..answers.count]) |*answer| {
            const held = answer.scope orelse none;
            const wanted = scope orelse held;

            if (held == wanted) nodes.add(answer.node);
        }

        return nodes;
    }
};

const Nodes = struct {
    count: u32 = 0,
    held: [node_count_max]u32 = undefined,

    fn add(nodes: *Nodes, node: u32) void {
        assert(node < none);
        assert(nodes.count < node_count_max);

        for (nodes.slice()) |held| {
            if (held == node) return;
        }

        nodes.held[nodes.count] = node;
        nodes.count += 1;
    }

    fn slice(nodes: *const Nodes) []const u32 {
        return nodes.held[0..nodes.count];
    }

    fn sorted(nodes: *Nodes) []const u32 {
        std.mem.sort(u32, nodes.held[0..nodes.count], {}, std.sort.asc(u32));

        return nodes.slice();
    }
};

const Asked = struct {
    front: *const Front,
    name: []const u8,
    parts: *const Parts,
    role: TypeNames.Role,

    fn agrees(asked: *const Asked, answers: *const Answers, scope: ?u32) !u32 {
        assert(asked.front.outcome.? == .complete);
        if (scope) |node| assert(node < asked.front.node_count());

        const query: TypeNames.Query = .{ .name = asked.name, .role = asked.role, .scope = scope };
        var expected = answers.within(scope);
        var held: Nodes = .{};
        var matches = types_named(asked.front, &query);

        for (0..asked.front.node_count()) |_| {
            const row = matches.next() orelse break;

            held.add(row.node);
        }

        errdefer std.debug.print("{t} {s} {?d}\n", .{ asked.role, asked.name, scope });

        try std.testing.expectEqualSlices(u32, expected.sorted(), held.sorted());

        return held.count;
    }

    fn declared_collect(asked: *const Asked, answers: *Answers) void {
        assert(asked.name.len > 0);
        assert(answers.count == 0);

        for (0..asked.front.node_count()) |position| {
            const node = asked.front.view(@intCast(position)) orelse continue;
            const name = asked.name_of(node) orelse continue;
            const spelled = name.text(asked.front.source);
            const opened = std.mem.cutPrefix(u8, spelled, "@\"") orelse spelled;
            if (!std.mem.eql(u8, std.mem.trimEnd(u8, opened, "\""), asked.name)) continue;

            answers.add(.{ .node = @intCast(position), .scope = asked.scope_of(node) });
        }
    }

    fn name_of(asked: *const Asked, node: View) ?Span {
        const front = asked.front;

        assert(node.index() < front.node_count());

        if (asked.role == .container) {
            if (node.category() != .@"struct") return null;
            if (node.as_container() == null) return null;
            return container_name_of(front, node);
        }

        const kind = node.javascript.kind();
        const is_class = javascript.is_class_kind(kind);
        const is_interface = kind == .interface_declaration;
        const is_member = namespaces.namespace_around(node) != null;

        switch (asked.role) {
            .alias => return javascript.type_alias_name_of(front, node),
            .class => return if (is_class) javascript.class_outer_name_of(front, node) else null,
            .container => unreachable,
            .interface => {
                return if (is_interface) javascript.interface_name_of(front, node) else null;
            },
            .member => {
                if (!is_member) return null;
                if (is_class) return javascript.class_outer_name_of(front, node);
                return if (is_interface) javascript.interface_name_of(front, node) else null;
            },
            .member_alias => {
                return if (is_member) javascript.type_alias_name_of(front, node) else null;
            },
            .namespace => return null,
        }
    }

    fn parts_collect(asked: *const Asked, answers: *Answers) void {
        assert(asked.name.len > 0);
        assert(asked.parts.count <= part_count_max);

        for (asked.parts.slice()) |*part| {
            if (!std.mem.eql(u8, part.name, asked.name)) continue;

            const node = asked.parts.canonical_of(&part.path);

            switch (asked.role) {
                .member => {
                    const owner = part.owner orelse continue;

                    answers.add(.{ .node = node, .scope = asked.parts.canonical_of(&owner) });
                },
                .namespace => if (part.is_last) answers.add(.{ .node = node, .scope = null }),
                else => return,
            }
        }
    }

    fn scope_of(asked: *const Asked, node: View) ?u32 {
        assert(node.index() < asked.front.node_count());

        switch (asked.role) {
            .alias, .class, .interface, .namespace => return null,
            .container => {
                if (asked.front.language != .python) return null;

                const around = python_scope_of(node) orelse return null;
                return around.index();
            },
            .member, .member_alias => {
                return asked.parts.canonical_of(&path_around(asked.front, node));
            },
        }
    }
};

const Path = struct {
    count: u32 = 0,
    text: [path_bytes_max]u8 = undefined,

    fn append(path: *Path, segment: []const u8) void {
        assert(segment.len > 0);
        assert(segment.len < path_bytes_max);

        const end: u32 = path.count + @as(u32, @intCast(segment.len));

        assert(end < path_bytes_max);

        @memcpy(path.text[path.count..end], segment);

        path.text[end] = '.';
        path.count = end + 1;
    }

    fn equal(path: *const Path, other: *const Path) bool {
        return std.mem.eql(u8, path.text[0..path.count], other.text[0..other.count]);
    }
};

const Part = struct {
    is_last: bool,
    name: []const u8,
    node: u32,
    owner: ?Path,
    path: Path,
};

const Parts = struct {
    count: u32 = 0,
    held: [part_count_max]Part = undefined,

    fn canonical_of(parts: *const Parts, path: *const Path) u32 {
        assert(parts.count > 0);

        var found: ?u32 = null;

        for (parts.slice()) |*part| {
            if (!part.path.equal(path)) continue;

            found = @min(found orelse part.node, part.node);
        }

        return found.?;
    }

    fn collect(parts: *Parts, front: *const Front) void {
        assert(front.language == .typescript);
        assert(parts.count == 0);

        for (0..front.node_count()) |position| {
            const node = front.view(@intCast(position)) orelse continue;
            if (!javascript.is_namespace_kind(node.javascript.kind())) continue;

            parts.namespace_add(front, node);
        }
    }

    fn namespace_add(parts: *Parts, front: *const Front, namespace: View) void {
        assert(javascript.is_namespace_kind(namespace.javascript.kind()));

        const header = namespace.child_first().?.span();
        var path = path_around(front, namespace);
        var segments = std.mem.splitScalar(u8, header.text(front.source), '.');
        var end = header.offset;
        var owner: ?Path = if (path.count > 0) path else null;

        for (0..header.length) |_| {
            const segment = segments.next() orelse break;

            path.append(segment);
            end += @intCast(segment.len);

            const is_last = end == header.end();
            const named: Span = .between(.{ .start = header.offset, .stop = end });

            parts.held[parts.count] = .{
                .is_last = is_last,
                .name = segment,
                .node = if (is_last) namespace.index() else node_spanning(front, namespace, named),
                .owner = owner,
                .path = path,
            };
            parts.count += 1;
            owner = path;
            end += 1;
        }
    }

    fn slice(parts: *const Parts) []const Part {
        return parts.held[0..parts.count];
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 16,
    .node_count_max = 1 << 14,
    .semantic = .{
        .binding_count_max = 1 << 12,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 12,
        .scope_count_max = 1 << 12,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 14,
};

const depth_max: u32 = 4;

const forms = [_]Form{
    .{
        .language = .python,
        .leaves = &.{ "kept = #()", "class #: pass" },
        .roles = &.{.container},
        .wrappers = &.{
            .{ .close = "", .open = "class #:" },
            .{ .close = "", .open = "def run():" },
            .{ .close = "", .open = "if kept:" },
        },
    },
    .{
        .language = .zig,
        .leaves = &.{ "const kept = 1;", "const # = struct {};", "const @\"#\" = struct {};" },
        .roles = &.{.container},
        .wrappers = &.{
            .{ .close = "};", .open = "const # = struct {" },
            .{ .close = "};", .open = "pub const # = extern struct {" },
        },
    },
    .{
        .language = .javascript,
        .leaves = &.{ "new #();", "class # {}", "const # = class {};", "const kept = class # {};" },
        .roles = &.{.class},
        .wrappers = &.{
            .{ .close = "}", .open = "function run() {" },
            .{ .close = "}}", .open = "class # { run() {" },
        },
    },
    .{
        .language = .typescript,
        .leaves = &.{
            "new #();",
            "export class # {}",
            "class # {}",
            "declare class # {}",
            "interface # {}",
            "type # = number;",
            "export type # = string;",
            "const # = class {};",
        },
        .roles = &.{ .alias, .class, .interface, .member, .member_alias, .namespace },
        .wrappers = &.{
            .{ .close = "}", .open = "export namespace # {" },
            .{ .close = "}", .open = "namespace # {" },
            .{ .close = "}", .open = "namespace #.# {" },
            .{ .close = "}", .open = "namespace #.#.# {" },
            .{ .close = "}", .open = "declare module # {" },
        },
    },
};

const names = [_][]const u8{ "Ant", "Bee", "Cat" };
const node_count_max: u32 = 1 << 10;
const part_count_max: u32 = 1 << 10;

const options: Front.Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = .empty,
};

const path_bytes_max: u32 = 256;
const round_count: u32 = 24;
const statement_count_max: u32 = 5;
const step_count_max: u32 = 1 << 13;

test "a type name is found where a scan over the tree finds it" {
    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);

    for (&forms) |*form| {
        var found: u32 = 0;

        for (0..round_count) |_| found += try form_agrees(form, random.random());

        errdefer std.debug.print("{t}\n", .{form.language});

        try std.testing.expect(found >= round_count);
    }
}

test "an index that cannot hold every name holds none" {
    const gpa = std.testing.allocator;
    const source = "class Ant: pass\nclass Bee: pass\n";
    var small = capacity;

    small.semantic.?.binding_count_max = 1;

    var held: TypeNames = try .init(gpa, TypeNames.count_max_of(&small, .python).?);
    defer held.deinit(gpa);

    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .python);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.python), source, &options);
    held.build(&front);

    try std.testing.expect(!held.truncated);
    try std.testing.expectEqual(2, held.rows.count());

    const longer = "class Ant: pass\nclass Bee: pass\nclass Cat: pass\nclass Dog: pass\n";

    try front.parse(&scratch, .of(.python), longer, &options);
    held.build(&front);

    try std.testing.expect(held.truncated);
    try std.testing.expect(held.rows.empty());
}

fn form_agrees(form: *const Form, random: std.Random) !u32 {
    const gpa = std.testing.allocator;
    var program: Program = .{
        .depth = 0,
        .form = form,
        .gpa = gpa,
        .opened = undefined,
        .out = .empty,
        .random = random,
    };

    defer program.out.deinit(gpa);

    for (0..statement_count_max) |_| try program.body_write();

    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(form.language));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, form.language);
    defer front.deinit(gpa);

    const source = program.out.items;

    errdefer std.debug.print("{s}\n", .{source});

    try front.parse(&scratch, .of(form.language), source, &options);
    try std.testing.expect(!front.type_names.?.truncated);

    var parts: Parts = .{};

    if (form.language == .typescript) parts.collect(&front);

    var found: u32 = 0;

    for (form.roles) |role| {
        for (names) |name| {
            const asked: Asked = .{ .front = &front, .name = name, .parts = &parts, .role = role };
            var answers: Answers = .{};

            asked.declared_collect(&answers);
            asked.parts_collect(&answers);

            const scope_any: ?u32 = null;

            found += try asked.agrees(&answers, scope_any);

            for (0..front.node_count()) |scope| {
                found += try asked.agrees(&answers, @intCast(scope));
            }
        }
    }

    assert(found <= form.roles.len * names.len * (front.node_count() + 1) * node_count_max);

    return found;
}

fn node_spanning(front: *const Front, namespace: View, span: Span) u32 {
    assert(span.length > 0);
    assert(namespace.index() < front.node_count());

    for (namespace.index() + 1..front.node_count()) |position| {
        const node = front.view(@intCast(position)) orelse continue;
        const held = node.span();
        if (held.offset != span.offset) continue;
        if (held.length == span.length) return @intCast(position);
    }

    unreachable;
}

fn path_around(front: *const Front, node: View) Path {
    assert(node.index() < front.node_count());

    var headers: [depth_max + 1][]const u8 = undefined;
    var count: u32 = 0;
    var current = node.parent();

    for (0..front.node_count()) |_| {
        const held = current orelse break;

        if (javascript.is_namespace_kind(held.javascript.kind())) {
            headers[count] = held.child_first().?.span().text(front.source);
            count += 1;
        }

        current = held.parent();
    }

    var path: Path = .{};

    for (0..count) |index| path.append(headers[count - 1 - index]);

    return path;
}

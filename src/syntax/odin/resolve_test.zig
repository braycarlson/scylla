const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Binding = @import("semantic.zig").Semantic.Binding;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const OmittedPosition = @import("semantic.zig").OmittedPosition;
const Parser = @import("parse.zig").Parser;
const Reference = @import("semantic.zig").Semantic.Reference;
const Semantic = @import("semantic.zig").Semantic;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const corpus = @import("../../testing/corpus.zig");
const environment = @import("../../testing/environment.zig");
const floor = @import("../../testing/floor.zig");
const lex = @import("lex.zig").lex;
const omitted_position = @import("semantic.zig").omitted_position;
const raw_of = @import("../raw.zig").raw_of;
const stripe = @import("../../testing/stripe.zig");
const tally = @import("../../testing/tally.zig");
const Events = EventsType(Kind);
const Tree = TreeType(Kind);
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 23;
const file_count_max: u32 = 1 << 20;
const golden_bytes_max: u32 = 1 << 28;
const moved_shown_max: u32 = 6;
const node_count_max: u32 = 1 << 20;
const none: u32 = std.math.maxInt(u32);
const path_bytes_max: u32 = 4096;
const report_shown_max: u32 = 3;
const residue_bytes_max: u32 = 1 << 24;
const residue_path = "tests/residue-odin-resolve.json";
const source_bytes_max: u32 = 1 << 24;
const suite = "resolve_odin";
const table_count_max: u32 = 1 << 18;
const token_count_max: u32 = 1 << 20;

const universe = [_][]const u8{
    "None",
    "Self",
    "Some",
    "bool",
    "console",
    "error",
    "int",
    "len",
    "print",
    "string",
    "usize",
    "void",
};

const CompareWorker = struct {
    arena: std.heap.ArenaAllocator,
    carried: []const []const u8,
    held: []const u8,
    machine: *Machine,

    pub const Item = Fixture;

    pub const Shared = struct {
        carried: []const []const u8,
        held: []const u8,
    };

    pub const Tally = struct { abstained: u32, compared: u32, differing: u32, rows: u64 };
    pub const weight = Fixture.weight;

    fn verdict_of(worker: *CompareWorker, fixture: *const Fixture, rows: *u64) !Verdict {
        assert(fixture.name.len > 0);
        assert(worker.held.len > 0);

        _ = worker.arena.reset(.retain_capacity);

        return try fixture_compare(
            worker.arena.allocator(),
            worker.machine,
            rows,
            worker.held,
            fixture,
        );
    }

    pub fn deinit(worker: *CompareWorker, gpa: std.mem.Allocator) void {
        assert(worker.held.len > 0);
        assert(worker.carried.len <= file_count_max);

        worker.arena.deinit();
        worker.machine.destroy(gpa);
        worker.* = undefined;
    }

    pub fn init(worker: *CompareWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(shared.held.len > 0);
        assert(shared.carried.len <= file_count_max);

        worker.* = .{
            .arena = .init(gpa),
            .carried = shared.carried,
            .held = shared.held,
            .machine = try Machine.create(gpa),
        };

        assert(worker.held.len == shared.held.len);
        assert(worker.carried.len == shared.carried.len);
    }

    pub fn visit(worker: *CompareWorker, fixture: *const Fixture, counts: *Tally) !void {
        assert(fixture.name.len > 0);
        assert(counts.differing <= counts.compared);

        if (names_contain(worker.carried, fixture.name)) return;

        switch (try worker.verdict_of(fixture, &counts.rows)) {
            .abstained => counts.abstained += 1,
            .agreed => {
                try tally.agree(&.{ .name = fixture.name, .suite = suite, .test_name = "ols" });

                counts.compared += 1;
            },
            .differing => {
                counts.compared += 1;
                counts.differing += 1;
            },
        }
    }
};

const Allocators = struct {
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
};

const Fixture = corpus.File;

const GoldenPath = struct {
    name: []const u8,
    root: []const u8,
};

const Golden = struct {
    broken: bool,
    rows: std.ArrayList(Row),
};

const Quoted = struct {
    after: u32,
    text: []const u8,
};

const ShadowQuery = struct {
    landing_offset: u32,
    mine: u32,
    offset: u32,
};

const Landing = union(enum) {
    bound: u32,
    missing,
    skip,
    unresolved,
};

const Row = struct {
    landed: i64,
    offset: u32,
};

const Verdict = union(enum) {
    abstained,
    agreed,
    differing: []const u8,
};

const Machine = struct {
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    semantic: Semantic,
    tokens: Tokens,
    tree: Tree,

    fn binding_at(machine: *const Machine, landing_offset: u32) ?Binding {
        const bindings = machine.semantic.binding_slice();

        assert(bindings.len <= table_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        for (bindings) |held| {
            if (held.name.offset == landing_offset) return held;
        }

        return null;
    }

    fn build(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        if (!machine.parse(source)) return false;
        if (machine.tree.diagnostic_slice().len > 0) return false;

        const held = machine.semantic.build(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.tree,
            &universe,
        );

        assert(machine.raw.count() == machine.tokens.count());

        return held == .complete;
    }

    fn conditional(machine: *const Machine, source: []const u8, offset: u32) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(offset < none);

        const reference = machine.reference_at(offset) orelse return false;

        const index = switch (reference.resolution) {
            .bound => |index| index,
            .builtin, .external, .maybe, .unresolved => return false,
        };

        const bindings = machine.semantic.binding_slice();
        const scopes = machine.semantic.scope_slice();

        assert(bindings.len <= table_count_max);
        assert(scopes.len <= table_count_max);

        if (index >= bindings.len) return false;

        const binding = bindings[index];
        if (binding.scope >= scopes.len) return false;

        if (scopes[binding.scope].kind.is_ordered()) {
            if (!machine.in_when(binding.node)) return false;
        }

        const name = binding.name.text(source);
        var same_count: u32 = 0;

        for (bindings) |held| {
            if (held.scope != binding.scope) continue;
            if (!std.mem.eql(u8, held.name.text(source), name)) continue;

            same_count += 1;
        }

        return same_count > 1;
    }

    fn in_when(machine: *const Machine, node: u32) bool {
        assert(node < machine.tree.count());
        assert(machine.tree.count() <= node_count_max);

        var current = machine.tree.parent_of(node);

        for (0..machine.tree.count()) |_| {
            const held = current orelse return false;
            if (machine.tree.kind_at(held) == .when_statement) return true;

            current = machine.tree.parent_of(held);
        }

        return false;
    }

    fn create(gpa: std.mem.Allocator) !*Machine {
        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        try machine.events.init(gpa, event_count_max);
        errdefer machine.events.deinit(gpa);

        machine.raw = try .init(gpa, token_count_max);
        errdefer machine.raw.deinit(gpa);

        machine.tokens = try .init(gpa, token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        errdefer machine.tree.deinit(gpa);

        try machine.semantic.init(gpa, &.{
            .binding_count_max = table_count_max,
            .fact_count_max = table_count_max,
            .reference_count_max = table_count_max,
            .scope_count_max = table_count_max,
        });

        assert(machine.raw.capacity() == machine.tokens.items.capacity());
        assert(machine.semantic.count() == 0);

        return machine;
    }

    fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == token_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        machine.semantic.deinit(gpa);
        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn landing(machine: *const Machine, offset: u32) Landing {
        assert(offset < none);

        const bindings = machine.semantic.binding_slice();

        assert(bindings.len <= table_count_max);

        const held = machine.reference_at(offset) orelse {
            if (machine.binding_at(offset) != null) return .skip;
            return .missing;
        };

        assert(held.name.offset == offset);

        return switch (held.resolution) {
            .bound => |index| {
                if (index >= bindings.len) return .skip;
                return .{ .bound = bindings[index].name.offset };
            },
            .builtin, .external, .maybe => .skip,
            .unresolved => .unresolved,
        };
    }

    fn scope_at(machine: *const Machine, offset: u32) ?u32 {
        const scopes = machine.semantic.scope_slice();
        const tokens = machine.tokens.slice();

        assert(scopes.len <= table_count_max);
        assert(offset < none);

        var best: ?u32 = null;
        var best_length: u32 = none;

        for (scopes, 0..) |scope, index| {
            if (scope.node >= machine.tree.count()) continue;

            const span = machine.tree.at(scope.node).span(Token, tokens);
            if (!span.contains(offset)) continue;

            if (best == null) {
                best = @intCast(index);
                best_length = span.length;
            } else if (span.length <= best_length) {
                best = @intCast(index);
                best_length = span.length;
            } else {}
        }

        const found = best orelse return null;

        assert(found < scopes.len);
        assert(scopes[found].node < machine.tree.count());

        return found;
    }

    fn parse(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => return false,
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        _ = machine.parser.build(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
        );

        return true;
    }

    fn reachable(
        machine: *const Machine,
        bounds: struct { landing_offset: u32, offset: u32 },
    ) bool {
        assert(bounds.offset < none);
        assert(bounds.landing_offset < none);

        const binding = machine.binding_at(bounds.landing_offset) orelse return false;
        const scopes = machine.semantic.scope_slice();
        var scope = if (machine.reference_at(bounds.offset)) |reference|
            reference.scope
        else
            machine.scope_at(bounds.offset) orelse return false;

        assert(scopes.len <= table_count_max);
        assert(binding.name.offset == bounds.landing_offset);

        if (binding.kind == .parameter) {
            if (!machine.visible_after(.{ .node = binding.node, .offset = bounds.offset })) {
                return false;
            }
        }

        for (0..scopes.len + 1) |_| {
            if (scope == binding.scope) return true;
            if (scope >= scopes.len) return false;

            const held = scopes[scope];
            if (held.parent == none) return false;

            scope = held.parent;
        }

        return false;
    }

    fn shadows(machine: *const Machine, query: ShadowQuery) bool {
        assert(query.landing_offset < none);
        assert(query.mine < none);

        const offset = query.offset;
        const landing_offset = query.landing_offset;
        const mine = query.mine;
        const inner = machine.binding_at(mine) orelse return false;
        const outer = machine.binding_at(landing_offset) orelse return false;

        assert(inner.name.offset == mine);
        assert(outer.name.offset == landing_offset);

        if (mine == landing_offset) return false;
        if (mine == offset) return true;
        if (!machine.visible_after(.{ .node = inner.node, .offset = offset })) return false;

        if (!machine.visible_after(.{ .node = outer.node, .offset = offset })) {
            return machine.encloses(&.{ .inner = outer, .outer = inner });
        }

        if (mine > offset) return false;
        if (inner.scope == outer.scope) return mine > landing_offset;
        return machine.encloses(&.{ .inner = inner, .outer = outer });
    }

    fn encloses(
        machine: *const Machine,
        options: *const struct { inner: Binding, outer: Binding },
    ) bool {
        assert(options.inner.name.length > 0);
        assert(options.outer.name.length > 0);

        const scopes = machine.semantic.scope_slice();
        var scope = options.inner.scope;

        assert(scopes.len <= table_count_max);

        for (0..scopes.len + 1) |_| {
            if (scope == options.outer.scope) return true;
            if (scope >= scopes.len) return false;

            const held = scopes[scope];
            if (held.parent == none) return false;

            scope = held.parent;
        }

        return false;
    }

    fn visible_after(machine: *const Machine, bounds: struct { node: u32, offset: u32 }) bool {
        assert(bounds.node <= node_count_max);

        const parent = machine.tree.parent_of(bounds.node) orelse return true;

        assert(bounds.node < machine.tree.count());

        switch (machine.tree.kind_at(parent)) {
            .assignment_statement,
            .default_parameter,
            .parameter,
            .var_declaration,
            .variable_declaration,
            => {
                const tokens = machine.tokens.slice();
                const span = machine.tree.at(parent).span(Token, tokens);
                return bounds.offset >= span.end();
            },
            .unary_expression => {
                const above = machine.tree.parent_of(parent) orelse return true;
                if (machine.tree.kind_at(above) != .for_statement) return true;
                return machine.for_body_contains(.{ .loop = above, .offset = bounds.offset });
            },
            .for_statement => return machine.for_body_contains(.{
                .loop = parent,
                .offset = bounds.offset,
            }),
            else => return true,
        }
    }

    fn for_body_contains(machine: *const Machine, bounds: struct { loop: u32, offset: u32 }) bool {
        assert(bounds.loop < machine.tree.count());
        assert(machine.tree.kind_at(bounds.loop) == .for_statement);

        const tokens = machine.tokens.slice();
        var children = machine.tree.child_first_of(bounds.loop);

        for (0..machine.tree.count()) |_| {
            const child = children orelse return false;

            if (machine.tree.kind_at(child) == .block) {
                const body = machine.tree.at(child).span(Token, tokens);
                return bounds.offset >= body.offset and bounds.offset < body.end();
            }

            children = machine.tree.sibling_next_of(child);
        }

        return false;
    }

    fn reference_at(machine: *const Machine, offset: u32) ?Reference {
        const references = machine.semantic.reference_slice();

        assert(references.len <= table_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        for (references) |held| {
            if (held.name.offset == offset) return held;
        }

        return null;
    }
};

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".odin");
}

fn differing_entries(
    allocators: *const Allocators,
    shared: *const CompareWorker.Shared,
    files: []const Fixture,
) !std.ArrayList([]const u8) {
    assert(shared.held.len > 0);
    assert(files.len <= file_count_max);

    var entries: std.ArrayList([]const u8) = .empty;
    var rows: u64 = 0;
    var worker: CompareWorker = undefined;

    try worker.init(allocators.gpa, shared);
    defer worker.deinit(allocators.gpa);

    for (files) |*fixture| {
        if (names_contain(shared.carried, fixture.name)) continue;

        switch (try worker.verdict_of(fixture, &rows)) {
            .abstained, .agreed => {},
            .differing => |entry| {
                try entries.append(allocators.arena, try allocators.arena.dupe(u8, entry));
            },
        }
    }

    assert(entries.items.len <= files.len);

    return entries;
}

fn differing_report(arena: std.mem.Allocator, differing: []const []const u8) !void {
    assert(differing.len <= file_count_max);

    if (differing.len == 0) return;

    const joined = try std.mem.concat(arena, u8, differing);
    var path_bytes: [environment.value_bytes_max]u8 = undefined;

    if (environment.get("SCYLLA_REPORT", &path_bytes)) |path| {
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{
            .sub_path = path,
            .data = joined,
        });
    }

    const shown_end = @min(differing.len, report_shown_max);
    const shown = try std.mem.concat(arena, u8, differing[0..shown_end]);

    assert(shown.len <= joined.len);

    std.debug.print("{d} files resolve differently\n{s}", .{ differing.len, shown });

    return error.TestUnexpectedResult;
}

fn digits(text: []const u8, cursor: *usize) u64 {
    const from = cursor.*;
    var value: u64 = 0;

    assert(cursor.* <= text.len + 1);

    if (cursor.* >= text.len) return value;

    for (text[cursor.*..]) |byte| {
        if (!std.ascii.isDigit(byte)) break;

        value = value * 10 + (byte - '0');
        cursor.* += 1;
    }

    assert(cursor.* <= text.len);
    assert(value == 0 or cursor.* > from);

    return value;
}

fn fixture_compare(
    arena: std.mem.Allocator,
    machine: *Machine,
    rows: *u64,
    held: []const u8,
    fixture: *const Fixture,
) !Verdict {
    assert(held.len > 0);
    assert(fixture.name.len > 0);

    var recorded: Golden = .{ .broken = false, .rows = .empty };
    if (!try golden(arena, &.{ .root = held, .name = fixture.name }, &recorded)) return .abstained;
    if (recorded.broken) return .abstained;
    if (!machine.build(fixture.source)) return .abstained;

    var moved: std.ArrayList([]const u8) = .empty;

    try moved_rows(arena, fixture.source, recorded.rows.items, machine, rows, &moved);

    if (moved.items.len == 0) return .agreed;

    const joined = try std.mem.concat(arena, u8, moved.items);
    const entry = try arena.print("=== {s}\n{s}", .{ fixture.name, joined });

    return .{ .differing = entry };
}

fn golden(arena: std.mem.Allocator, location: *const GoldenPath, held: *Golden) !bool {
    assert(location.root.len > 0);
    assert(location.name.len > 0);

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}.json", .{
        location.root,
        location.name,
    });
    const limit: std.Io.Limit = .limited(golden_bytes_max);
    const io = std.testing.io;
    const read = std.Io.Dir.cwd().readFileAlloc(io, path, arena, limit);

    const text = read catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };

    const broken = std.mem.find(u8, text, "\"broken\":true") != null;

    held.* = .{ .broken = broken, .rows = .empty };

    const key = "\"rows\":[";
    const start = std.mem.find(u8, text, key) orelse return true;
    var offset = start + key.len;

    for (0..text.len) |_| {
        if (offset >= text.len) break;
        if (text[offset] != '[') break;

        try held.rows.append(arena, golden_row(text, &offset));
    }

    assert(held.rows.items.len <= text.len);

    return true;
}

fn golden_row(text: []const u8, cursor: *usize) Row {
    var offset = cursor.* + 1;

    assert(cursor.* < text.len);
    assert(text[cursor.*] == '[');

    const use_offset: u32 = @intCast(digits(text, &offset));

    offset = skipped(text, offset, ',') + 1;

    const negative = offset < text.len and text[offset] == '-';

    if (negative) offset += 1;

    const landed: i64 = @intCast(digits(text, &offset));

    offset = skipped(text, offset, ']') + 1;

    if (offset < text.len) {
        if (text[offset] == ',') offset += 1;
    }

    cursor.* = offset;

    return .{ .landed = if (negative) -landed else landed, .offset = use_offset };
}

fn is_omitted_row(machine: *const Machine, source: []const u8, offset: u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset < none);

    const position = omitted_position(&.{
        .offset = offset,
        .raw = machine.raw.const_slice(),
        .source = source,
        .tokens = machine.tokens.slice(),
        .tree = &machine.tree,
    }) orelse return false;

    return switch (position) {
        .attribute_or_package,
        .implicit_selector,
        .member_access,
        .named_argument,
        .polymorphic_argument,
        .struct_literal_field,
        => true,
    };
}

fn moved_rows(
    arena: std.mem.Allocator,
    source: []const u8,
    recorded: []const Row,
    machine: *const Machine,
    rows: *u64,
    moved: *std.ArrayList([]const u8),
) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(moved.items.len == 0);
    assert(recorded.len <= std.math.maxInt(u32));

    for (recorded) |row| {
        const landing = std.math.cast(u32, row.landed) orelse continue;
        if (row.offset == landing) continue;
        if (!std.mem.eql(u8, named(source, row.offset), named(source, landing))) continue;
        if (is_omitted_row(machine, source, row.offset)) continue;
        if (machine.conditional(source, row.offset)) continue;
        if (!machine.reachable(.{ .landing_offset = landing, .offset = row.offset })) continue;

        switch (machine.landing(row.offset)) {
            .skip => continue,
            .bound => |mine| {
                const shadowed = machine.shadows(.{
                    .offset = row.offset,
                    .landing_offset = landing,
                    .mine = mine,
                });

                if (shadowed) continue;

                rows.* += 1;

                if (mine != landing) {
                    const line = try arena.print(
                        "  {d} ols {d} scylla {d}\n",
                        .{ row.offset, landing, mine },
                    );

                    try moved.append(arena, line);
                }
            },
            .unresolved => {
                rows.* += 1;

                const line = try arena.print("  {d} ols {d} scylla -1\n", .{ row.offset, landing });

                try moved.append(arena, line);
            },
            .missing => {
                rows.* += 1;

                const line = try arena.print(
                    "  {d} ols {d} scylla missing\n",
                    .{ row.offset, landing },
                );

                try moved.append(arena, line);
            },
        }
    }

    moved.shrinkRetainingCapacity(@min(moved.items.len, moved_shown_max));
}

fn named(source: []const u8, offset: u32) []const u8 {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset < none);

    const start: usize = offset;
    if (start >= source.len) return &.{};

    var end = start;

    for (source[start..]) |byte| {
        const word = std.ascii.isAlphanumeric(byte) or byte == '_';
        if (!word) break;

        end += 1;
    }

    assert(end <= source.len);
    assert(end >= start);

    return source[start..end];
}

fn names_contain(names: []const []const u8, name: []const u8) bool {
    assert(name.len > 0);
    assert(names.len <= file_count_max);

    for (names) |held| {
        if (std.mem.eql(u8, held, name)) return true;
    }

    return false;
}

fn quoted(arena: std.mem.Allocator, text: []const u8, from: usize, held: *Quoted) !bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(from < none);

    const open = skipped(text, from, '"');
    if (open >= text.len) return false;

    var found: std.ArrayList(u8) = .empty;
    var offset = open + 1;

    assert(text[open] == '"');
    assert(offset <= text.len);

    for (0..text.len) |_| {
        if (offset >= text.len) break;

        const byte = text[offset];

        offset += 1;

        if (byte == '\\') {
            offset += 1;

            continue;
        }

        if (byte == '"') {
            held.* = .{ .after = @intCast(offset), .text = found.items };

            return true;
        }

        var encoded: [2]u8 = undefined;
        const encoded_bytes = std.unicode.utf8Encode(byte, &encoded) catch unreachable;

        try found.appendSlice(arena, encoded[0..encoded_bytes]);
    }

    return false;
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn residue(arena: std.mem.Allocator) !std.ArrayList([]const u8) {
    var found: std.ArrayList([]const u8) = .empty;
    const limit: std.Io.Limit = .limited(residue_bytes_max);
    const io = std.testing.io;
    const text = std.Io.Dir.cwd().readFileAlloc(io, residue_path, arena, limit) catch return found;
    const key = "\"fixture\":";
    var offset: u32 = 0;

    assert(text.len < residue_bytes_max);
    assert(key.len == 10);

    for (0..text.len) |_| {
        const start = std.mem.findPos(u8, text, offset, key) orelse break;
        var held: Quoted = undefined;
        if (!try quoted(arena, text, start + key.len, &held)) break;

        try found.append(arena, held.text);
        offset = held.after;
    }

    return found;
}

fn skipped(text: []const u8, from: usize, byte: u8) usize {
    assert(byte != 0);
    assert(from <= text.len + 1);

    if (from >= text.len) return from;

    for (from..text.len) |index| {
        if (text[index] == byte) return index;
    }

    return text.len;
}

test "the corpus resolves what ols resolves" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.ols) orelse return error.SkipZigTest;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);
    defer files.deinit(gpa);

    try std.testing.expect(files.slice().len > 0);

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    const arena = arena_state.allocator();
    const carried = try residue(arena);

    const shared: CompareWorker.Shared = .{
        .carried = carried.items,
        .held = held,
    };

    var counts = std.mem.zeroes(CompareWorker.Tally);

    assert(held.len > 0);
    assert(counts.differing == 0);

    try stripe.run(CompareWorker, gpa, &shared, files.slice(), &counts);

    const named_count = counts.compared + carried.items.len;

    try require(
        named_count >= floor.corpus_resolve_odin.files,
        "the corpus lost its Odin files: {d} named, {d} abstained, floor {d}",
        .{ named_count, counts.abstained, floor.corpus_resolve_odin.files },
    );

    try require(
        counts.rows >= floor.corpus_resolve_odin.rows,
        "{d} names compared, floor {d}",
        .{ counts.rows, floor.corpus_resolve_odin.rows },
    );

    if (counts.differing == 0) return;

    const differing = try differing_entries(
        &.{ .arena = arena, .gpa = gpa },
        &shared,
        files.slice(),
    );

    assert(differing.items.len == counts.differing);

    try differing_report(arena, differing.items);
}

test "moved_rows skips omitted positions and flags missing or unresolved rows" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\package sample
        \\
        \\Holder :: struct {
        \\    field: int,
        \\}
        \\
        \\work :: proc(h: Holder, field: int) -> int {
        \\    _ = Holder{field = field}
        \\    return h.field + field
        \\}
        \\
    ;

    try std.testing.expect(machine.build(source));

    const def_struct_field: u32 = @intCast(std.mem.find(u8, source, "field: int,").?);
    const def_parameter_field: u32 = @intCast(std.mem.find(u8, source, "field: int)").?);
    const use_key: u32 = @intCast(std.mem.find(u8, source, "field = field").?);
    const use_value: u32 = @intCast(std.mem.find(u8, source, "= field}").? + 2);
    const use_member: u32 = @intCast(std.mem.find(u8, source, "h.field").? + 2);
    const use_plain: u32 = @intCast(std.mem.find(u8, source, "+ field\n").? + 2);

    const recorded = [_]Row{
        .{ .offset = use_key, .landed = def_struct_field },
        .{ .offset = use_value, .landed = def_parameter_field },
        .{ .offset = use_member, .landed = def_struct_field },
        .{ .offset = use_plain, .landed = def_parameter_field },
    };

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    var moved: std.ArrayList([]const u8) = .empty;
    var rows: u64 = 0;

    try moved_rows(arena_state.allocator(), source, &recorded, machine, &rows, &moved);

    try std.testing.expectEqual(@as(usize, 0), moved.items.len);
    try std.testing.expectEqual(@as(u64, 2), rows);

    for (machine.semantic.references.slice()) |*reference| {
        if (reference.name.offset == use_plain) reference.resolution = .unresolved;
    }

    moved = .empty;
    rows = 0;

    try moved_rows(
        arena_state.allocator(),
        source,
        &.{.{ .offset = use_plain, .landed = def_parameter_field }},
        machine,
        &rows,
        &moved,
    );

    try std.testing.expectEqual(@as(usize, 1), moved.items.len);
    try std.testing.expectEqual(@as(u64, 1), rows);

    machine.semantic.references.clear();

    moved = .empty;
    rows = 0;

    try moved_rows(
        arena_state.allocator(),
        source,
        &.{.{ .offset = use_plain, .landed = def_parameter_field }},
        machine,
        &rows,
        &moved,
    );

    try std.testing.expectEqual(@as(usize, 1), moved.items.len);
    try std.testing.expectEqual(@as(u64, 1), rows);
}

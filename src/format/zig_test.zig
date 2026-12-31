const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Formatter = @import("zig.zig").Formatter;
const Input = @import("zig.zig").Input;
const Kind = @import("../syntax.zig").zig.Kind;
const Parser = @import("../syntax.zig").zig.parse.Parser;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const raw_of = @import("../syntax.zig").raw.raw_of;
const corpus = @import("../testing/corpus.zig");
const environment = @import("../testing/environment.zig");
const floor = @import("../testing/floor.zig");
const lex = @import("../syntax.zig").lex.lex;
const oracle = @import("../testing/oracle.zig");
const stripe = @import("../testing/stripe.zig");
const walk = @import("walk.zig");
const Events = EventsType(Kind);
const HeldError = BraceFormatterError || error{Truncated};
const Tree = TreeType(Kind);

const Held = struct {
    events: *Events,
    formatter: Formatter,
    parser: *Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(held: *Held, gpa: std.mem.Allocator) !void {
        held.events = try gpa.create(Events);
        errdefer gpa.destroy(held.events);

        try held.events.init(gpa, event_count_max);
        errdefer held.events.deinit(gpa);

        held.formatter = try .init(gpa, .{
            .element_count_max = element_count_max,
            .scratch_bytes_max = out_bytes_max,
        });

        errdefer held.formatter.deinit(gpa);

        held.parser = try gpa.create(Parser);
        errdefer gpa.destroy(held.parser);

        held.raw = try .init(gpa, token_count_max);
        errdefer held.raw.deinit(gpa);

        held.tokens = try .init(gpa, token_count_max);
        errdefer held.tokens.deinit(gpa);

        held.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        assert(held.raw.capacity() == held.tokens.items.capacity());
        assert(held.tree.count() == 0);
    }

    fn deinit(held: *Held, gpa: std.mem.Allocator) void {
        assert(held.raw.capacity() == token_count_max);
        assert(held.tokens.items.capacity() == token_count_max);

        held.tree.deinit(gpa);
        held.tokens.deinit(gpa);
        held.raw.deinit(gpa);
        gpa.destroy(held.parser);
        held.formatter.deinit(gpa);
        held.events.deinit(gpa);
        gpa.destroy(held.events);
        held.* = undefined;
    }

    fn format(held: *Held, source: []const u8, out: *Buffer) HeldError!void {
        assert(source.len <= std.math.maxInt(u32));

        try held.classified(source);

        const outcome = held.parsed(source);
        const input = held.input_of(source, outcome);

        assert(input.tokens.len == input.raw.len);
        assert(input.source.ptr == source.ptr);

        return held.formatter.format(&input, out);
    }

    fn range(
        held: *Held,
        source: []const u8,
        lines: walk.LineRange,
        out: *Buffer,
    ) HeldError!Span {
        assert(lines.first <= lines.last);
        assert(source.len <= std.math.maxInt(u32));

        try held.classified(source);

        const outcome = held.parsed(source);
        const input = held.input_of(source, outcome);

        assert(input.tokens.len == input.raw.len);

        return held.formatter.range(&input, lines, out);
    }

    fn input_of(held: *const Held, source: []const u8, outcome: Structure) Input {
        assert(held.raw.count() == held.tokens.count());
        assert(source.len <= std.math.maxInt(u32));
        if (outcome == .complete) assert(held.tree.count() > 0);

        return .{
            .options = .default,
            .outcome = outcome,
            .raw = held.raw.const_slice(),
            .source = source,
            .tokens = held.tokens.slice(),
            .tree = &held.tree,
        };
    }

    fn parsed(held: *Held, source: []const u8) Structure {
        const tokens = held.tokens.slice();
        const raw = held.raw.const_slice();

        assert(tokens.len == raw.len);
        assert(source.len <= std.math.maxInt(u32));

        return held.parser.build(source, tokens, raw, held.events, &held.tree);
    }

    fn classified(held: *Held, source: []const u8) error{Truncated}!void {
        assert(source.len <= std.math.maxInt(u32));

        held.tokens.clear();

        lex(.of(.zig), source, &held.tokens) catch |err| switch (err) {
            error.Truncated => assert(held.tokens.items.full()),
        };

        try raw_of(Kind, held.tokens.slice(), &held.raw);

        assert(held.raw.count() == held.tokens.count());
        assert(held.raw.count() <= token_count_max);
    }

    fn words(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const []const u8 {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source) catch unreachable;

        const tokens = held.tokens.slice();
        var listed: std.ArrayList([]const u8) = try .initCapacity(arena, tokens.len);

        for (tokens) |token| {
            const structural = token.kind == .block_end or token.kind == .block_start or
                token.kind == .newline;

            if (structural) continue;
            if (token.length == 0) continue;

            listed.appendAssumeCapacity(word_of(token, source));
        }

        assert(listed.items.len <= tokens.len);
        assert(listed.capacity >= tokens.len);

        return listed.items;
    }

    fn kinds(
        held: *Held,
        gpa: std.mem.Allocator,
        source: []const u8,
        found: *std.ArrayList(Kind),
    ) !void {
        assert(source.len <= std.math.maxInt(u32));

        try held.classified(source);

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        found.clearRetainingCapacity();
        try found.ensureTotalCapacity(gpa, raw.len);

        var drops: std.ArrayList(bool) = .empty;
        defer drops.deinit(gpa);

        var index: usize = 0;

        for (0..raw.len) |_| {
            if (index >= raw.len) break;

            const kind = raw[index];

            if (kinds_skipped(kind)) {
                index += 1;

                continue;
            }

            if (enum_cast_prefix(source, tokens, raw, index)) {
                found.appendAssumeCapacity(.builtin);
                try drops.append(gpa, true);
                index += 3;

                continue;
            }

            if (kind == .paren_open) {
                try drops.append(gpa, false);
            } else if (kind == .paren_close) {
                if (drops.pop() orelse false) {
                    index += 1;

                    continue;
                }
            } else {}

            found.appendAssumeCapacity(kind);
            index += 1;
        }

        for (drops.items) |drop| {
            if (drop) found.appendAssumeCapacity(.paren_open);
        }

        assert(found.items.len <= raw.len);
        assert(index == raw.len);
    }

    fn comments(
        held: *Held,
        gpa: std.mem.Allocator,
        source: []const u8,
        text: *std.ArrayList(u8),
        ends: *std.ArrayList(u32),
    ) !void {
        assert(source.len <= std.math.maxInt(u32));

        try held.classified(source);

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        text.clearRetainingCapacity();
        ends.clearRetainingCapacity();

        for (raw, tokens) |kind, token| {
            if (kind != .comment) continue;

            try text.appendSlice(gpa, std.mem.trimEnd(u8, token.text(source), ascii_whitespace));
            try ends.append(gpa, @intCast(text.items.len));
        }

        assert(ends.items.len <= raw.len);
        assert(text.items.len <= source.len);
    }
};

const Twice = struct {
    first: Buffer,
    held: Held,
    second: Buffer,

    fn init(twice: *Twice, gpa: std.mem.Allocator) !void {
        twice.first = try .init(gpa, out_bytes_max);
        errdefer twice.first.deinit(gpa);

        try twice.held.init(gpa);
        errdefer twice.held.deinit(gpa);

        twice.second = try .init(gpa, out_bytes_max);

        assert(twice.first.empty());
        assert(twice.second.empty());
    }

    fn deinit(twice: *Twice, gpa: std.mem.Allocator) void {
        assert(twice.first.capacity() == out_bytes_max);
        assert(twice.second.capacity() == out_bytes_max);

        twice.second.deinit(gpa);
        twice.held.deinit(gpa);
        twice.first.deinit(gpa);
        twice.* = undefined;
    }
};

const RelationsWorker = struct {
    gpa: std.mem.Allocator,
    relations: Relations,
    twice: Twice,

    pub const Item = Fixture;
    pub const Shared = struct {};
    pub const Tally = struct {};
    pub const weight = Fixture.weight;

    pub fn init(worker: *RelationsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(@TypeOf(shared.*) == Shared);

        try worker.twice.init(gpa);

        worker.gpa = gpa;
        worker.relations = .empty;

        assert(worker.twice.first.empty());
    }

    pub fn deinit(worker: *RelationsWorker, gpa: std.mem.Allocator) void {
        assert(worker.twice.first.capacity() == out_bytes_max);

        worker.relations.deinit(gpa);
        worker.twice.deinit(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *RelationsWorker, fixture: *const Fixture, tally: *Tally) !void {
        assert(fixture.name.len > 0);
        assert(@TypeOf(tally.*) == Tally);

        const twice = &worker.twice;

        twice.held.format(fixture.source, &twice.first) catch |err| switch (err) {
            error.DepthExceeded,
            error.OutputExhausted,
            error.SourceInvalid,
            error.Truncated,
            => return,
        };

        const once = twice.first.const_slice();

        try worker.relations.expect_kinds(worker.gpa, &twice.held, fixture, once);
        try worker.relations.expect_comments(worker.gpa, &twice.held, fixture, once);

        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});
        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = fixture.name,
        });
    }
};

const Relations = struct {
    comments_after: std.ArrayList(u8),
    comments_before: std.ArrayList(u8),
    ends_after: std.ArrayList(u32),
    ends_before: std.ArrayList(u32),
    kinds_after: std.ArrayList(Kind),
    kinds_before: std.ArrayList(Kind),

    const empty: Relations = .{
        .comments_after = .empty,
        .comments_before = .empty,
        .ends_after = .empty,
        .ends_before = .empty,
        .kinds_after = .empty,
        .kinds_before = .empty,
    };

    fn deinit(relations: *Relations, gpa: std.mem.Allocator) void {
        assert(relations.ends_after.items.len <= relations.ends_after.capacity);
        assert(relations.ends_before.items.len <= relations.ends_before.capacity);

        relations.comments_before.deinit(gpa);
        relations.comments_after.deinit(gpa);
        relations.kinds_before.deinit(gpa);
        relations.kinds_after.deinit(gpa);
        relations.ends_before.deinit(gpa);
        relations.ends_after.deinit(gpa);
        relations.* = undefined;
    }

    fn expect_kinds(
        relations: *Relations,
        gpa: std.mem.Allocator,
        held: *Held,
        fixture: *const Fixture,
        once: []const u8,
    ) !void {
        assert(once.len <= std.math.maxInt(u32));

        try held.kinds(gpa, fixture.source, &relations.kinds_before);
        try held.kinds(gpa, once, &relations.kinds_after);

        const before = relations.kinds_before.items;
        const after = relations.kinds_after.items;

        assert(before.len <= fixture.source.len);
        assert(after.len <= once.len);

        try require(before.len == after.len, "{s} lost a token", .{fixture.name});

        if (std.mem.eql(Kind, before, after)) return;

        std.debug.print("{s} lost or gained a token\n", .{fixture.name});

        return std.testing.expectEqualSlices(Kind, before, after);
    }

    fn expect_comments(
        relations: *Relations,
        gpa: std.mem.Allocator,
        held: *Held,
        fixture: *const Fixture,
        once: []const u8,
    ) !void {
        assert(once.len <= std.math.maxInt(u32));

        try held.comments(gpa, fixture.source, &relations.comments_before, &relations.ends_before);
        try held.comments(gpa, once, &relations.comments_after, &relations.ends_after);

        const before = relations.comments_before.items;
        const after = relations.comments_after.items;

        assert(before.len <= fixture.source.len);
        assert(after.len <= once.len);

        try expect_text("lost a comment", &.{
            .actual = after,
            .expected = before,
            .name = fixture.name,
        });
    }

    fn expect_comment_ends(relations: *const Relations, fixture: *const Fixture) !void {
        const before = relations.ends_before.items;
        const after = relations.ends_after.items;

        assert(before.len <= fixture.source.len);
        assert(std.mem.eql(u8, relations.comments_before.items, relations.comments_after.items));

        try require(std.mem.eql(u32, before, after), "{s} lost a comment", .{fixture.name});
    }
};

const Fixture = corpus.File;
const Variant = enum { broken, commented, joined };
const ascii_whitespace = " \t\n\x0c\r";

const asm_contexts = [_][]const u8{
    "fn f() void {\n    ASM;\n}\n",
    "fn f() void {\n    const x = ASM;\n    _ = x;\n}\n",
    "fn f() void {\n    x = ASM;\n}\n",
    "fn f() void {\n    g(ASM);\n}\n",
    "fn f() void {\n    return ASM;\n}\n",
    "fn f() void {\n    if (a) ASM;\n}\n",
    "fn f() void {\n    if (a)\n        ASM;\n}\n",
    "fn f() void {\n    const y = .{ ASM };\n    _ = y;\n}\n",
    "fn f() void {\n    const y = .{ 1, ASM };\n    _ = y;\n}\n",
    "fn f() void {\n    g(1, ASM);\n}\n",
    "fn f() void {\n    return a ++ ASM;\n}\n",
    "fn f() void {\n    const y = try ASM;\n    _ = y;\n}\n",
    "fn f() void {\n    defer ASM;\n}\n",
    "fn f() void {\n    _ = switch (a) {\n        else => ASM,\n    };\n}\n",
};

const asm_shapes = [_][]const u8{
    "asm volatile (\"\" :: [a] \"r\" (y))",
    "asm volatile (\"\" : [a] \"=r\" (b) : [c] \"r\" (d))",
    "asm volatile (\"\"\n: [a] \"=r\" (b)\n: [c] \"r\" (d)\n: .{ .memory = true })",
    "asm volatile (\"\" ::: .{ .memory = true })",
    "asm volatile (\n// c\n\\\\ nop\n\\\\ nop\n)",
    "asm // c\nvolatile (\n// d\n\"nop\"\n: [a] \"=r\" (-> usize)\n)",
    "asm volatile (\"a\" ++\n\"b\"\n: [a] \"=r\" (b),\n)",
    "asm volatile (\"\"\n: // c\n[a] \"=r\" (b),\n: // d\n[c] \"r\" (d),\n[e] \"r\" (f),\n)",
    "asm volatile (\"\"\n:\n// c\n[a] \"=r\" (b),\n:\n// d\n[c] \"r\" (d),\n" ++
        "// e\n: .{ .memory = true })",
    "asm volatile (\n\"a\" ++\n\"b\")",
    "asm (x\n)",
    "asm volatile (\n\\\\ nop\n\n: [a] \"=r\" (b)\n\n:\n: .{ .memory = true })",
    "asm volatile ( // c\n\"nop\")",
    "asm volatile (\"\" : [a] \"=r\" (b), [e] \"=r\" (f) // c\n: [c] \"r\" (d),)",
};

const case_contexts = [_][]const u8{
    "fn f() void {\n    switch (x) {\n        CASES\n        else => {},\n    }\n}\n",
    "fn f() void {\n    const y = switch (x) {\n        CASES\n        else => 0,\n    };\n" ++
        "    _ = y;\n}\n",
    "fn f() u8 {\n    return switch (x) {\n        CASES\n        else => 0,\n    };\n}\n",
};

const case_shapes = [_][]const u8{
    "1, // c\n2 => 1,",
    "3, 4 // d\n=> 1,",
    "inline 1...3, // c\n.{4} => |*p| p.*,",
    "1, // c\n2, => 1,",
    "'a', // c\n'b' // d\n=> g(x),",
    "@as(u8, 1), // c\n@as(u8, 2) => 1,",
    "1,\n// c\n2 => 1,",
};

const casts = [_][]const u8{ "alignCast", "constCast", "ptrCast", "volatileCast" };
const dump_variable = "SCYLLA_FORMAT_DUMP";
const element_count_max: u32 = 1 << 18;
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 20;
const every_category = [_][]const u8{ "zigfmt-declaration-context", "zigfmt-line-breaking" };
const extension = ".zig";
const file_count_max: u32 = 1 << 20;
const fixture_count_min: u32 = 4;
const fixture_root = "tests/fixtures/zig";
const golden_root = "tests/fixtures/golden-zigfmt";

const line_sources = [_][]const u8{
    "const a = b.c.d(e).f;\n" ++
        "const g = h + i * j - k;\n" ++
        "const l = m orelse n catch o;\n" ++
        "const p = (q + r) * s;\n",
    "const a = f(1, 2);\n" ++
        "const b = f(\n" ++
        "    1,\n" ++
        "    2,\n" ++
        ");\n" ++
        "const c = g(h(1), .{ .d = 2 });\n",
    "const a = .{\n" ++
        "    1,  2,\n" ++
        "    30, 4,\n" ++
        "};\n" ++
        "const b = [_]u8{ 1, 2, 3 };\n" ++
        "const c = .{\n" ++
        "    5,\n" ++
        "    6,\n" ++
        "};\n",
    "const a = .{ .b = 1, .c = 2 };\n" ++
        "const d = S{\n" ++
        "    .e = 1,\n" ++
        "    .f = .{ .g = 2 },\n" ++
        "};\n",
    "const a =\n" ++
        "    \\\\x\n" ++
        "    \\\\y\n" ++
        ";\n" ++
        "const b = f(\n" ++
        "    \\\\z\n" ++
        ");\n",
    "fn f(a: u8) u8 {\n" ++
        "    return switch (a) {\n" ++
        "        0, 1 => 2,\n" ++
        "        else => |b| b,\n" ++
        "    };\n" ++
        "}\n",
    "fn f() usize {\n" ++
        "    return asm volatile (\"\"\n" ++
        "        : [o] \"=r\" (-> usize),\n" ++
        "        : [i] \"r\" (1),\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n",
    "fn f(a: ?u8) void {\n" ++
        "    if (a) |b| {\n" ++
        "        g(b);\n" ++
        "    } else if (h()) {\n" ++
        "        g(0);\n" ++
        "    } else g(1);\n" ++
        "    while (i()) |j| : (k += 1) g(j);\n" ++
        "    for (l, 0..) |m, n| g(m + n);\n" ++
        "}\n",
    "const a = b[c][d..e];\n" ++
        "const f: *const [2]u8 = g;\n" ++
        "const h: [*c]u8 = i;\n" ++
        "const j = k[0..l :0];\n",
    "fn f(a: u8, b: u8) void {}\n" ++
        "fn g(\n" ++
        "    a: u8,\n" ++
        "    b: u8,\n" ++
        ") void {}\n",
    "const S = struct {\n" ++
        "    a: u8 = 0,\n" ++
        "    b: u8,\n" ++
        "\n" ++
        "    fn c(s: S) u8 {\n" ++
        "        return s.a;\n" ++
        "    }\n" ++
        "};\n",
    "fn f() !void {\n" ++
        "    const a = g() catch |e| switch (e) {\n" ++
        "        else => return e,\n" ++
        "    };\n" ++
        "    const b = blk: {\n" ++
        "        break :blk a;\n" ++
        "    };\n" ++
        "    _ = b;\n" ++
        "}\n",
    "const E = error{ A, B };\n" ++
        "const T = enum(u8) { a = 1, b, _ };\n" ++
        "const U = union(enum) { a: u8, b };\n" ++
        "const P = packed struct(u16) { a: u8, b: u8 };\n" ++
        "const Q = struct { u8, u16 };\n",
    "fn f(a: u8) void {\n" ++
        "    sw: switch (a) {\n" ++
        "        0 => continue :sw 1,\n" ++
        "        1...5 => |v| g(v),\n" ++
        "        inline else => |v, i| g(v + i),\n" ++
        "    }\n" ++
        "}\n",
    "fn f() !void {\n" ++
        "    const a, const b = .{ 1, 2 };\n" ++
        "    var c: u8 = undefined;\n" ++
        "    c, _ = .{ a, b };\n" ++
        "    errdefer g(0);\n" ++
        "    defer g(c);\n" ++
        "}\n",
    "const a: [2:0]u8 = .{ 1, 2 };\n" ++
        "const b = [_:0]u8{ 1, 2 };\n" ++
        "const c = a ++ b;\n" ++
        "const d: ?*align(8) const u8 = null;\n" ++
        "const e = f.?.* orelse unreachable;\n",
    "fn f() align(4) linksection(\".a\") callconv(.c) void {}\n" ++
        "extern fn g(a: u8, ...) c_int;\n" ++
        "pub export var h: u8 align(2) = 0;\n" ++
        "const i = @as(u8, @intCast(j));\n",
    "fn f(a: []const u8) void {\n" ++
        "    outer: inline for (a) |b| {\n" ++
        "        inner: while (b > 0) : (b -= 1) {\n" ++
        "            if (b == 2) continue :outer;\n" ++
        "            if (b == 3) break :inner;\n" ++
        "        } else g();\n" ++
        "    }\n" ++
        "    comptime var c = 0;\n" ++
        "    c += 1;\n" ++
        "}\n",
    "const S = struct {\n" ++
        "    pub const a = 1;\n" ++
        "    b: u8 align(4) = 0,\n" ++
        "    comptime c: u8 = 1,\n" ++
        "\n" ++
        "    pub fn init() S {\n" ++
        "        return .{ .b = 2 };\n" ++
        "    }\n" ++
        "};\n" ++
        "const s: S = .init();\n",
    "test \"a\" {\n" ++
        "    const a = if (b) |c| c else |e| return e;\n" ++
        "    const d = while (e) |f| {\n" ++
        "        break f;\n" ++
        "    } else 0;\n" ++
        "    try g(a, d);\n" ++
        "    nosuspend h();\n" ++
        "}\n",
};

const node_count_max: u32 = 1 << 18;
const out_bytes_max: u32 = 1 << 22;
const path_bytes_max: u32 = 4096;

const quoted_contexts = [_][]const u8{
    "const NAME = 1;\n",
    "const a = b.NAME;\n",
    "const a = .{ .NAME = 1 };\n",
    "const a = .NAME;\n",
    "const a = error.NAME;\n",
    "const E = error{NAME};\n",
    "const E = error{ a, NAME };\n",
    "const E = enum { NAME };\n",
    "const E = enum { NAME = 1 };\n",
    "const S = struct { NAME: u8 };\n",
    "const S = struct { NAME };\n",
    "const S = struct { a: u8, NAME };\n",
    "const S = struct { comptime NAME: u8 = 1 };\n",
    "const S = extern struct { NAME: u8 };\n",
    "const U = union(enum) { NAME, b: u8 };\n",
    "const U = union { NAME: u8 };\n",
    "fn f(NAME: u8) void {}\n",
    "fn NAME() void {}\n",
    "test NAME {}\n",
    "test {\n    NAME: {\n        break :NAME;\n    }\n}\n",
    "test {\n    NAME: while (true) {\n        continue :NAME;\n    }\n}\n",
    "test {\n    NAME: switch (a) {\n        else => {},\n    }\n}\n",
    "test {\n    NAME: inline for (a) |b| {}\n}\n",
    "test {\n    if (a) |NAME| {} else |NAME| {}\n}\n",
    "test {\n    _ = a catch |NAME| b;\n}\n",
    "test {\n    for (a) |NAME| {}\n}\n",
    "test {\n    switch (a) {\n        else => |NAME| {},\n    }\n}\n",
    "test {\n    asm volatile (\"\"\n        : [NAME] \"=r\" (NAME),\n    );\n}\n",
    "test {\n    asm volatile (\"\"\n        :\n        : [NAME] \"r\" (NAME),\n    );\n}\n",
    "test {\n    _ = NAME;\n}\n",
    "NAME: u8,\n",
    "a: u8,\nNAME,\n",
};

const quoted_names = [_][]const u8{
    "",
    "1a",
    "\\'",
    "\\n",
    "\\q",
    "\\t",
    "\\u{1F600}",
    "\\u{7f}",
    "\\u{80}",
    "\\u{e9}",
    "\\x00",
    "\\x31a",
    "\\x3\\x39",
    "\\x5F\\x5F",
    "\\x5f",
    "\\x61bc",
    "\\x66n",
    "\\x74ype",
    "\\x7f",
    "\\x80",
    "_",
    "_\\x30",
    "__",
    "a b",
    "a'b",
    "a\\\"b",
    "a\\\\b",
    "a\\u{62}c",
    "a\\x20b",
    "abc",
    "anyopaque",
    "averyveryveryverylongnamethatislongerthananykeyword",
    "c_int",
    "comptime_int",
    "error",
    "fn",
    "i65535",
    "inline",
    "null",
    "threadlocal",
    "true",
    "type",
    "u01",
    "u8",
    "\xc3\xa9",
};

const residue_name = "residue-format-zig.json";
const skipped_names = [_][]const u8{ "dedent", "indent", "newline" };
const source_bytes_max: u32 = 1 << 28;

const spacing_sources = [_][]const u8{
    "const a = -1 + -%b - ~c;\n" ++
        "const d = !e and &f == g;\n",
    "const a: *u8 = b;\n" ++
        "const c: ?*const u8 = d;\n" ++
        "const e: **u8 = f;\n" ++
        "const g = h * *i;\n",
    "const a: [*:0]const u8 = b;\n" ++
        "const c: [:0]u8 = d;\n" ++
        "const e: [*c]u8 = f;\n" ++
        "const g: [2][2:0]u16 = h;\n",
    "const a: *align(4) const volatile u8 = b;\n" ++
        "const c: *allowzero addrspace(.generic) u8 = d;\n" ++
        "const e: *align(1:2:4) u8 = f;\n",
    "const E = error{A};\n" ++
        "const F = error{ A, B } || E;\n" ++
        "const g = error.A;\n",
    "const S = packed struct(u8) { a: u4, b: u4 };\n" ++
        "const U = union(enum(u8)) { a, b: u8 };\n" ++
        "const T = enum(u2) { a, b };\n",
    "fn f() void {\n" ++
        "    return;\n" ++
        "}\n" ++
        "fn g() u8 {\n" ++
        "    return 1;\n" ++
        "}\n",
    "fn f(a: ?u8, b: anyerror!u8) void {\n" ++
        "    if (a) |c| {\n" ++
        "        _ = c;\n" ++
        "    } else {}\n" ++
        "    if (b) |*c| {\n" ++
        "        _ = c;\n" ++
        "    } else |e| {\n" ++
        "        _ = e;\n" ++
        "    }\n" ++
        "}\n",
    "fn f(a: []u8) void {\n" ++
        "    for (a, 0..) |*b, i| {\n" ++
        "        _ = .{ b, i };\n" ++
        "    }\n" ++
        "    while (g()) |h| : (i += 1) {\n" ++
        "        _ = h;\n" ++
        "    }\n" ++
        "}\n",
    "fn f() !void {\n" ++
        "    errdefer g();\n" ++
        "    const a = h() catch |e| return e;\n" ++
        "    _ = a;\n" ++
        "}\n",
    "fn f() E!void {}\n" ++
        "fn g() anyerror![]u8 {}\n" ++
        "fn h() callconv(.c) void {}\n" ++
        "var i: u8 linksection(\".a\") = 0;\n",
    "const a = if (b) .c else .d;\n" ++
        "const e = switch (f) {\n" ++
        "    .g => |h| h,\n" ++
        "    1...3 => 0,\n" ++
        "    else => 1,\n" ++
        "};\n",
    "test {\n" ++
        "    _ = a[0..b];\n" ++
        "    _ = a[0 .. b + 1];\n" ++
        "    _ = a[c + 1 ..];\n" ++
        "    _ = a[0..b :0];\n" ++
        "    _ = a[0.. :0];\n" ++
        "    for (0..n + 1) |i| _ = i;\n" ++
        "}\n",
    "const a = g(struct {\n" ++
        "    fn h() void {}\n" ++
        "}.h);\n" ++
        "const c = d.?.e.*;\n" ++
        "const f = g().h;\n",
    "fn f() void {\n" ++
        "    if (comptime !g()) return;\n" ++
        "    const a = try h();\n" ++
        "    defer i();\n" ++
        "    _ = a;\n" ++
        "}\n",
    "pub inline fn f(noalias a: *u8) void {\n" ++
        "    _ = a;\n" ++
        "}\n" ++
        "extern \"c\" fn g() void;\n" ++
        "export fn h() void {}\n" ++
        "threadlocal var i: u8 = 0;\n",
    "const a = b * *c;\n" ++
        "const c = d ++ e;\n" ++
        "const f = g orelse h;\n" ++
        "const i = j << 1 >> 2 & 3 | 4 ^ 5;\n",
    "fn f() void {\n" ++
        "    a += 1;\n" ++
        "    b -%= 2;\n" ++
        "    c <<|= 3;\n" ++
        "    d = e;\n" ++
        "}\n",
    "const F = fn (u8) void;\n" ++
        "const G = *const fn () callconv(.c) void;\n",
    "fn f() void {\n" ++
        "    blk: while (true) {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    const a = blk: {\n" ++
        "        break :blk 1;\n" ++
        "    };\n" ++
        "    _ = a;\n" ++
        "}\n",
};

const FilePath = struct {
    name: []const u8,
    root: []const u8,
};

const Bracketed = struct {
    close: []const u8,
    open: []const u8,

    fn push(bracketed: *const Bracketed, count: u32, out: *Buffer) error{Overflow}!void {
        assert(count > 0);
        assert(bracketed.open.len > 0);

        out.clear();

        try out.push("const x = ");

        for (0..count) |_| try out.push(bracketed.open);

        try out.push("1");

        for (0..count) |_| try out.push(bracketed.close);

        try out.push(";\n");
    }
};

const FormatCase = struct {
    source: []const u8,
    wanted: []const u8,
};

const GapRange = struct {
    end: u32,
    start: u32,
};

const LineRange = struct {
    first: u32,
    last: u32,
};

const TextCheck = struct {
    actual: []const u8,
    expected: []const u8,
    name: []const u8,
};

const WordPair = struct {
    after: []const []const u8,
    before: []const []const u8,
};

const token_count_max: u32 = 1 << 18;

fn expect_formatted(case: *const FormatCase) !void {
    const gpa = std.testing.allocator;

    assert(case.source.len > 0);
    assert(case.wanted.len > 0);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(case.source, &out);
    try std.testing.expectEqualStrings(case.wanted, out.const_slice());

    var again: Buffer = try .init(gpa, out_bytes_max);
    defer again.deinit(gpa);

    try held.format(case.wanted, &again);
    try std.testing.expectEqualStrings(case.wanted, again.const_slice());
}

fn zig_formatted(gpa: std.mem.Allocator, source: []const u8) ![]u8 {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    const terminated = try gpa.dupeSentinel(u8, source, 0);
    defer gpa.free(terminated);

    var tree = try std.zig.Ast.parse(gpa, terminated, .{ .mode = .zig });
    defer tree.deinit(gpa);

    if (tree.errors.len > 0) return error.SourceInvalid;
    return tree.renderAlloc(gpa);
}

fn zig_parses(gpa: std.mem.Allocator, source: []const u8) !bool {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    const terminated = try gpa.dupeSentinel(u8, source, 0);
    defer gpa.free(terminated);

    var tree = try std.zig.Ast.parse(gpa, terminated, .{ .mode = .zig });
    defer tree.deinit(gpa);

    return tree.errors.len == 0;
}

fn expect_zig_settled(sources: []const []const u8) !void {
    const gpa = std.testing.allocator;

    assert(sources.len > 0);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var again: Buffer = try .init(gpa, out_bytes_max);
    defer again.deinit(gpa);

    for (sources) |source| {
        assert(source.len > 0);

        try std.testing.expect(try expect_zig_formatted(&held, &out, source));
        try held.format(out.const_slice(), &again);
        try std.testing.expectEqualStrings(out.const_slice(), again.const_slice());
    }
}

fn expect_zig_gaps(options: *const struct { inserted: []const u8, source: []const u8 }) !void {
    const gpa = std.testing.allocator;

    assert(options.source.len > 0);
    assert(options.inserted.len > 0);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const terminated = try gpa.dupeSentinel(u8, options.source, 0);
    defer gpa.free(terminated);

    var tokenizer: std.zig.Tokenizer = .init(terminated);
    var count: u32 = 0;

    for (0..token_count_max) |_| {
        const token = tokenizer.next();
        if (token.tag == .eof) break;

        const start = token.loc.start;

        const edited = try std.mem.concat(
            gpa,
            u8,
            &.{ options.source[0..start], options.inserted, options.source[start..] },
        );

        defer gpa.free(edited);

        count += @intFromBool(try expect_zig_formatted(&held, &out, edited));
    }

    try std.testing.expect(count > 0);
}

fn expect_zig_formatted(held: *Held, out: *Buffer, source: []const u8) !bool {
    const gpa = std.testing.allocator;

    assert(source.len > 0);
    assert(out.capacity() == out_bytes_max);

    const wanted = zig_formatted(gpa, source) catch |err| switch (err) {
        error.SourceInvalid => return false,
        else => |other| return other,
    };

    defer gpa.free(wanted);

    try held.format(source, out);
    try expect_text("diverges from zig fmt", &.{
        .actual = out.const_slice(),
        .expected = wanted,
        .name = source,
    });

    return true;
}

fn spacing_compared(held: *Held, out: *Buffer, formatted: []const u8) !u32 {
    const gpa = std.testing.allocator;

    assert(formatted.len > 0);
    assert(out.capacity() == out_bytes_max);

    const terminated = try gpa.dupeSentinel(u8, formatted, 0);
    defer gpa.free(terminated);

    var tokenizer: std.zig.Tokenizer = .init(terminated);
    var compared: u32 = 0;
    var previous: ?u32 = null;

    for (0..formatted.len + 1) |_| {
        const token = tokenizer.next();
        if (token.tag == .eof) break;

        if (previous) |end| {
            const gap: GapRange = .{ .end = @intCast(token.loc.start), .start = end };
            const variant = try spacing_variant(held, out, formatted, gap);

            if (variant) compared += 1;
        }

        previous = @intCast(token.loc.end);
    }

    assert(compared <= formatted.len);

    return compared;
}

fn spacing_variant(
    held: *Held,
    out: *Buffer,
    formatted: []const u8,
    range: GapRange,
) !bool {
    const gpa = std.testing.allocator;

    assert(range.start <= range.end);
    assert(range.end <= formatted.len);

    const gap = formatted[range.start..range.end];
    const spaced = std.mem.eql(u8, gap, " ");
    const irregular = !spaced and gap.len > 0;
    if (irregular) return false;

    const filler: []const u8 = if (spaced) "" else " ";
    const pieces = [_][]const u8{ formatted[0..range.start], filler, formatted[range.end..] };
    const variant = try std.mem.concat(gpa, u8, &pieces);
    defer gpa.free(variant);

    const rendered = zig_formatted(gpa, variant) catch |err| switch (err) {
        error.SourceInvalid => return false,
        else => |other| return other,
    };

    defer gpa.free(rendered);

    if (!std.mem.eql(u8, rendered, formatted)) return false;

    try held.format(variant, out);
    try expect_text("diverges from zig fmt", &.{
        .actual = out.const_slice(),
        .expected = formatted,
        .name = variant,
    });

    return true;
}

fn variants_expected(variant: Variant, compared_min: u32) !void {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    assert(compared_min > 0);
    assert(line_sources.len > 0);

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var compared: u32 = 0;

    for (spacing_sources ++ line_sources) |formatted| {
        compared += try variants_compared(&held, &out, formatted, variant);
    }

    try std.testing.expect(compared >= compared_min);
}

fn variants_compared(held: *Held, out: *Buffer, formatted: []const u8, variant: Variant) !u32 {
    const gpa = std.testing.allocator;

    assert(formatted.len > 0);
    assert(out.capacity() == out_bytes_max);

    const terminated = try gpa.dupeSentinel(u8, formatted, 0);
    defer gpa.free(terminated);

    var tokenizer: std.zig.Tokenizer = .init(terminated);
    var compared: u32 = 0;
    var previous: ?u32 = null;

    for (0..formatted.len + 1) |_| {
        const token = tokenizer.next();
        if (token.tag == .eof) break;

        if (previous) |gap_start| {
            const gap: GapRange = .{ .end = @intCast(token.loc.start), .start = gap_start };
            const checked = try variant_compared(held, out, formatted, gap, variant);

            if (checked) compared += 1;
        }

        previous = @intCast(token.loc.end);
    }

    assert(compared <= formatted.len);

    return compared;
}

fn variant_compared(
    held: *Held,
    out: *Buffer,
    formatted: []const u8,
    range: GapRange,
    variant: Variant,
) !bool {
    const gpa = std.testing.allocator;

    assert(range.start <= range.end);
    assert(range.end <= formatted.len);

    const lined = std.mem.findScalar(u8, formatted[range.start..range.end], '\n') != null;
    const kept = variant == .commented and lined;
    const resumed = if (kept) range.start else range.end;

    const filler: []const u8 = switch (variant) {
        .broken => if (lined) return false else "\n",
        .commented => if (lined) " // c" else " // c\n",
        .joined => if (lined) " " else return false,
    };

    const pieces = [_][]const u8{ formatted[0..range.start], filler, formatted[resumed..] };
    const source = try std.mem.concat(gpa, u8, &pieces);
    defer gpa.free(source);

    if (!try zig_settled(gpa, source)) return false;
    return expect_zig_formatted(held, out, source);
}

fn zig_settled(gpa: std.mem.Allocator, source: []const u8) !bool {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    const once = zig_formatted(gpa, source) catch |err| switch (err) {
        error.SourceInvalid => return false,
        else => |other| return other,
    };

    defer gpa.free(once);

    const twice = zig_formatted(gpa, once) catch |err| switch (err) {
        error.SourceInvalid => return false,
        else => |other| return other,
    };

    defer gpa.free(twice);

    return std.mem.eql(u8, once, twice);
}

fn enum_cast_prefix(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
) bool {
    assert(tokens.len == raw.len);
    assert(index < raw.len);

    if (raw[index] != .builtin) return false;
    if (index + 2 >= raw.len) return false;
    if (raw[index + 1] != .paren_open) return false;
    if (raw[index + 2] != .builtin) return false;
    if (!std.mem.eql(u8, tokens[index].text(source), "@fromBackingInt")) return false;
    return std.mem.eql(u8, tokens[index + 2].text(source), "@intCast");
}

fn kinds_skipped(kind: Kind) bool {
    assert(kind.is_token());

    const name = kind.name();

    assert(name.len > 0);

    for (skipped_names) |skipped| {
        if (std.mem.eql(u8, name, skipped)) return true;
    }

    return false;
}

fn word_of(token: Token, source: []const u8) []const u8 {
    assert(token.length > 0);
    assert(token.end() <= source.len);

    if (token.kind == .string) return "<string>";

    const text = token.text(source);
    const name = std.mem.trimStart(u8, text, "@");

    for (casts) |cast| {
        if (std.mem.eql(u8, name, cast)) return "<cast>";
    }

    return text;
}

fn lines_of(bytes: []const u8, lines: LineRange) []const u8 {
    assert(lines.first <= lines.last);
    assert(bytes.len <= std.math.maxInt(u32));

    var line: u32 = 0;
    var start: usize = 0;
    var end: usize = bytes.len;

    for (bytes, 0..) |byte, offset| {
        if (byte != '\n') continue;

        line += 1;

        if (line == lines.first) start = offset + 1;

        if (line == lines.last + 1) {
            end = offset + 1;

            break;
        }
    }

    assert(start <= end);

    return bytes[start..end];
}

fn fixtures(gpa: std.mem.Allocator) !std.ArrayList(Fixture) {
    const io = std.testing.io;
    var found: std.ArrayList(Fixture) = .empty;
    errdefer fixtures_free(gpa, &found);

    var directory = try std.Io.Dir.cwd().openDir(io, fixture_root, .{ .iterate = true });
    defer directory.close(io);

    var iterator = directory.iterate();

    for (0..file_count_max) |_| {
        const entry = try iterator.next(io) orelse break;
        if (!std.mem.eql(u8, std.Io.Dir.path.extension(entry.name), extension)) continue;

        const limit: std.Io.Limit = .limited(source_bytes_max);
        const source = try directory.readFileAlloc(io, entry.name, gpa, limit);
        errdefer gpa.free(source);

        const name = try gpa.dupe(u8, entry.name);
        errdefer gpa.free(name);

        try found.append(gpa, .{ .name = name, .source = source });
    }

    std.mem.sort(Fixture, found.items, {}, fixture_less_than);

    try require(found.items.len > fixture_count_min, "{s} holds too few fixtures", .{fixture_root});

    assert(found.items.len <= file_count_max);
    assert(fixture_less_than({}, found.items[0], found.items[1]));

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), extension);
}

fn fixtures_free(gpa: std.mem.Allocator, found: *std.ArrayList(Fixture)) void {
    assert(found.items.len <= found.capacity);
    assert(found.items.len <= file_count_max);

    for (found.items) |fixture| {
        gpa.free(fixture.name);
        gpa.free(fixture.source);
    }

    found.deinit(gpa);
    found.* = undefined;
}

fn fixture_less_than(context: void, left: Fixture, right: Fixture) bool {
    _ = context;

    assert(left.name.len > 0);
    assert(right.name.len > 0);

    return std.mem.lessThan(u8, left.name, right.name);
}

fn read_under(gpa: std.mem.Allocator, location: *const FilePath) ![]u8 {
    assert(location.root.len > 0);
    assert(location.name.len > 0);

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}", .{ location.root, location.name });
    const limit: std.Io.Limit = .limited(source_bytes_max);

    assert(path.len > location.name.len);

    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, gpa, limit);
}

fn write_under(location: *const FilePath, data: []const u8) !void {
    assert(location.root.len <= std.math.maxInt(u32));
    assert(location.name.len > 0);
    assert(data.len <= std.math.maxInt(u32));

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}", .{ location.root, location.name });

    assert(path.len == location.root.len + location.name.len + 1);

    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = path, .data = data });
}

fn is_complete(result: HeldError!void) bool {
    if (std.meta.isError(result)) return false;

    return true;
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn expect_text(comptime message: []const u8, check: *const TextCheck) !void {
    comptime assert(message.len > 0);
    assert(check.name.len > 0);
    assert(check.expected.len <= std.math.maxInt(u32));
    assert(check.actual.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, check.expected, check.actual)) return;

    std.debug.print("{s} " ++ message ++ "\n", .{check.name});

    return std.testing.expectEqualStrings(check.expected, check.actual);
}

fn expect_words(name: []const u8, pair: *const WordPair) !void {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    const shared = @min(pair.before.len, pair.after.len);

    assert(name.len > 0);
    assert(shared <= pair.before.len);

    for (0..shared) |index| {
        if (std.mem.eql(u8, pair.before[index], pair.after[index])) continue;

        const message = "{s} split, joined, lost, or gained a word: word {d} `{s}` became `{s}`\n";

        std.debug.print(message, .{ name, index, pair.before[index], pair.after[index] });

        return error.TestUnexpectedResult;
    }

    try require(
        pair.before.len == pair.after.len,
        "{s} split, joined, lost, or gained a word: {d} words became {d}",
        .{ name, pair.before.len, pair.after.len },
    );
}

test "formatting formatted output changes nothing" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        const first = twice.held.format(fixture.source, &twice.first);

        try require(is_complete(first), "{s}", .{fixture.name});

        const once = twice.first.const_slice();
        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});
        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = fixture.name,
        });
    }
}

test "formatting keeps every token it was given" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        try held.format(fixture.source, &out);
        try relations.expect_kinds(gpa, &held, fixture, out.const_slice());
    }
}

test "formatting keeps every comment it was given" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        try held.format(fixture.source, &out);
        try relations.expect_comments(gpa, &held, fixture, out.const_slice());
        try relations.expect_comment_ends(fixture);
    }
}

test "a dump writes the formatted fixtures" {
    const gpa = std.testing.allocator;
    var root_bytes: [environment.value_bytes_max]u8 = undefined;
    const root = environment.get(dump_variable, &root_bytes) orelse return;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        try held.format(fixture.source, &out);
        try write_under(&.{ .name = fixture.name, .root = root }, out.const_slice());
    }
}

test "the formatted output matches the oracle modulo residue" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    var compared: u32 = 0;

    for (found.items) |fixture| {
        if (carried.contains(fixture.name)) continue;

        try held.format(fixture.source, &out);

        const golden = try read_under(gpa, &.{ .name = fixture.name, .root = golden_root });
        defer gpa.free(golden);

        const message = "diverges from zig fmt and no residue row names it";
        const check: TextCheck = .{
            .actual = out.const_slice(),
            .expected = golden,
            .name = fixture.name,
        };

        try expect_text(message, &check);

        compared += 1;
    }

    try require(
        compared >= floor.fixture_format_zig,
        "the Zig fixtures lost a formatting: {d} compared, floor {d}",
        .{ compared, floor.fixture_format_zig },
    );
}

test "every residue row names a fixture that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (carried.fixtures.items) |name| {
        const source = try read_under(gpa, &.{ .name = name, .root = fixture_root });
        defer gpa.free(source);

        try held.format(source, &out);

        const golden = try read_under(gpa, &.{ .name = name, .root = golden_root });
        defer gpa.free(golden);

        const diverged = !std.mem.eql(u8, out.const_slice(), golden);

        try require(diverged, "{s} matches zig fmt and needs no residue row", .{name});
    }
}

test "a file that does not parse is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("fn f( {\n", &out));
    try std.testing.expect(out.empty());
}

test "a range reads back the lines it names" {
    const gpa = std.testing.allocator;
    const source = "fn f() void {\nconst x=1;\n_=x;\n}\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var whole: Buffer = try .init(gpa, out_bytes_max);
    defer whole.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &whole);

    const formatted = whole.const_slice();
    const span = try held.range(source, .{ .first = 1, .last = 2 }, &out);

    try std.testing.expectEqualStrings(formatted, out.const_slice());
    try std.testing.expectEqualStrings(
        lines_of(formatted, .{ .first = 1, .last = 2 }),
        span.text(out.const_slice()),
    );
}

test "the three relations hold over the corpus" {
    const gpa = std.testing.allocator;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);
    defer files.deinit(gpa);

    var tally: RelationsWorker.Tally = .{};

    try stripe.run(RelationsWorker, gpa, &.{}, files.slice(), &tally);
}

test "formatting keeps every word it was given" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        try held.format(fixture.source, &out);

        _ = arena.reset(.retain_capacity);

        const before = try held.words(arena.allocator(), fixture.source);
        const after = try held.words(arena.allocator(), out.const_slice());

        try expect_words(fixture.name, &.{ .after = after, .before = before });
    }
}

test "a switch prong lists its cases without the columns a row takes" {
    const source = "const E = enum { aaa, b, cccccccccc, d };\n" ++
        "fn f(e: E) u8 {\n" ++
        "    return switch (e) {\n" ++
        "        .aaa, .b => 1,\n" ++
        "        .cccccccccc, .d => 2,\n" ++
        "    };\n" ++
        "}\n" ++
        "const t = [_]u32{\n" ++
        "    1, 2,\n" ++
        "    400, 5,\n" ++
        "};\n";

    const wanted = "const E = enum { aaa, b, cccccccccc, d };\n" ++
        "fn f(e: E) u8 {\n" ++
        "    return switch (e) {\n" ++
        "        .aaa, .b => 1,\n" ++
        "        .cccccccccc, .d => 2,\n" ++
        "    };\n" ++
        "}\n" ++
        "const t = [_]u32{\n" ++
        "    1,   2,\n" ++
        "    400, 5,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body whose head stands on a continuation indents from that line" {
    const source = "fn f() u8 {\n" ++
        "    const held =\n" ++
        "        for ([_]u8{ 1, 2, 3 }) |value| {\n" ++
        "            if (value == 2) break value;\n" ++
        "        } else 0;\n" ++
        "    return held;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an operator chain steps a level where the operators bind harder" {
    const source = "const a: u64 = 1;\n" ++
        "const b: u64 = 2;\n" ++
        "const c: u64 = 3;\n" ++
        "const d: u64 = 4;\n" ++
        "fn f() u64 {\n" ++
        "    const p =\n" ++
        "        a +\n" ++
        "        b *\n" ++
        "        c +\n" ++
        "        d;\n" ++
        "    const q =\n" ++
        "        a *\n" ++
        "        b +\n" ++
        "        c;\n" ++
        "    return p + q;\n" ++
        "}\n";

    const wanted = "const a: u64 = 1;\n" ++
        "const b: u64 = 2;\n" ++
        "const c: u64 = 3;\n" ++
        "const d: u64 = 4;\n" ++
        "fn f() u64 {\n" ++
        "    const p =\n" ++
        "        a +\n" ++
        "        b *\n" ++
        "            c +\n" ++
        "        d;\n" ++
        "    const q =\n" ++
        "        a *\n" ++
        "        b +\n" ++
        "        c;\n" ++
        "    return p + q;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a bracket inside a headers condition indents from the line it opened on" {
    const source = "fn f() void {\n" ++
        "    if (aaa and\n" ++
        "        other(\n" ++
        "        one,\n" ++
        "        two,\n" ++
        "    )) {\n" ++
        "        stage();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    if (aaa and\n" ++
        "        other(\n" ++
        "            one,\n" ++
        "            two,\n" ++
        "        ))\n" ++
        "    {\n" ++
        "        stage();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body whose header ends over indented takes a line of its own" {
    const source = "fn f() void {\n" ++
        "    if (aaa and\n" ++
        "        bbb) {\n" ++
        "        one();\n" ++
        "    }\n" ++
        "    if (call(\n" ++
        "        aaa,\n" ++
        "    ) == 0) {\n" ++
        "        two();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    if (aaa and\n" ++
        "        bbb)\n" ++
        "    {\n" ++
        "        one();\n" ++
        "    }\n" ++
        "    if (call(\n" ++
        "        aaa,\n" ++
        "    ) == 0) {\n" ++
        "        two();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a headers body steps in from the header and its else steps back" {
    const source = "fn f() void {\n" ++
        "    const held =\n" ++
        "        if (a)\n" ++
        "        if (b)\n" ++
        "        one\n" ++
        "        else\n" ++
        "        two\n" ++
        "        else\n" ++
        "        three;\n" ++
        "    _ = held;\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const held =\n" ++
        "        if (a)\n" ++
        "            if (b)\n" ++
        "                one\n" ++
        "            else\n" ++
        "                two\n" ++
        "        else\n" ++
        "            three;\n" ++
        "    _ = held;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a continuation opened inside another steps in from it" {
    const source = "fn f() void {\n" ++
        "    const held =\n" ++
        "        if (a)\n" ++
        "        one\n" ++
        "    else\n" ++
        "        two;\n" ++
        "    _ = held;\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const held =\n" ++
        "        if (a)\n" ++
        "            one\n" ++
        "        else\n" ++
        "            two;\n" ++
        "    _ = held;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment takes the level of the code below it" {
    const source = "fn f() void {\n" ++
        "    const held = value.first()\n" ++
        "    // A remark standing inside a continuation.\n" ++
        "        .second();\n" ++
        "    _ = held;\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const held = value.first()\n" ++
        "        // A remark standing inside a continuation.\n" ++
        "        .second();\n" ++
        "    _ = held;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a continue clause stands at the level its header took" {
    const source = "fn f() void {\n" ++
        "    var i: u8 = 0;\n" ++
        "    while (i < ten and\n" ++
        "        i < twenty) //\n" ++
        "        : (i += 1) {\n" ++
        "        one();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    var i: u8 = 0;\n" ++
        "    while (i < ten and\n" ++
        "        i < twenty) //\n" ++
        "    : (i += 1) {\n" ++
        "        one();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a run of nested casts is written in one order" {
    const source = "fn f(ctx: *anyopaque) void {\n" ++
        "    const held = @constCast(@alignCast(@ptrCast(ctx)));\n" ++
        "    _ = held;\n" ++
        "}\n";

    const wanted = "fn f(ctx: *anyopaque) void {\n" ++
        "    const held = @ptrCast(@alignCast(@constCast(ctx)));\n" ++
        "    _ = held;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a slices own sentinel takes the blank a types sentinel does not" {
    const source = "fn f(buffer: []u8, read: usize) void {\n" ++
        "    var one: [614:0]u8 = undefined;\n" ++
        "    const two = buffer[0..read :0];\n" ++
        "    _ = one;\n" ++
        "    _ = two;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a line past a multiline string steps back out of it" {
    const source = "fn f(buf: []u8) void {\n" ++
        "    const held = call(\n" ++
        "        \\\\one\n" ++
        "    ++\n" ++
        "        \\\\two\n" ++
        "        , buf);\n" ++
        "    const kept = .{\n" ++
        "        \\\\three\n" ++
        "        ,\n" ++
        "        4,\n" ++
        "    };\n" ++
        "    _ = held;\n" ++
        "    _ = kept;\n" ++
        "}\n";

    const wanted = "fn f(buf: []u8) void {\n" ++
        "    const held = call(\n" ++
        "        \\\\one\n" ++
        "    ++\n" ++
        "        \\\\two\n" ++
        "    , buf);\n" ++
        "    const kept = .{\n" ++
        "        \\\\three\n" ++
        "        ,\n" ++
        "        4,\n" ++
        "    };\n" ++
        "    _ = held;\n" ++
        "    _ = kept;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a sole element hugs the brace holding it however it parts" {
    const source = "fn f() void {\n" ++
        "    try p(\"a\", .{ sized(\n" ++
        "        one,\n" ++
        "    ) });\n" ++
        "    try p(\"a\", .{ one, sized(\n" ++
        "        two,\n" ++
        "    ) });\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    try p(\"a\", .{sized(\n" ++
        "        one,\n" ++
        "    )});\n" ++
        "    try p(\"a\", .{ one, sized(\n" ++
        "        two,\n" ++
        "    ) });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an element spelling lines of its own takes a row of its own" {
    const source = "const held = .{\n" ++
        "    .{\n" ++
        "        one, Mapping{\n" ++
        "            .name = \"two\",\n" ++
        "        },\n" ++
        "    },\n" ++
        "    .{ three, Mapping{\n" ++
        "        .name = \"four\",\n" ++
        "    } },\n" ++
        "};\n";

    const wanted = "const held = .{\n" ++
        "    .{\n" ++
        "        one,\n" ++
        "        Mapping{\n" ++
        "            .name = \"two\",\n" ++
        "        },\n" ++
        "    },\n" ++
        "    .{ three, Mapping{\n" ++
        "        .name = \"four\",\n" ++
        "    } },\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a payload the source parted steps in from the header opening it" {
    const source = "fn f() void {\n" ++
        "    for (one, two) |\n" ++
        "    first,\n" ++
        "    second,\n" ++
        "    | {\n" ++
        "        _ = .{ first, second };\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    for (one, two) |\n" ++
        "        first,\n" ++
        "        second,\n" ++
        "    | {\n" ++
        "        _ = .{ first, second };\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a conditions operator under a trailing comment keeps the headers level" {
    const source = "fn f(link: []const u8) void {\n" ++
        "    if (one(link) // external.\n" ++
        "        or two(link) // email.\n" ++
        "    ) {\n" ++
        "        return;\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f(link: []const u8) void {\n" ++
        "    if (one(link) // external.\n" ++
        "    or two(link) // email.\n" ++
        "    ) {\n" ++
        "        return;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment between two operands keeps the precedence the chain stands at" {
    const source = "const a = if (element_count >=\n" ++
        "    // one\n" ++
        "    capacity +\n" ++
        "    // two\n" ++
        "    1 +\n" ++
        "    // three\n" ++
        "    2)\n" ++
        "    naive\n" ++
        "else\n" ++
        "    naive - 1;\n";

    const wanted = "const a = if (element_count >=\n" ++
        "    // one\n" ++
        "    capacity +\n" ++
        "        // two\n" ++
        "        1 +\n" ++
        "        // three\n" ++
        "        2)\n" ++
        "    naive\n" ++
        "else\n" ++
        "    naive - 1;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an arm body under a comment run keeps the arms own level" {
    const source = "fn f(n: u8) ?u8 {\n" ++
        "    return switch (n) {\n" ++
        "        0 =>\n" ++
        "            // one\n" ++
        "            // two\n" ++
        "            call(\n" ++
        "                a,\n" ++
        "            ),\n" ++
        "        else => null,\n" ++
        "    };\n" ++
        "}\n";

    const wanted = "fn f(n: u8) ?u8 {\n" ++
        "    return switch (n) {\n" ++
        "        0 =>\n" ++
        "        // one\n" ++
        "        // two\n" ++
        "        call(\n" ++
        "            a,\n" ++
        "        ),\n" ++
        "        else => null,\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a struct initialiser field under a trailing comment keeps its own level" {
    const source = "const g = init(gpa, .{\n" ++
        "    .alpha = one,\n" ++
        "    .beta = //\n" ++
        "        two,\n" ++
        "});\n" ++
        "const v = struct {\n" ++
        "    alpha: u8 = //\n" ++
        "        one,\n" ++
        "};\n";

    const wanted = "const g = init(gpa, .{\n" ++
        "    .alpha = one,\n" ++
        "    .beta = //\n" ++
        "    two,\n" ++
        "});\n" ++
        "const v = struct {\n" ++
        "    alpha: u8 = //\n" ++
        "        one,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body an orelse opens indents from the line it opened on" {
    const source = "fn f() void {\n" ++
        "    const held: i64 = if (client == 0)\n" ++
        "        @intCast(stamp)\n" ++
        "    else\n" ++
        "        clock.sync() orelse {\n" ++
        "        one();\n" ++
        "        return;\n" ++
        "    };\n" ++
        "    _ = held;\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const held: i64 = if (client == 0)\n" ++
        "        @intCast(stamp)\n" ++
        "    else\n" ++
        "        clock.sync() orelse {\n" ++
        "            one();\n" ++
        "            return;\n" ++
        "        };\n" ++
        "    _ = held;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a wrapping negation closes up against its operand" {
    const source = "fn f(less_than: u64, x: u64) void {\n" ++
        "    const t = -%less_than;\n" ++
        "    const u = x -% less_than;\n" ++
        "    _ = .{ t, u };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a break after an equals stays where the source wrote it" {
    const source = "fn f() void {\n" ++
        "    const prepare =\n" ++
        "        replica_storage.area_memory(.{ .wal_prepares = .{ .slot = slot } });\n" ++
        "    const wal_prepare: *const vsr.Header.Prepare =\n" ++
        "        std.mem.bytesAsValue(\n" ++
        "            vsr.Header.Prepare,\n" ++
        "            integrity.buffer_prepare[0..@sizeOf(vsr.Header)],\n" ++
        "        );\n" ++
        "    _ = .{ prepare, wal_prepare };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a headers parenthesised operand keeps the breaks the source wrote" {
    const source = "fn f() void {\n" ++
        "    if ((repl.completion.prefix.count() + repl.completion.suffix.count() +\n" ++
        "        current_completion.len) >= repl_history_entry_bytes_without_nul)\n" ++
        "    {\n" ++
        "        return;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a blank line between the comments of an otherwise empty block is kept" {
    const source = "fn f() void {\n" ++
        "    switch (err) {\n" ++
        "        error.SocketNotConnected => {\n" ++
        "            // This should only happen if we for some reason decide to terminate.\n" ++
        "\n" ++
        "            // TODO: This currently happens in other cases.\n" ++
        "        },\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a merged error set inside a tagged union stays on its own line" {
    const source = "pub const IpAddress = union(enum) {\n" ++
        "    pub const ListenError = error{\n" ++
        "        /// The address is already taken.\n" ++
        "        AddressInUse,\n" ++
        "        /// One of the `ListenOptions` is not supported by the Io implementation.\n" ++
        "        OptionUnsupported,\n" ++
        "    } || Io.UnexpectedError || Io.Cancelable;\n" ++
        "\n" ++
        "    pub const ListenOptions = struct {\n" ++
        "        kernel_backlog: u31 = default_kernel_backlog,\n" ++
        "    };\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an inline assembly operand spaces its constraint and steps two columns in" {
    const source = "fn f(x: u32) u32 {\n" ++
        "    asm volatile (\"\" ::: .{ .memory = true });\n" ++
        "    const result = asm volatile (\n" ++
        "        \\\\local.get %[ptr]\n" ++
        "        \\\\local.set %[ret]\n" ++
        "        : [ret] \"=r\" (-> u32),\n" ++
        "        : [ptr] \"r\" (x),\n" ++
        "          [expected] \"r\" (x),\n" ++
        "    );\n" ++
        "    return asm (\"mov\"\n" ++
        "        : [ret] \"=r\" (-> u32),\n" ++
        "        : [x] \"r\" (x),\n" ++
        "          [y] \"r\" (result),\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a switch owns its brace and an assert binding reads its members" {
    const source = "fn f() void {\n" ++
        "    var fill: ?u8 = if (parser.peek(1)) |b|\n" ++
        "        switch (b) {\n" ++
        "            '<', '^', '>' => parser.char(),\n" ++
        "            else => null,\n" ++
        "        }\n" ++
        "    else\n" ++
        "        null;\n" ++
        "    switch (x) {\n" ++
        "        .static_assert => |assert| {\n" ++
        "            repr.data[0] = @intFromEnum(assert.cond);\n" ++
        "        },\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "    _ = &fill;\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    var fill: ?u8 = if (parser.peek(1)) |b|\n" ++
        "        switch (b) {\n" ++
        "            '<', '^', '>' => parser.char(),\n" ++
        "            else => null,\n" ++
        "        }\n" ++
        "    else\n" ++
        "        null;\n" ++
        "    switch (x) {\n" ++
        "        .static_assert => |assert| {\n" ++
        "            repr.data[0] = @backingInt(assert.cond);\n" ++
        "        },\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "    _ = &fill;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a row measures its elements without the comments around them" {
    const source = "const exp2dt = [_]f64{\n" ++
        "    //  exp2(z + eps)          eps\n" ++
        "    0x1.6a09e667f3d5dp-1, 0x1.9880p-44,\n" ++
        "    0x1.6b052fa751744p-1, 0x1.8000p-50,\n" ++
        "};\n" ++
        "const args = .{\n" ++
        "    \"-rdynamic\", //\n" ++
        "    \"--dep\", \"Walk\", //\n" ++
        "    \"--dep\", \"html_render\", //\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a region zig fmt turns off prints as the source wrote it" {
    const source = "const a = 1; // zig fmt: off\n" ++
        "const  b  =  2;\n" ++
        "\tconst  c = 3;\n" ++
        "//zig fmt: on   \n" ++
        "const  d = 4;\n";

    const wanted = "const a = 1; // zig fmt: off\n" ++
        "const  b  =  2;\n" ++
        "    const  c = 3;\n" ++
        "// zig fmt: on\n" ++
        "const d = 4;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a list with a trailing comma takes one item per line" {
    const source = "const p = .{\n" ++
        "    .a = 1, .bb = 2,\n" ++
        "};\n" ++
        "const q = f(\n" ++
        "    a, bb,\n" ++
        ");\n" ++
        "fn g(\n" ++
        "    a: u8, b: u8,\n" ++
        ") void {}\n" ++
        "const E = enum {\n" ++
        "    a, b,\n" ++
        "};\n" ++
        "const Err = error{\n" ++
        "    A, B,\n" ++
        "};\n";

    const wanted = "const p = .{\n" ++
        "    .a = 1,\n" ++
        "    .bb = 2,\n" ++
        "};\n" ++
        "const q = f(\n" ++
        "    a,\n" ++
        "    bb,\n" ++
        ");\n" ++
        "fn g(\n" ++
        "    a: u8,\n" ++
        "    b: u8,\n" ++
        ") void {}\n" ++
        "const E = enum {\n" ++
        "    a,\n" ++
        "    b,\n" ++
        "};\n" ++
        "const Err = error{\n" ++
        "    A,\n" ++
        "    B,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a list without a trailing comma stands on one line" {
    const source = "const x = f(a,\n" ++
        "    b);\n" ++
        "fn h(a: u8,\n" ++
        "    b: u8) void {}\n" ++
        "const y = .{ .a = 1,\n" ++
        "    .b = 2 };\n";

    const wanted = "const x = f(a, b);\n" ++
        "fn h(a: u8, b: u8) void {}\n" ++
        "const y = .{ .a = 1, .b = 2 };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a switch writes a case per line and a for joins its captures" {
    const source = "fn f(x: u8) u8 {\n" ++
        "    return switch (x) {\n" ++
        "        0 => 1, 1 => 2,\n" ++
        "        2,\n" ++
        "        3 => 4,\n" ++
        "        else => 0,\n" ++
        "    };\n" ++
        "}\n" ++
        "fn g(xs: []const u8) void {\n" ++
        "    for (xs,\n" ++
        "        0..) |x,\n" ++
        "        i| {\n" ++
        "        _ = .{ x, i };\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f(x: u8) u8 {\n" ++
        "    return switch (x) {\n" ++
        "        0 => 1,\n" ++
        "        1 => 2,\n" ++
        "        2, 3 => 4,\n" ++
        "        else => 0,\n" ++
        "    };\n" ++
        "}\n" ++
        "fn g(xs: []const u8) void {\n" ++
        "    for (xs, 0..) |x, i| {\n" ++
        "        _ = .{ x, i };\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an array reflows to its first rows width and pads each section" {
    const source = "const a = .{\n" ++
        "    1, 2, 3,\n" ++
        "    4, 5,\n" ++
        "    6, 7, 8,\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    1, 22, 333, // c\n" ++
        "    4444, 5,\n" ++
        "    6, 7, 8,\n" ++
        "};\n";

    const wanted = "const a = .{\n" ++
        "    1, 2, 3,\n" ++
        "    4, 5, 6,\n" ++
        "    7, 8,\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    1,    22, 333, // c\n" ++
        "    4444, 5,  6,\n" ++
        "    7,    8,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a statement ends its line and a keyword stands a space off its parenthesis" {
    const source = "fn f() void { a(); b(); }\n" ++
        "fn g(x: bool) void {\n" ++
        "    if(x) { a(); } else { b(); }\n" ++
        "    while(x) {}\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    a();\n" ++
        "    b();\n" ++
        "}\n" ++
        "fn g(x: bool) void {\n" ++
        "    if (x) {\n" ++
        "        a();\n" ++
        "    } else {\n" ++
        "        b();\n" ++
        "    }\n" ++
        "    while (x) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body brace and an else join the line that heads them" {
    const source = "fn f(x: bool) void\n" ++
        "{\n" ++
        "    if (x)\n" ++
        "    {\n" ++
        "        a();\n" ++
        "    }\n" ++
        "    else {\n" ++
        "        b();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f(x: bool) void {\n" ++
        "    if (x) {\n" ++
        "        a();\n" ++
        "    } else {\n" ++
        "        b();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a blank line at a brace stays only beside a comment" {
    const source = "fn f() void {\n" ++
        "\n" ++
        "    a();\n" ++
        "\n" ++
        "}\n" ++
        "const S = struct {\n" ++
        "\n" ++
        "    a: u8,\n" ++
        "\n" ++
        "};\n" ++
        "fn g() void {\n" ++
        "    a();\n" ++
        "    // tail\n" ++
        "\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    a();\n" ++
        "}\n" ++
        "const S = struct {\n" ++
        "    a: u8,\n" ++
        "};\n" ++
        "fn g() void {\n" ++
        "    a();\n" ++
        "    // tail\n" ++
        "\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body below a continue expression steps in from its header" {
    const source = "fn f() void {\n" ++
        "    var i: usize = 0;\n" ++
        "    while (i < 10) : (i += 1)\n" ++
        "        g(i);\n" ++
        "    while (i < 10)\n" ++
        "        g(i);\n" ++
        "    for (xs) |x|\n" ++
        "        g(x);\n" ++
        "    if (a)\n" ++
        "        g(1)\n" ++
        "    else\n" ++
        "        g(2);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a fallback below its catch steps in from the catch" {
    const source = "fn f() void {\n" ++
        "    const file = if (dep_file_name) |path|\n" ++
        "        d.comp.cwd.createFile(io, path, .{}) catch |er|\n" ++
        "            return d.fatal(\"x\", .{})\n" ++
        "    else\n" ++
        "        Io.File.stdout();\n" ++
        "    _ = file;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a comment above an else keeps the level of the branch it follows" {
    const source = "fn f() void {\n" ++
        "    const T = if (int_info.bits < 32)\n" ++
        "        c_int\n" ++
        "        // otherwise, restore the original C type\n" ++
        "    else if (int_info.bits == 32)\n" ++
        "        c_uint\n" ++
        "    else\n" ++
        "        c_long;\n" ++
        "    _ = T;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an operator below a trailing comment steps in from its statement" {
    const source = "fn f() void {\n" ++
        "    x = ((x >> 2) & (~@as(UT, 0) / 5)) // 0x33...33, aggregate nibbles\n" ++
        "        + (x & (~@as(UT, 0) / 5));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a list one item per line takes the comma its last item left off" {
    const source = "fn f(x: u8) void {\n" ++
        "    switch (x) {\n" ++
        "        0 => {},\n" ++
        "        else => {}\n" ++
        "    }\n" ++
        "    const S = struct {\n" ++
        "        a: u8, // c\n" ++
        "        b: u8\n" ++
        "    };\n" ++
        "    const p = .{\n" ++
        "        .a = 1, // c\n" ++
        "        .b = 2\n" ++
        "    };\n" ++
        "    _ = .{ S, p };\n" ++
        "}\n";

    const wanted = "fn f(x: u8) void {\n" ++
        "    switch (x) {\n" ++
        "        0 => {},\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "    const S = struct {\n" ++
        "        a: u8, // c\n" ++
        "        b: u8,\n" ++
        "    };\n" ++
        "    const p = .{\n" ++
        "        .a = 1, // c\n" ++
        "        .b = 2,\n" ++
        "    };\n" ++
        "    _ = .{ S, p };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an or past a parenthesis steps its operands in once" {
    const source = "fn f() void {\n" ++
        "    const t = (@as(u32, buf[j]) |\n" ++
        "        (@as(u32, buf[j + 1]) << 8) |\n" ++
        "        (@as(u32, buf[j + 2]) << 16)) & 0x7fffff;\n" ++
        "    _ = t;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a brace past a broken condition steps in from the line it opened" {
    const source = "fn f() void {\n" ++
        "    const x = .{\n" ++
        "        .dylib_symlinks = if (options.dylib_symlinks orelse (dest_dir != null and\n" ++
        "            artifact.isDynamicLibrary() and\n" ++
        "            std.Build.wantSharedLibSymLinks(artifact.rootModuleTarget()))) .{\n" ++
        "            .major_only_filename = artifact.major_only_filename.?,\n" ++
        "            .name_only_filename = artifact.name_only_filename.?,\n" ++
        "        } else null,\n" ++
        "    };\n" ++
        "    _ = x;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a grouped branch gives back its indent before the catch past it" {
    const source = "fn f() void {\n" ++
        "    const type_node = (if (variable.initializer) |init|\n" ++
        "        t.transTypeInit(scope, init)\n" ++
        "    else\n" ++
        "        t.transType(scope, variable.qt)) catch |err| switch (err) {\n" ++
        "        error.UnsupportedType => {\n" ++
        "            return t.fail();\n" ++
        "        },\n" ++
        "        else => |e| return e,\n" ++
        "    };\n" ++
        "    _ = type_node;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a brace a return type and a continue colon stand a space off" {
    const source = "fn f(x: u8)?u8 {\n" ++
        "    switch (x){\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "    p.*= 1;\n" ++
        "    while (i < 2): (i += 1) {}\n" ++
        "    return asm volatile(\"\"::: .{ .memory = true });\n" ++
        "}\n" ++
        "fn g(a:?*u8) void {}\n";

    const wanted = "fn f(x: u8) ?u8 {\n" ++
        "    switch (x) {\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "    p.* = 1;\n" ++
        "    while (i < 2) : (i += 1) {}\n" ++
        "    return asm volatile (\"\" ::: .{ .memory = true });\n" ++
        "}\n" ++
        "fn g(a: ?*u8) void {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm template steps in past the indent the asm realizes" {
    const source = "fn f(arch: Arch, abi: Abi) void {\n" ++
        "    switch (arch) {\n" ++
        "        .x86_64 => asm volatile (switch (abi) {\n" ++
        "                .gnux32 =>\n" ++
        "                \\\\  movl $0x4000000b, %%eax\n" ++
        "                \\\\  syscall\n" ++
        "                ,\n" ++
        "                else =>\n" ++
        "                \\\\  movl $11, %%eax\n" ++
        "                ,\n" ++
        "            }\n" ++
        "            :\n" ++
        "            : [ptr] \"{rdi}\" (ptr),\n" ++
        "        ),\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "    asm volatile (if (Gpr == u64)\n" ++
        "            \\\\ st.d $zero, $t0, 0\n" ++
        "            \\\\ st.d $ra, $t0, 8\n" ++
        "        else\n" ++
        "            \\\\ st.w $zero, $t0, 0\n" ++
        "        :\n" ++
        "        : [ctx] \"{$r12}\" (&ctx),\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a multiline string keeps the indent of its first line" {
    const source = "fn f(c: bool, y: u8) void {\n" ++
        "    const x = if (c)\n" ++
        "        \\\\ a\n" ++
        "        \\\\ b\n" ++
        "    else\n" ++
        "        \\\\ c\n" ++
        "        \\\\ d\n" ++
        "    ;\n" ++
        "    const z = switch (y) {\n" ++
        "        0 => \"\",\n" ++
        "        else =>\n" ++
        "        \\\\ e\n" ++
        "        ,\n" ++
        "    };\n" ++
        "    _ = .{ x, z };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an asm operand or clobber bracket steps in two columns" {
    const source = "fn f(s: *Switch) void {\n" ++
        "    return asm volatile (\n" ++
        "        \\\\ mov sp, x4\n" ++
        "        : [received_message] \"={x1}\" (-> *const Switch),\n" ++
        "        : [message_to_send] \"{x1}\" (foo(\n" ++
        "            s,\n" ++
        "            1,\n" ++
        "          )),\n" ++
        "          [other] \"{x9}\" (1),\n" ++
        "        : .{\n" ++
        "          .x0 = true,\n" ++
        "          .memory = true,\n" ++
        "        });\n" ++
        "}\n" ++
        "fn g() void {\n" ++
        "    asm volatile (\"svc #0\" ::: .{\n" ++
        "            .memory = true,\n" ++
        "        });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a multiline string breaks the line only around itself" {
    const source = "fn f() []const u8 {\n" ++
        "    dumpBadDirnameHelp(step,\n" ++
        "    asking_step,\n" ++
        "        \\\\dirname() attempted to traverse outside the cache root.\n" ++
        "        \\\\\n" ++
        "    , .{}) catch {};\n" ++
        "    const s = .{ .a = 1,\n" ++
        "    .b = \\\\x\n" ++
        "    , .c = 2 };\n" ++
        "    _ = s;\n" ++
        "    return \\\\abc\n" ++
        "    ;\n" ++
        "}\n" ++
        "fn g() [\n" ++
        "    directEnumArrayLen(E, max_unused_slots)]Data {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted = "fn f() []const u8 {\n" ++
        "    dumpBadDirnameHelp(step, asking_step,\n" ++
        "        \\\\dirname() attempted to traverse outside the cache root.\n" ++
        "        \\\\\n" ++
        "    , .{}) catch {};\n" ++
        "    const s = .{ .a = 1, .b =\n" ++
        "        \\\\x\n" ++
        "    , .c = 2 };\n" ++
        "    _ = s;\n" ++
        "    return\n" ++
        "    \\\\abc\n" ++
        "    ;\n" ++
        "}\n" ++
        "fn g() [\n" ++
        "    directEnumArrayLen(E, max_unused_slots)\n" ++
        "]Data {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a returned error union stands a space off its prototype" {
    const source = "pub fn write(self: Differ, writer: *Writer)!void {\n" ++
        "    _ = self;\n" ++
        "    _ = writer;\n" ++
        "}\n";

    const wanted = "pub fn write(self: Differ, writer: *Writer) !void {\n" ++
        "    _ = self;\n" ++
        "    _ = writer;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a labeled block that ends a slice takes no sentinel blank" {
    const source = "fn f(b: []const u8) []const u8 {\n" ++
        "    return b[0..len : {\n" ++
        "        break :len 1;\n" ++
        "    }];\n" ++
        "}\n";

    const wanted = "fn f(b: []const u8) []const u8 {\n" ++
        "    return b[0..len: {\n" ++
        "        break :len 1;\n" ++
        "    }];\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a block below its orelse or catch keeps its own line a level in" {
    const source = "fn f() void {\n" ++
        "    const a = g() orelse\n" ++
        "    {\n" ++
        "        return;\n" ++
        "    };\n" ++
        "    const b = g() catch |err|\n" ++
        "{\n" ++
        "        h(err);\n" ++
        "    };\n" ++
        "    _ = .{ a, b };\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const a = g() orelse\n" ++
        "        {\n" ++
        "            return;\n" ++
        "        };\n" ++
        "    const b = g() catch |err|\n" ++
        "        {\n" ++
        "            h(err);\n" ++
        "        };\n" ++
        "    _ = .{ a, b };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a labeled or inline loop on a continuation steps its body in from that line" {
    const source = "fn f() void {\n" ++
        "    const a: u8 =\n" ++
        "        blk: while (it.next()) |x| {\n" ++
        "            break :blk x;\n" ++
        "        } else 0;\n" ++
        "    const b: u8 =\n" ++
        "        inline for (xs) |x| {\n" ++
        "            break x;\n" ++
        "        };\n" ++
        "    _ = .{ a, b };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a block continue expression gives the body the level of its header" {
    const source = "fn f() void {\n" ++
        "    while (a and\n" ++
        "        b) : ({\n" ++
        "        i += 1;\n" ++
        "    }) {\n" ++
        "        g();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an operator that leads its line takes the indent zig fmt has realized" {
    const source = "fn f() void {\n" ++
        "    const z = a +\n" ++
        "        b // c\n" ++
        "        + c;\n" ++
        "    const y = a // c\n" ++
        "        + b;\n" ++
        "    const x = .{\n" ++
        "        .a = b // c\n" ++
        "            + d,\n" ++
        "    };\n" ++
        "    _ = .{ x, y, z };\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const z = a +\n" ++
        "        b // c\n" ++
        "    + c;\n" ++
        "    const y = a // c\n" ++
        "        + b;\n" ++
        "    const x = .{\n" ++
        "        .a = b // c\n" ++
        "        + d,\n" ++
        "    };\n" ++
        "    _ = .{ x, y, z };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a bar past a call is an operator and opens no payload" {
    const source = "fn f() void {\n" ++
        "    const color = .{\n" ++
        "        .opts = f(a) |\n" ++
        "            b,\n" ++
        "    };\n" ++
        "    _ = color;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a branch body opens its brackets a level past the branch" {
    const source = "fn f() !usize {\n" ++
        "    const pos = try convert(if (param) |p|\n" ++
        "        search(\n" ++
        "            p.value,\n" ++
        "        )\n" ++
        "    else\n" ++
        "        search(\n" ++
        "            str.ptr,\n" ++
        "        ));\n" ++
        "    return pos;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "the last link of a chain opens its brackets from the base of the chain" {
    const source = "fn f() void {\n" ++
        "    const y = a\n" ++
        "        .b(\n" ++
        "            x,\n" ++
        "        )\n" ++
        "        .c(\n" ++
        "        y,\n" ++
        "    );\n" ++
        "    const z = .{\n" ++
        "        .accessor = gobject.ext\n" ++
        "            .privateFieldAccessor(\n" ++
        "            Self,\n" ++
        "        ),\n" ++
        "    };\n" ++
        "    _ = .{ y, z };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a declaration literal heading a branch body is no link of a chain" {
    const source = "fn f() Pin {\n" ++
        "    return if (drag_pin.before(click_pin))\n" ++
        "        .init(\n" ++
        "            word_current.start(),\n" ++
        "            false,\n" ++
        "        )\n" ++
        "    else\n" ++
        "        .init(\n" ++
        "            word_start.start(),\n" ++
        "            false,\n" ++
        "        );\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a looser operator ending a line rebases the binding tiers" {
    const source = "test {\n" ++
        "    try testing.expect(\n" ++
        "        reflowed.total_rows - reflowed.rows <=\n" ++
        "            reflowed.limits.max(.lines) or\n" ++
        "            reflowed.pages.first.? ==\n" ++
        "                reflowed.getTopLeft(.active).node,\n" ++
        "    );\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an inline initializer pushes no indent around a multiline string" {
    const source = "const x = [_]S{\n" ++
        "    .{ .label = \"main\", .snippet = \"main\" },\n" ++
        "    .{ .label = \"panic\", .snippet =\n" ++
        "    \\\\pub fn panic(\n" ++
        "    \\\\) noreturn {$0}\n" ++
        "    },\n" ++
        "};\n" ++
        "fn f() void {\n" ++
        "    foo(\n" ++
        "        .{ .b =\n" ++
        "        \\\\x\n" ++
        "    },\n" ++
        "        2,\n" ++
        "    );\n" ++
        "    bar(.{\n" ++
        "        .a = 1,\n" ++
        "    }, .{ .b =\n" ++
        "        \\\\x\n" ++
        "    });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a comment below a multiline string keeps the level of the string" {
    const source = "test \"x\" {\n" ++
        "    try check(\n" ++
        "        \\\\const foo = value.foo();\n" ++
        "        //                  ^^^ resolving foo\n" ++
        "        //                      type parameter\n" ++
        "    , &.{\n" ++
        "        .{ \"const\", .keyword, .{} },\n" ++
        "    });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an index past an unwrap or a dereference stands a space off the else" {
    const source = "fn f(x: ?[]const u32, p: *[4]u32, y: ?u32) u32 {\n" ++
        "    const a = if (y) |i| x.?[i]else 0;\n" ++
        "    const b = if (y) |i| p.*[i]else 0;\n" ++
        "    return a + b;\n" ++
        "}\n";

    const wanted = "fn f(x: ?[]const u32, p: *[4]u32, y: ?u32) u32 {\n" ++
        "    const a = if (y) |i| x.?[i] else 0;\n" ++
        "    const b = if (y) |i| p.*[i] else 0;\n" ++
        "    return a + b;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a typed init in a braceless body keeps its brace on the line" {
    const source = "fn f(c: bool, x: []const u8, i: usize) Arg(Id) {\n" ++
        "    if (c)\n" ++
        "        return Arg(Id){ .param = param, .value = x[i + 1 ..] };\n" ++
        "    while (c)\n" ++
        "        y = Pair(u8, u8){ .a = 1 };\n" ++
        "    for (x) |b|\n" ++
        "        y = Pair(u8, u8){ .a = b };\n" ++
        "    if (aaaa and\n" ++
        "        bbbb)\n" ++
        "        y = union(enum) { a: u8 }{ .a = 1 };\n" ++
        "    while (aaaa and\n" ++
        "        bbbb) |*v| : (i += 1)\n" ++
        "    {\n" ++
        "        g(v);\n" ++
        "    }\n" ++
        "    return Arg(Id){ .param = param, .value = x[i..] };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a pointer's bit range keeps its colons tight" {
    const source = "const A = *align(4: 0: 4) u8;\n" ++
        "const B = *align(@sizeOf(T) : 0 : @sizeOf(T)) const u8;\n" ++
        "const C = *align(blk: {\n" ++
        "    break :blk 4;\n" ++
        "}) u8;\n";

    const wanted = "const A = *align(4:0:4) u8;\n" ++
        "const B = *align(@sizeOf(T):0:@sizeOf(T)) const u8;\n" ++
        "const C = *align(blk: {\n" ++
        "    break :blk 4;\n" ++
        "}) u8;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an init on a line a comptime statement leads hugs its type" {
    const source = "fn f() void {\n" ++
        "    comptime var nodes = [_]ListNode{ .{}, .{} };\n" ++
        "    comptime var s = S{ .f = 123 };\n" ++
        "    comptime g(Bar{ .X = 123 });\n" ++
        "    comptime {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a run of casts is reordered only when no cast repeats and no comment falls inside" {
    const source = "fn f() void {\n" ++
        "    _ = @alignCast(@ptrCast(@alignCast(p)));\n" ++
        "    _ = @constCast(@alignCast(@ptrCast(@constCast(@volatileCast(p)))));\n" ++
        "    _ = @alignCast(@ptrCast( // c\n" ++
        "        x));\n" ++
        "    _ = @volatileCast(@addrSpaceCast(@ptrCast(x)));\n" ++
        "    _ = @alignCast(@ptrCast(x, y));\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    _ = @alignCast(@ptrCast(@alignCast(p)));\n" ++
        "    _ = @constCast(@alignCast(@ptrCast(@constCast(@volatileCast(p)))));\n" ++
        "    _ = @alignCast(@ptrCast( // c\n" ++
        "        x));\n" ++
        "    _ = @ptrCast(@addrSpaceCast(@volatileCast(x)));\n" ++
        "    _ = @ptrCast(@ptrCast(x, y));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm statement closes on its clobbers and joins its colons when it takes no operand" {
    const source = "fn f() void {\n" ++
        "    asm volatile (\n" ++
        "        \\\\syscall\n" ++
        "        :\n" ++
        "        : [number] \"{rax}\" (158),\n" ++
        "        : .{ .rcx = true, .r11 = true }\n" ++
        "    );\n" ++
        "    asm volatile (\"nop\"\n" ++
        "        :\n" ++
        "        :\n" ++
        "        : .{ .memory = true });\n" ++
        "    asm volatile (\"nop\" :: [a] \"r\" (b),);\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    asm volatile (\n" ++
        "        \\\\syscall\n" ++
        "        :\n" ++
        "        : [number] \"{rax}\" (158),\n" ++
        "        : .{ .rcx = true, .r11 = true });\n" ++
        "    asm volatile (\"nop\" ::: .{ .memory = true });\n" ++
        "    asm volatile (\"nop\"\n" ++
        "        :\n" ++
        "        : [a] \"r\" (b),\n" ++
        "    );\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a block a parted header moves to its own line stands at the header's line level" {
    const source = "fn f() void {\n" ++
        "    const x: i9 = @intCast(if (aaaa or\n" ++
        "        bbbb)\n" ++
        "    remaining: {\n" ++
        "        g();\n" ++
        "        break :remaining 0;\n" ++
        "    } else c);\n" ++
        "    const y: i9 = @intCast(if (aaaa or\n" ++
        "        bbbb)\n" ++
        "    {\n" ++
        "        g();\n" ++
        "    } else c);\n" ++
        "    const z = if (a orelse\n" ++
        "        b) |comment|\n" ++
        "    code: {\n" ++
        "        break :code comment;\n" ++
        "    } else full;\n" ++
        "    _ = .{ x, y, z };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a block label joins a one-line header and leaves a parted one with its brace" {
    const source = "const a = if (c)\n" ++
        "blk: {\n" ++
        "    break :blk 1;\n" ++
        "} else 3;\n" ++
        "fn f() void {\n" ++
        "    const x: i9 = @intCast(if (aaaa or\n" ++
        "        bbbb) remaining: {\n" ++
        "        break :remaining 0;\n" ++
        "    } else c);\n" ++
        "    const y: i9 = @intCast(if (aaaa or\n" ++
        "        bbbb) {\n" ++
        "        g();\n" ++
        "    } else c);\n" ++
        "    _ = .{ x, y };\n" ++
        "}\n";

    const wanted = "const a = if (c) blk: {\n" ++
        "    break :blk 1;\n" ++
        "} else 3;\n" ++
        "fn f() void {\n" ++
        "    const x: i9 = @intCast(if (aaaa or\n" ++
        "        bbbb)\n" ++
        "    remaining: {\n" ++
        "        break :remaining 0;\n" ++
        "    } else c);\n" ++
        "    const y: i9 = @intCast(if (aaaa or\n" ++
        "        bbbb)\n" ++
        "    {\n" ++
        "        g();\n" ++
        "    } else c);\n" ++
        "    _ = .{ x, y };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a catch operand line steps one level past the line its left operand starts on" {
    const source = "fn f() void {\n" ++
        "    const x = (if (c)\n" ++
        "        a()\n" ++
        "    else\n" ++
        "        b()) catch |e|\n" ++
        "        panic(\"x\", .{e});\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a declaration literal heading a branch body opens its brackets from its own line" {
    const source = "fn f() void {\n" ++
        "    switch (x) {\n" ++
        "        .optional => if (val) |some|\n" ++
        "            .fromInterned(try pt.intern(.{ .opt = .{\n" ++
        "                .ty = ty.toIntern(),\n" ++
        "                .val = 1,\n" ++
        "            } }))\n" ++
        "        else\n" ++
        "            try pt.nullValue(ty),\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an operator continuation steps one level past the line its left operand starts on" {
    const source = "fn f() void {\n" ++
        "    if (isec.isDontDeadStripIfReferencesLive() and\n" ++
        "        !(mem.eql(u8, isec.sectName(), \"__eh_frame\") or\n" ++
        "            mem.eql(u8, isec.sectName(), \"__compact_unwind\") or\n" ++
        "            isec.attrs() & macho.S_ATTR_DEBUG != 0) and\n" ++
        "        !atom.isAlive() and refersLive(atom, macho_file))\n" ++
        "    {\n" ++
        "        markLive(atom, macho_file);\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an else if condition under an equals that ended its line realizes no operator indent" {
    const source = "fn f() void {\n" ++
        "    const name =\n" ++
        "        if ((target.cpu.arch.isMIPS() or target.cpu.arch == .alpha) and field_name[0" ++
        "] == 'r') name: {\n" ++
        "            break :name c_name;\n" ++
        "        } else if ((target.cpu.arch.isMIPS() and (mem.startsWith(u8, field_name, \"f" ++
        "cc\") or field_name[0] == 'w')) or\n" ++
        "        ((target.cpu.arch.isMIPS() or target.cpu.arch == .alpha) and field_name[0] =" ++
        "= 'f') or\n" ++
        "        (target.cpu.arch == .kvx and !mem.eql(u8, field_name, \"memory\"))) name: {" ++
        "\n" ++
        "            break :name (&c_name_buf)[0 .. 1 + field_name.len];\n" ++
        "        } else if (target.cpu.arch.isSPARC() and\n" ++
        "        (mem.eql(u8, field_name, \"ccr\") or mem.eql(u8, field_name, \"icc\") or mem" ++
        ".eql(u8, field_name, \"xcc\"))) name: {\n" ++
        "            break :name \"icc\";\n" ++
        "        } else field_name;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an operator closed earlier on its line gives back the indent it realized" {
    const source = "fn logSecrets(w: *Writer, context: anytype, secrets: anytype) void {\n" ++
        "    inline for (@typeInfo(@TypeOf(secrets)).@\"struct\".fields) |field| w.print(\"{s" ++
        "}\" ++\n" ++
        "        (if (@hasField(@TypeOf(context), \"counter\")) \"_{d}\" else \"\") ++ \" {x}" ++
        " {x}\\n\", .{field.name} ++\n" ++
        "        (if (@hasField(@TypeOf(context), \"counter\")) .{context.counter} else .{}) " ++
        "++ .{\n" ++
        "        context.client_random,\n" ++
        "        @field(secrets, field.name),\n" ++
        "    }) catch {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a trailing comma call on an operator continuation raises its arguments" {
    const source = "fn f() void {\n" ++
        "    const ok_sent = dest_info.sentinel == null or\n" ++
        "        (src_info.sentinel != null and\n" ++
        "            dest_info.sentinel != null and\n" ++
        "            dest_info.sentinel.?.eql(\n" ++
        "                try pt.getCoerced(src_info.sentinel.?, dest_info.elem_type),\n" ++
        "                dest_info.elem_type,\n" ++
        "                zcu,\n" ++
        "            ));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an else branch call opens its brackets from the indent its line holds" {
    const source = "fn f() !void {\n" ++
        "    switch (x) {\n" ++
        "        .a => {\n" ++
        "            if (dis.enable_aliases and op == .add and S == false and elide_shift and" ++
        " imm12 == 0 and\n" ++
        "                (Rn.alias == .sp or Rd.alias == .sp)) try writer.print(\"{f}{s}{f}{s" ++
        "}{f}\", .{\n" ++
        "                fmtCase(.mov, dis.case),\n" ++
        "                Rn.fmtCase(dis.case),\n" ++
        "            }) else try writer.print(\"{f}{s}{s}{f}{s}{f}{s}#0x{x}\", .{\n" ++
        "                fmtCase(op, dis.case),\n" ++
        "                imm12,\n" ++
        "            });\n" ++
        "        },\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a switch body on a condition continuation steps from the indent count" {
    const source = "fn f() void {\n" ++
        "    if (is_linux and !mf.flags.fallocate_punch_hole_unsupported and\n" ++
        "        size >= mf.flags.block_size.toByteUnits() * 2 - 1) while (true)\n" ++
        "        switch (linux.errno(linux.fallocate(\n" ++
        "            mf.file.handle,\n" ++
        "            @intCast(size),\n" ++
        "        ))) {\n" ++
        "            .SUCCESS => return,\n" ++
        "            .INTR => continue,\n" ++
        "            else => |e| return std.posix.unexpectedErrno(e),\n" ++
        "        };\n" ++
        "    @memset(x, 0);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an init after a multiline string operand steps from its own line" {
    const source = "fn f() void {\n" ++
        "    errdefer std.debug.print(\n" ++
        "        \\\\prev : '{any}'\n" ++
        "        \\\\actual  : {}\n" ++
        "    ++ \"\\n\", .{\n" ++
        "        prev,                                           bytes,                      " ++
        "      old,\n" ++
        "        if (old < expected_len) expected_len else null, betterMatchLen(old, prev, by" ++
        "tes),\n" ++
        "    });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an init after an indented else branch steps from the if line" {
    const source = "fn f() void {\n" ++
        "    switch (x) {\n" ++
        "        .sse => if (abi_size <= 16) {\n" ++
        "            try self.asmMemoryRegister(if (self.hasFeature(.avx))\n" ++
        "                .{ .v_dqa, .mov }\n" ++
        "            else if (self.hasFeature(.sse2))\n" ++
        "                .{ ._dqa, .mov }\n" ++
        "            else\n" ++
        "                .{ ._ps, .mova }, .{\n" ++
        "                .base = .{ .frame = frame_index },\n" ++
        "                .mod = .{ .rm = .{ .size = .xword } },\n" ++
        "            }, src_reg.to128());\n" ++
        "        },\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a jump label keeps its space before the brace of an initializer" {
    const source = "fn f() void {\n" ++
        "    g(.{ .t = x orelse break :skip });\n" ++
        "    g(.{ .t = x orelse continue :skip });\n" ++
        "    g(.{ .t = x orelse break :skip, .u = 1 });\n" ++
        "    g(.{ x, break :b });\n" ++
        "    const a = .{ .t = x orelse break };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an unwrap and an anyframe arrow print the way zig fmt prints them" {
    const source = "fn f(x: ?[]u32, y: ?u32, z: ?*const fn () u32, w: ?*u32, v: ?S) u32 {\n" ++
        "    const a = x.?[0];\n" ++
        "    const c = v.?.field;\n" ++
        "    const d = z.?();\n" ++
        "    const g = w.?.*;\n" ++
        "    const h = y. ?;\n" ++
        "    const typed: anyframe->u32 = undefined;\n" ++
        "    const spaced: anyframe -> u32 = undefined;\n" ++
        "    _ = .{ a, c, d, g, h, typed, spaced };\n" ++
        "    return y.?;\n" ++
        "}\n" ++
        "const S = struct { field: u32 };\n";

    const wanted = "fn f(x: ?[]u32, y: ?u32, z: ?*const fn () u32, w: ?*u32, v: ?S) u32 {\n" ++
        "    const a = x.?[0];\n" ++
        "    const c = v.?.field;\n" ++
        "    const d = z.?();\n" ++
        "    const g = w.?.*;\n" ++
        "    const h = y.?;\n" ++
        "    const typed: anyframe->u32 = undefined;\n" ++
        "    const spaced: anyframe->u32 = undefined;\n" ++
        "    _ = .{ a, c, d, g, h, typed, spaced };\n" ++
        "    return y.?;\n" ++
        "}\n" ++
        "const S = struct { field: u32 };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a token past an unwrap or a dereference takes the space it takes past a name" {
    const tight = "fn f(x: *?[]u32, y: ?u32, z: *u32) T.?{\n" ++
        "    const a = y.?+1;\n" ++
        "    const b = y.?-1;\n" ++
        "    const c = y.?|z.*;\n" ++
        "    const d = z.**%y.?;\n" ++
        "    const e = if (y.?==1) y.?else 0;\n" ++
        "    const g = while (z.*<2) z.*else 0;\n" ++
        "    const h = switch (y.?) {\n" ++
        "        z.*=>y.?,\n" ++
        "        u.?...v.*, w.?=>x.*.?[0..w.?],\n" ++
        "        else => .{y.?},\n" ++
        "    };\n" ++
        "    const i: T.?align(4) = .{ .a = y.?};\n" ++
        "    const j = y.? orelse z.* catch y.? and z.*;\n" ++
        "    z.*=y.?;\n" ++
        "    z.*+=y.?;\n" ++
        "    asm volatile (y.?::: .{});\n" ++
        "    return y.?// held\n" ++
        "    ;\n" ++
        "}\n";

    const loose = "fn f(x: *?[]u32, y: ?u32, z: *u32) T.?  {\n" ++
        "    const a = y.?  + 1;\n" ++
        "    const b = y.?  - 1;\n" ++
        "    const c = y.?  | z.* ;\n" ++
        "    const d = z.*  *% y.? ;\n" ++
        "    const e = if (y.?  == 1) y.?  else 0;\n" ++
        "    const g = while (z.*  < 2) z.*  else 0;\n" ++
        "    const h = switch (y.? ) {\n" ++
        "        z.*  => y.? ,\n" ++
        "        u.? ...v.* , w.?  => x.* .? [0..w.? ],\n" ++
        "        else => .{ y.?  },\n" ++
        "    };\n" ++
        "    const i: T.?  align(4) = .{ .a = y.?  };\n" ++
        "    const j = y.?  orelse z.*  catch y.?  and z.* ;\n" ++
        "    z.*  = y.? ;\n" ++
        "    z.*  += y.? ;\n" ++
        "    asm volatile (y.?  ::: .{});\n" ++
        "    return y.?  // held\n" ++
        "    ;\n" ++
        "}\n";

    const wanted = "fn f(x: *?[]u32, y: ?u32, z: *u32) T.? {\n" ++
        "    const a = y.? + 1;\n" ++
        "    const b = y.? - 1;\n" ++
        "    const c = y.? | z.*;\n" ++
        "    const d = z.* *% y.?;\n" ++
        "    const e = if (y.? == 1) y.? else 0;\n" ++
        "    const g = while (z.* < 2) z.* else 0;\n" ++
        "    const h = switch (y.?) {\n" ++
        "        z.* => y.?,\n" ++
        "        u.?...v.*, w.? => x.*.?[0..w.?],\n" ++
        "        else => .{y.?},\n" ++
        "    };\n" ++
        "    const i: T.? align(4) = .{ .a = y.? };\n" ++
        "    const j = y.? orelse z.* catch y.? and z.*;\n" ++
        "    z.* = y.?;\n" ++
        "    z.* += y.?;\n" ++
        "    asm volatile (y.? ::: .{});\n" ++
        "    return y.? // held\n" ++
        "    ;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = tight, .wanted = wanted });
    try expect_formatted(&.{ .source = loose, .wanted = wanted });
}

test "a range spaces its dots only where a slice bound is an operation" {
    const tight = "fn f() void {\n" ++
        "    const a = b[c..d + 1];\n" ++
        "    const e = b[c + 1..d];\n" ++
        "    const g = b[c..:0];\n" ++
        "    const h = b[c..d:0];\n" ++
        "    const i = b[c - 1..];\n" ++
        "    const j = b[c - 1..:0];\n" ++
        "    const k = b[c +| 1..d];\n" ++
        "    const l = b[(c + 1)..d];\n" ++
        "    const m = b[c..d catch e];\n" ++
        "    for (0..n + 1, a..) |x, y| {}\n" ++
        "    switch (x) {\n" ++
        "        0...1, .p....q => {},\n" ++
        "    }\n" ++
        "}\n" ++
        "extern fn g(x: u32,...) void;\n";

    const loose = "fn f() void {\n" ++
        "    const a = b[c  ..  d + 1];\n" ++
        "    const e = b[c + 1  ..  d];\n" ++
        "    const g = b[c  ..  :0];\n" ++
        "    const h = b[c  ..  d  :0];\n" ++
        "    const i = b[c - 1  ..  ];\n" ++
        "    const j = b[c - 1  ..  :0];\n" ++
        "    const k = b[c +| 1  ..  d];\n" ++
        "    const l = b[(c + 1)  ..  d];\n" ++
        "    const m = b[c  ..  d catch e];\n" ++
        "    for (0  ..  n + 1, a  ..  ) |x, y| {}\n" ++
        "    switch (x) {\n" ++
        "        0  ...  1, .p  ...  .q => {},\n" ++
        "    }\n" ++
        "}\n" ++
        "extern fn g(x: u32,  ...  ) void;\n";

    const wanted = "fn f() void {\n" ++
        "    const a = b[c .. d + 1];\n" ++
        "    const e = b[c + 1 .. d];\n" ++
        "    const g = b[c.. :0];\n" ++
        "    const h = b[c..d :0];\n" ++
        "    const i = b[c - 1 ..];\n" ++
        "    const j = b[c - 1 .. :0];\n" ++
        "    const k = b[c +| 1..d];\n" ++
        "    const l = b[(c + 1)..d];\n" ++
        "    const m = b[c .. d catch e];\n" ++
        "    for (0..n + 1, a..) |x, y| {}\n" ++
        "    switch (x) {\n" ++
        "        0...1, .p....q => {},\n" ++
        "    }\n" ++
        "}\n" ++
        "extern fn g(x: u32, ...) void;\n";

    try expect_formatted(&.{ .source = tight, .wanted = wanted });
    try expect_formatted(&.{ .source = loose, .wanted = wanted });
}

test "a range before a declaration literal keeps the space that ends its dots" {
    const source = "const a = b[0.. .x];\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a pointer type writes each qualifier once in a fixed order" {
    const source = "fn f(a: *const const u8, b: *volatile const u8) *const const u8 {}\n" ++
        "const a: []const const u8 = \"\";\n" ++
        "const b: *volatile volatile u8 = x;\n" ++
        "const c: *allowzero allowzero u8 = x;\n" ++
        "const d: [*c]const const u8 = x;\n" ++
        "const e: [*:0]const const u8 = x;\n" ++
        "const g: [:0]volatile const const volatile u8 = x;\n" ++
        "const h: *const align(4) u8 = x;\n" ++
        "const i: *const align(4:0:4) allowzero volatile addrspace(.gs) const u8 = x;\n" ++
        "const j: *addrspace(.gs) align(4) u8 = x;\n" ++
        "const k: *const const *const const u8 = x;\n" ++
        "const l: *const const fn (*const const u8) void = x;\n" ++
        "const m: *const align(if (*const const u8 == u8) 4 else 8) allowzero u8 = x;\n" ++
        "const n: *const align(blk: {\n" ++
        "    break :blk 4;\n" ++
        "}) u8 = x;\n" ++
        "const o = **const const u8;\n" ++
        "const p: *const\n" ++
        "    const\n" ++
        "    u8 = x;\n" ++
        "const q: *volatile const[]u8 = x;\n" ++
        "const r = [_]type{\n" ++
        "    *const const u8, u8,\n" ++
        "    u16,       *volatile const u32,\n" ++
        "};\n";

    const wanted = "fn f(a: *const u8, b: *const volatile u8) *const u8 {}\n" ++
        "const a: []const u8 = \"\";\n" ++
        "const b: *volatile u8 = x;\n" ++
        "const c: *allowzero u8 = x;\n" ++
        "const d: [*c]const u8 = x;\n" ++
        "const e: [*:0]const u8 = x;\n" ++
        "const g: [:0]const volatile u8 = x;\n" ++
        "const h: *align(4) const u8 = x;\n" ++
        "const i: *allowzero align(4:0:4) addrspace(.gs) const volatile u8 = x;\n" ++
        "const j: *align(4) addrspace(.gs) u8 = x;\n" ++
        "const k: *const *const u8 = x;\n" ++
        "const l: *const fn (*const u8) void = x;\n" ++
        "const m: *allowzero align(if (*const u8 == u8) 4 else 8) const u8 = x;\n" ++
        "const n: *align(blk: {\n" ++
        "    break :blk 4;\n" ++
        "}) const u8 = x;\n" ++
        "const o = **const u8;\n" ++
        "const p: *const u8 = x;\n" ++
        "const q: *const volatile []u8 = x;\n" ++
        "const r = [_]type{\n" ++
        "    *const u8, u8,\n" ++
        "    u16,       *const volatile u32,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a pointer type in a region zig fmt turns off keeps its qualifiers" {
    const source = "// zig fmt: off\n" ++
        "const a: *const   const u8 = x;\n" ++
        "// zig fmt: on\n" ++
        "const b: *const   const u8 = x;\n";

    const wanted = "// zig fmt: off\n" ++
        "const a: *const   const u8 = x;\n" ++
        "// zig fmt: on\n" ++
        "const b: *const u8 = x;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a repeated pointer qualifier goes and the comments around it stay" {
    const source = "const a: *const // one\n" ++
        "    const // two\n" ++
        "    u8 = b;\n";

    const wanted = "const a: *const // one\n" ++
        "// two\n" ++
        "u8 = b;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment behind a pointer qualifier moves with it" {
    const source = "const a = *volatile // one\n" ++
        "    const // two\n" ++
        "    allowzero u8;\n" ++
        "const b = *const align // three\n" ++
        "    (4) u8;\n" ++
        "const c = *const const // four\n" ++
        "    u8;\n";

    const wanted = "const a = *allowzero const // two\n" ++
        "    volatile // one\n" ++
        "    u8;\n" ++
        "const b = *align // three\n" ++
        "    (4) const u8;\n" ++
        "const c = *const // four\n" ++
        "    u8;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a list over several lines without a trailing comma takes one line" {
    const source = "const a = .{\n" ++
        "    .x = 1,\n" ++
        "    .y = 2\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    1,\n" ++
        "    2\n" ++
        "};\n" ++
        "const c = [_]u8{\n" ++
        "    1, 2 };\n" ++
        "const d = T{\n" ++
        "    .x = .{\n" ++
        "        1\n" ++
        "    }\n" ++
        "};\n" ++
        "const e = error{\n" ++
        "    A,\n" ++
        "    B\n" ++
        "};\n";

    const wanted = "const a = .{ .x = 1, .y = 2 };\n" ++
        "const b = .{ 1, 2 };\n" ++
        "const c = [_]u8{ 1, 2 };\n" ++
        "const d = T{ .x = .{1} };\n" ++
        "const e = error{ A, B };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an empty list over several lines closes on the line that opens it" {
    const source = "fn f(\n" ++
        ") void {\n" ++
        "    g(\n" ++
        "    );\n" ++
        "\n" ++
        "    const a = struct {\n" ++
        "    };\n" ++
        "    const b = error{\n" ++
        "    };\n" ++
        "    const c = .{\n" ++
        "    };\n" ++
        "    const d = [_]u8{\n" ++
        "\n" ++
        "    };\n" ++
        "    const e = enum(u8) {\n" ++
        "        // c\n" ++
        "    };\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    g();\n" ++
        "\n" ++
        "    const a = struct {};\n" ++
        "    const b = error{};\n" ++
        "    const c = .{};\n" ++
        "    const d = [_]u8{};\n" ++
        "    const e = enum(u8) {\n" ++
        "        // c\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a trailing comma goes before the comment that ends its list" {
    const source = "const a = .{\n" ++
        "    .x = .{\n" ++
        "        .y = 1 // c\n" ++
        "    } // d\n" ++
        "    // e\n" ++
        "};\n" ++
        "const A = enum {\n" ++
        "    a,\n" ++
        "    b // c\n" ++
        "};\n" ++
        "const B = error{\n" ++
        "    A // c\n" ++
        "};\n" ++
        "const s = switch (a) {\n" ++
        "    1 => 1,\n" ++
        "    2 => 2 // c\n" ++
        "};\n" ++
        "fn f(\n" ++
        "    a: u8 // c\n" ++
        ") void {}\n" ++
        "const b = .{\n" ++
        "    1, 2, // c\n" ++
        "    3 // d\n" ++
        "    // e\n" ++
        "};\n";

    const wanted = "const a = .{\n" ++
        "    .x = .{\n" ++
        "        .y = 1, // c\n" ++
        "    }, // d\n" ++
        "    // e\n" ++
        "};\n" ++
        "const A = enum {\n" ++
        "    a,\n" ++
        "    b, // c\n" ++
        "};\n" ++
        "const B = error{\n" ++
        "    A, // c\n" ++
        "};\n" ++
        "const s = switch (a) {\n" ++
        "    1 => 1,\n" ++
        "    2 => 2, // c\n" ++
        "};\n" ++
        "fn f(\n" ++
        "    a: u8, // c\n" ++
        ") void {}\n" ++
        "const b = .{\n" ++
        "    1, 2, // c\n" ++
        "    3, // d\n" ++
        "    // e\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a field initializer joins a value on the next line to its equals sign" {
    const source = "const a = .{ .x =\n" ++
        "    1, .y = .{ .z =\n" ++
        "    f(1) } };\n" ++
        "const b = T{\n" ++
        "    .x =\n" ++
        "    1,\n" ++
        "    .y = // c\n" ++
        "    2,\n" ++
        "    .z =\n" ++
        "    \\\\a\n" ++
        "    \\\\b\n" ++
        "    ,\n" ++
        "};\n";

    const wanted = "const a = .{ .x = 1, .y = .{ .z = f(1) } };\n" ++
        "const b = T{\n" ++
        "    .x = 1,\n" ++
        "    .y = // c\n" ++
        "    2,\n" ++
        "    .z =\n" ++
        "    \\\\a\n" ++
        "    \\\\b\n" ++
        "    ,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an array keeps its columns where another list gains a trailing comma" {
    const source = "const a = .{\n" ++
        "    1, 20,\n" ++
        "    300, 4,\n" ++
        "};\n" ++
        "const s = switch (b) {\n" ++
        "    1 => 1\n" ++
        "};\n" ++
        "const c = .{\n" ++
        "    1, 20, // d\n" ++
        "    300, 4 // e\n" ++
        "};\n";

    const wanted = "const a = .{\n" ++
        "    1,   20,\n" ++
        "    300, 4,\n" ++
        "};\n" ++
        "const s = switch (b) {\n" ++
        "    1 => 1,\n" ++
        "};\n" ++
        "const c = .{\n" ++
        "    1, 20, // d\n" ++
        "    300, 4, // e\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a closing brace takes its space after another closing brace" {
    const source = "const a = .{ .b = .{ .c = null }};\n" ++
        "const b = .{ 1, .{}};\n" ++
        "const c = f(.{ .a = T{ .b = &.{1}}});\n" ++
        "const d = .{ .a = error{A}};\n" ++
        "const e = if (a) .{ .a = b{}} else .{ .a = .{ .b = .{ .c = 1 }}};\n" ++
        "const g = union(enum) { a, b: struct { c: u8 }};\n" ++
        "const h = .{.{}};\n" ++
        "const i = .{.{ 1, 2 }};\n";

    const wanted = "const a = .{ .b = .{ .c = null } };\n" ++
        "const b = .{ 1, .{} };\n" ++
        "const c = f(.{ .a = T{ .b = &.{1} } });\n" ++
        "const d = .{ .a = error{A} };\n" ++
        "const e = if (a) .{ .a = b{} } else .{ .a = .{ .b = .{ .c = 1 } } };\n" ++
        "const g = union(enum) { a, b: struct { c: u8 } };\n" ++
        "const h = .{.{}};\n" ++
        "const i = .{.{ 1, 2 }};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a blank line between two rows of an array stays where a section ends" {
    const source = "const a = .{\n" ++
        "    \"a\", \"b\",\n" ++
        "\n" ++
        "    \"c\", \"dd\",\n" ++
        "\n" ++
        "    \"e\", \"f\", // g\n" ++
        "    \"h\",\n" ++
        "\n" ++
        "    \"i\", // j\n" ++
        "    \"k\",\n" ++
        "};\n";

    const wanted = "const a = .{\n" ++
        "    \"a\", \"b\",\n" ++
        "\n" ++
        "    \"c\", \"dd\",\n" ++
        "\n" ++
        "    \"e\", \"f\", // g\n" ++
        "    \"h\",\n" ++
        "\n" ++
        "    \"i\", // j\n" ++
        "    \"k\",\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a quoted identifier unquotes where zig fmt unquotes it" {
    const source = "const a = b.@\"type\";\n" ++
        "const c = .{ .@\"type\" = 1, .@\"_\" = 2, .@\"foo\" = 3 };\n" ++
        "const d = error{ @\"type\", @\"_\", @\"Foo\" };\n" ++
        "const E = enum { @\"type\", @\"_\", @\"foo\" = 1 };\n" ++
        "const S = struct { @\"type\": u8, @\"_\": u8, comptime @\"bar\": u8 = 2 };\n" ++
        "const T = struct { @\"u8\", @\"foo\" };\n" ++
        "fn @\"type\"(@\"u8\": u8) void {\n" ++
        "    @\"lbl\": {\n" ++
        "        break :@\"lbl\";\n" ++
        "    }\n" ++
        "    const r = x catch |@\"type\"| y;\n" ++
        "    _ = @\"bool\";\n" ++
        "    _ = @\"foo\";\n" ++
        "}\n" ++
        "const @\"abc\" = 1;\n" ++
        "const @\"a\\x20b\" = 2;\n" ++
        "const @\"\\x31a\" = 3;\n" ++
        "const @\"\\u{7f}\" = 4;\n" ++
        "const @\"\\x3\\x39\" = 5;\n";

    const wanted = "const a = b.type;\n" ++
        "const c = .{ .type = 1, ._ = 2, .foo = 3 };\n" ++
        "const d = error{ type, _, Foo };\n" ++
        "const E = enum { type, @\"_\", foo = 1 };\n" ++
        "const S = struct { type: u8, _: u8, comptime bar: u8 = 2 };\n" ++
        "const T = struct { @\"u8\", foo };\n" ++
        "fn @\"type\"(@\"u8\": u8) void {\n" ++
        "    lbl: {\n" ++
        "        break :lbl;\n" ++
        "    }\n" ++
        "    const r = x catch |@\"type\"| y;\n" ++
        "    _ = @\"bool\";\n" ++
        "    _ = foo;\n" ++
        "}\n" ++
        "const abc = 1;\n" ++
        "const @\"a b\" = 2;\n" ++
        "const @\"1a\" = 3;\n" ++
        "const @\"\\x7f\" = 4;\n" ++
        "const @\"\\\\x39\" = 5;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a quoted identifier agrees with zig fmt in every context" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var compared: u32 = 0;

    for (quoted_contexts) |context| {
        for (quoted_names) |name| {
            const quoted = try gpa.print("@\"{s}\"", .{name});
            defer gpa.free(quoted);

            const source = try std.mem.replaceOwned(u8, gpa, context, "NAME", quoted);
            defer gpa.free(source);

            if (try expect_zig_formatted(&held, &out, source)) compared += 1;
        }
    }

    try std.testing.expect(compared * 2 >= quoted_contexts.len * quoted_names.len);
}

test "a builtin zig fmt renames takes its new name in zig and zon" {
    const source = "const a = @intFromEnum(b);\n" ++
        "const c = @enumFromInt(b);\n" ++
        "const d = @enumFromInt(\n" ++
        "    b,\n" ++
        ");\n" ++
        "const e = @enumFromInt(b) // c\n" ++
        ";\n" ++
        "const f = @enumFromInt(@enumFromInt(b)) + @intFromEnum(c);\n" ++
        "test {\n" ++
        "    // zig fmt: off\n" ++
        "    const a = @enumFromInt(b);\n" ++
        "    // zig fmt: on\n" ++
        "    const c = @enumFromInt(d);\n" ++
        "}\n";

    const wanted = "const a = @backingInt(b);\n" ++
        "const c = @fromBackingInt(@intCast(b));\n" ++
        "const d = @fromBackingInt(@intCast(\n" ++
        "    b,\n" ++
        "));\n" ++
        "const e = @fromBackingInt(@intCast(b)) // c\n" ++
        ";\n" ++
        "const f = @fromBackingInt(@intCast(@fromBackingInt(@intCast(b)))) + @backingInt(c);\n" ++
        "test {\n" ++
        "    // zig fmt: off\n" ++
        "    const a = @enumFromInt(b);\n" ++
        "    // zig fmt: on\n" ++
        "    const c = @fromBackingInt(@intCast(d));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an inline calling convention on a declaration becomes the inline keyword" {
    const source = "fn a() callconv(.@\"inline\") void {}\n" ++
        "pub fn b() callconv(.@\"inline\") void {}\n" ++
        "fn c() callconv(@\"inline\") void {}\n" ++
        "extern fn d() callconv(.@\"inline\") void;\n" ++
        "const T = fn () callconv(.@\"inline\") void;\n" ++
        "fn e() callconv(.@\"inline\") // f\n" ++
        "void {}\n" ++
        "fn g() // h\n" ++
        "callconv(.@\"inline\") void {}\n" ++
        "/// i\n" ++
        "fn j() align(4) callconv(.@\"inline\") !void {}\n" ++
        "const S = struct {\n" ++
        "    fn k() callconv(.@\"inline\") void {}\n" ++
        "};\n";

    const wanted = "inline fn a() void {}\n" ++
        "pub inline fn b() void {}\n" ++
        "fn c() void {}\n" ++
        "extern fn d() void;\n" ++
        "const T = fn () callconv(.@\"inline\") void;\n" ++
        "inline fn e() void {}\n" ++
        "inline fn g() // h\n" ++
        "void {}\n" ++
        "/// i\n" ++
        "inline fn j() align(4) !void {}\n" ++
        "const S = struct {\n" ++
        "    inline fn k() void {}\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an inline calling convention zig fmt would break stays parsable" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "export fn a() callconv(.@\"inline\") void {}\n",
        "inline fn a() callconv(.@\"inline\") void {}\n",
        "noinline fn a() callconv(.@\"inline\") void {}\n",
        "pub inline fn a() callconv(.@\"inline\") void {}\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var again: Buffer = try .init(gpa, out_bytes_max);
    defer again.deinit(gpa);

    for (sources) |source| {
        const broken = try zig_formatted(gpa, source);
        defer gpa.free(broken);

        try std.testing.expect(!try zig_parses(gpa, broken));

        try held.format(source, &out);
        try std.testing.expect(try zig_parses(gpa, out.const_slice()));

        try held.format(out.const_slice(), &again);
        try std.testing.expectEqualStrings(out.const_slice(), again.const_slice());
    }
}

test "an inline calling convention in a nested container takes the indent zig fmt settles on" {
    const gpa = std.testing.allocator;
    const source = "const S = struct {\n    fn a() callconv(.@\"inline\") void {}\n};\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const once = try zig_formatted(gpa, source);
    defer gpa.free(once);

    const twice = try zig_formatted(gpa, once);
    defer gpa.free(twice);

    try std.testing.expect(!std.mem.eql(u8, once, twice));

    try held.format(source, &out);
    try std.testing.expectEqualStrings(twice, out.const_slice());
}

test "an asm section ends in the comma zig fmt adds" {
    const source = "fn f() void {\n" ++
        "    asm volatile (\"\" :: [a] \"r\" (y));\n" ++
        "    asm volatile (\"\" : [a] \"=r\" (b) : [c] \"r\" (d));\n" ++
        "    asm volatile (\"\"\n" ++
        "        : [a] \"=r\" (b)\n" ++
        "        : [c] \"r\" (d)\n" ++
        "        : .{ .memory = true });\n" ++
        "    asm volatile (\"\" : [a] \"=r\" (b), [e] \"=r\" (f) // c\n" ++
        "        : [c] \"r\" (d),);\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    asm volatile (\"\"\n" ++
        "        :\n" ++
        "        : [a] \"r\" (y),\n" ++
        "    );\n" ++
        "    asm volatile (\"\"\n" ++
        "        : [a] \"=r\" (b),\n" ++
        "        : [c] \"r\" (d),\n" ++
        "    );\n" ++
        "    asm volatile (\"\"\n" ++
        "        : [a] \"=r\" (b),\n" ++
        "        : [c] \"r\" (d),\n" ++
        "        : .{ .memory = true });\n" ++
        "    asm volatile (\"\"\n" ++
        "        : [a] \"=r\" (b),\n" ++
        "          [e] \"=r\" (f), // c\n" ++
        "        : [c] \"r\" (d),\n" ++
        "    );\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a switch case with a comment among its items puts each item on its own line" {
    const source = "test {\n" ++
        "    switch (x) {\n" ++
        "        1, // c\n" ++
        "        2 => {},\n" ++
        "        3, 4 // d\n" ++
        "        => {},\n" ++
        "        inline 5...7, // e\n" ++
        "        @enumFromInt(8) => |p| p,\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    switch (x) {\n" ++
        "        1, // c\n" ++
        "        2,\n" ++
        "        => {},\n" ++
        "        3,\n" ++
        "        4, // d\n" ++
        "        => {},\n" ++
        "        inline 5...7, // e\n" ++
        "        @fromBackingInt(@intCast(8)),\n" ++
        "        => |p| p,\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment after the asm parenthesis sits at the indent zig fmt gives it" {
    const source = "pub fn restore() noreturn {\n" ++
        "    asm volatile (\n" ++
        "    // v0 = $0, a0 = $16, sp = $30\n" ++
        "        \\\\ mov $30, $16\n" ++
        "        \\\\ callsys\n" ++
        "    );\n" ++
        "    if (a) asm volatile (\n" ++
        "    // ra = $26\n" ++
        "        \\\\ .cfi_undefined $26\n" ++
        "    );\n" ++
        "    const x = asm volatile (\n" ++
        "    // c\n" ++
        "        \"nop\");\n" ++
        "    g(asm volatile ( // c\n" ++
        "        \"nop\"));\n" ++
        "}\n";

    const wanted = "pub fn restore() noreturn {\n" ++
        "    asm volatile (\n" ++
        "    // v0 = $0, a0 = $16, sp = $30\n" ++
        "        \\\\ mov $30, $16\n" ++
        "        \\\\ callsys\n" ++
        "    );\n" ++
        "    if (a) asm volatile (\n" ++
        "    // ra = $26\n" ++
        "        \\\\ .cfi_undefined $26\n" ++
        "    );\n" ++
        "    const x = asm volatile (\n" ++
        "        // c\n" ++
        "            \"nop\");\n" ++
        "    g(asm volatile ( // c\n" ++
        "            \"nop\"));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment between asm and volatile leaves the lines after it unindented" {
    const source = "fn f() usize {\n" ++
        "    asm // c\n" ++
        "    volatile (\"nop\");\n" ++
        "    const x = asm // c\n" ++
        "    volatile (\"nop\");\n" ++
        "    return asm\n" ++
        "    // c\n" ++
        "    volatile (\n" ++
        "    // d\n" ++
        "        \\\\syscall\n" ++
        "        :\n" ++
        "        // e\n" ++
        "          [ret] \"={rax}\" (-> usize),\n" ++
        "        : [number] \"{rax}\" (number),\n" ++
        "    );\n" ++
        "}\n";

    const wanted = "fn f() usize {\n" ++
        "    asm // c\n" ++
        "    volatile (\"nop\");\n" ++
        "    const x = asm // c\n" ++
        "        volatile (\"nop\");\n" ++
        "    return asm\n" ++
        "    // c\n" ++
        "    volatile (\n" ++
        "    // d\n" ++
        "        \\\\syscall\n" ++
        "        :\n" ++
        "        // e\n" ++
        "          [ret] \"={rax}\" (-> usize),\n" ++
        "        : [number] \"{rax}\" (number),\n" ++
        "    );\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm template continues two levels deeper than the asm keyword" {
    const source = "fn f() void {\n" ++
        "    asm volatile (\"a\" ++\n" ++
        "        \"b\");\n" ++
        "    const x = asm volatile (\"a\" ++\n" ++
        "        \"b\"\n" ++
        "        : [a] \"=r\" (b),\n" ++
        "    );\n" ++
        "    asm volatile (\n" ++
        "        \"a\" ++\n" ++
        "        \"b\");\n" ++
        "    asm (x\n" ++
        "    );\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    asm volatile (\"a\" ++\n" ++
        "            \"b\");\n" ++
        "    const x = asm volatile (\"a\" ++\n" ++
        "            \"b\"\n" ++
        "        : [a] \"=r\" (b),\n" ++
        "    );\n" ++
        "    asm volatile (\"a\" ++\n" ++
        "            \"b\");\n" ++
        "    asm (x);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm operand after a commented colon takes the operand indent" {
    const source = "fn f() void {\n" ++
        "    asm volatile (\"\"\n" ++
        "        : // c\n" ++
        "        [a] \"=r\" (b),\n" ++
        "        : // d\n" ++
        "        [c] \"r\" (d),\n" ++
        "          [e] \"r\" (f),\n" ++
        "    );\n" ++
        "    asm volatile (\"\"\n" ++
        "        :\n" ++
        "        // c\n" ++
        "        [a] \"=r\" (b),\n" ++
        "        :\n" ++
        "        // d\n" ++
        "        [c] \"r\" (d),\n" ++
        "        // e\n" ++
        "        : .{ .memory = true });\n" ++
        "    asm volatile (\n" ++
        "        \\\\ nop\n" ++
        "\n" ++
        "        : [a] \"=r\" (b)\n" ++
        "\n" ++
        "        :\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    asm volatile (\"\"\n" ++
        "        : // c\n" ++
        "          [a] \"=r\" (b),\n" ++
        "        : // d\n" ++
        "          [c] \"r\" (d),\n" ++
        "          [e] \"r\" (f),\n" ++
        "    );\n" ++
        "    asm volatile (\"\"\n" ++
        "        :\n" ++
        "        // c\n" ++
        "          [a] \"=r\" (b),\n" ++
        "        :\n" ++
        "        // d\n" ++
        "          [c] \"r\" (d),\n" ++
        "          // e\n" ++
        "        : .{ .memory = true });\n" ++
        "    asm volatile (\n" ++
        "        \\\\ nop\n" ++
        "        : [a] \"=r\" (b),\n" ++
        "        :\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment before a multiline string in a switch branch takes the branch indent" {
    const source = "fn f() void {\n" ++
        "    const x = switch (a) {\n" ++
        "        .b => if (c)\n" ++
        "            // d\n" ++
        "            \\\\ e\n" ++
        "        else\n" ++
        "            \\\\ f\n" ++
        "        ,\n" ++
        "        .g => if (c)\n" ++
        "            \\\\ h\n" ++
        "        else\n" ++
        "            \\\\ i\n" ++
        "        ,\n" ++
        "        else => \"\",\n" ++
        "    };\n" ++
        "    const y = .{\n" ++
        "        .a =\n" ++
        "        // c\n" ++
        "        \\\\ e\n" ++
        "        ,\n" ++
        "        .b = if (c)\n" ++
        "            \\\\ e\n" ++
        "        else\n" ++
        "            \\\\ f\n" ++
        "        ,\n" ++
        "    };\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const x = switch (a) {\n" ++
        "        .b => if (c)\n" ++
        "            // d\n" ++
        "            \\\\ e\n" ++
        "        else\n" ++
        "            \\\\ f\n" ++
        "        ,\n" ++
        "        .g => if (c)\n" ++
        "            \\\\ h\n" ++
        "        else\n" ++
        "            \\\\ i\n" ++
        "        ,\n" ++
        "        else => \"\",\n" ++
        "    };\n" ++
        "    const y = .{\n" ++
        "        .a =\n" ++
        "        // c\n" ++
        "        \\\\ e\n" ++
        "        ,\n" ++
        "        .b = if (c)\n" ++
        "            \\\\ e\n" ++
        "        else\n" ++
        "            \\\\ f\n" ++
        "        ,\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm expression agrees with zig fmt in every context" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var compared: u32 = 0;

    for (asm_contexts) |context| {
        for (asm_shapes) |shape| {
            const source = try std.mem.replaceOwned(u8, gpa, context, "ASM", shape);
            defer gpa.free(source);

            if (try expect_zig_formatted(&held, &out, source)) compared += 1;
        }
    }

    try std.testing.expectEqual(asm_contexts.len * asm_shapes.len, compared);
}

test "a switch case with comments agrees with zig fmt in every context" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var compared: u32 = 0;

    for (case_contexts) |context| {
        for (case_shapes) |shape| {
            const source = try std.mem.replaceOwned(u8, gpa, context, "CASES", shape);
            defer gpa.free(source);

            if (try expect_zig_formatted(&held, &out, source)) compared += 1;
        }
    }

    try std.testing.expectEqual(case_contexts.len * case_shapes.len, compared);
}

test "a space zig fmt removes or adds between two tokens follows zig fmt" {
    const source = "const a = - 1;\n" ++
        "const b = & c;\n" ++
        "const d = ! e;\n" ++
        "const f = g * * h;\n" ++
        "const i: * u8 = j;\n" ++
        "const k: ? u8 = l;\n" ++
        "const m: [* :0]u8 = n;\n" ++
        "const o: [2] [2]u16 = p;\n" ++
        "const E = error {B};\n" ++
        "const S = packed struct (u8) {};\n" ++
        "fn q() void {\n" ++
        "    return ;\n" ++
        "}\n" ++
        "fn r() void {\n" ++
        "    if (s) | t | {}\n" ++
        "}\n" ++
        "fn u() y! void {}\n" ++
        "const v: *addrspace (.generic) u8 = w;\n" ++
        "fn x() void {\n" ++
        "    for (y)|z| {}\n" ++
        "}\n" ++
        "fn aa() void {\n" ++
        "    if (bb) {} else|e| {}\n" ++
        "}\n" ++
        "const cc: *const[16]u8 = dd;\n" ++
        "const ee = if (ff).x else .y;\n";

    const wanted = "const a = -1;\n" ++
        "const b = &c;\n" ++
        "const d = !e;\n" ++
        "const f = g * *h;\n" ++
        "const i: *u8 = j;\n" ++
        "const k: ?u8 = l;\n" ++
        "const m: [*:0]u8 = n;\n" ++
        "const o: [2][2]u16 = p;\n" ++
        "const E = error{B};\n" ++
        "const S = packed struct(u8) {};\n" ++
        "fn q() void {\n" ++
        "    return;\n" ++
        "}\n" ++
        "fn r() void {\n" ++
        "    if (s) |t| {}\n" ++
        "}\n" ++
        "fn u() y!void {}\n" ++
        "const v: *addrspace(.generic) u8 = w;\n" ++
        "fn x() void {\n" ++
        "    for (y) |z| {}\n" ++
        "}\n" ++
        "fn aa() void {\n" ++
        "    if (bb) {} else |e| {}\n" ++
        "}\n" ++
        "const cc: *const [16]u8 = dd;\n" ++
        "const ee = if (ff) .x else .y;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a spacing variant of formatted code agrees with zig fmt" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var compared: u32 = 0;

    for (spacing_sources) |formatted| compared += try spacing_compared(&held, &out, formatted);

    try std.testing.expect(compared >= spacing_sources.len * 16);
}

test "a line break zig fmt removes or moves follows zig fmt" {
    const source = "const a = b.\n" ++
        "    c;\n" ++
        "const d = b\n" ++
        "    + c;\n" ++
        "const e = b\n" ++
        "    orelse return;\n" ++
        "const f = (\n" ++
        "    b\n" ++
        ");\n" ++
        "const g = h(\n" ++
        "    1, // a\n" ++
        "    2 // b\n" ++
        ");\n" ++
        "const i = j[ // c\n" ++
        "    2];\n" ++
        "const k: * // c\n" ++
        "    u8 = l;\n" ++
        "const m =\n" ++
        "\n" ++
        "    \\\\x\n" ++
        "\n" ++
        "    \\\\y\n" ++
        "\n" ++
        ";\n";

    const wanted = "const a = b\n" ++
        "    .c;\n" ++
        "const d = b + c;\n" ++
        "const e = b orelse return;\n" ++
        "const f = (b);\n" ++
        "const g = h(1, // a\n" ++
        "    2 // b\n" ++
        ");\n" ++
        "const i = j[ // c\n" ++
        "    2\n" ++
        "];\n" ++
        "const k: * // c\n" ++
        "u8 = l;\n" ++
        "const m =\n" ++
        "    \\\\x\n" ++
        "    \\\\y\n" ++
        ";\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment between two tokens zig fmt joins keeps the spacing zig fmt gives them" {
    const source = "test {\n" ++
        "    tbl // c\n" ++
        "    [0x70] = 0x23BB;\n" ++
        "    f(. // c\n" ++
        "        {id});\n" ++
        "    const E = error // c\n" ++
        "    {A};\n" ++
        "    x = break // c\n" ++
        "    :z 1;\n" ++
        "    const y = .{ .a = 1, .b = // c\n" ++
        "    2 };\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    tbl // c\n" ++
        "    [0x70] = 0x23BB;\n" ++
        "    f(. // c\n" ++
        "        {id});\n" ++
        "    const E = error // c\n" ++
        "        {A};\n" ++
        "    x = break // c\n" ++
        "        :z 1;\n" ++
        "    const y = .{\n" ++
        "        .a = 1,\n" ++
        "        .b = // c\n" ++
        "        2,\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a brace after a comment keeps the spacing zig fmt gives it" {
    const source = "const E = enum(u8) { a };\n" ++
        "const F = enum { a };\n" ++
        "const G = enum // c\n" ++
        "{ a };\n" ++
        "const H = union(enum) { a: u8 };\n" ++
        "const I = error // c\n" ++
        "{ A, B };\n" ++
        "const J = [_]u8 // c\n" ++
        "{ 1 };\n" ++
        "const K = S // c\n" ++
        "{ .a = 1 };\n" ++
        "const L = struct // c\n" ++
        "{ a: u8 };\n";

    const wanted = "const E = enum(u8) { a };\n" ++
        "const F = enum { a };\n" ++
        "const G = enum // c\n" ++
        "    { a };\n" ++
        "const H = union(enum) { a: u8 };\n" ++
        "const I = error // c\n" ++
        "    { A, B };\n" ++
        "const J = [_]u8 // c\n" ++
        "    {1};\n" ++
        "const K = S // c\n" ++
        "    { .a = 1 };\n" ++
        "const L = struct // c\n" ++
        "    { a: u8 };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an index or a field after a comment stays where zig fmt puts it" {
    const source = "test {\n" ++
        "    tbl // c\n" ++
        "    [0x70] = 1;\n" ++
        "    tbl // c\n" ++
        "    [0x70] += 1;\n" ++
        "    tbl // c\n" ++
        "    .a = 1;\n" ++
        "    tbl // c\n" ++
        "    [0x70].a = 1;\n" ++
        "    x = tbl // c\n" ++
        "    [0x70];\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    tbl // c\n" ++
        "    [0x70] = 1;\n" ++
        "    tbl // c\n" ++
        "    [0x70] += 1;\n" ++
        "    tbl // c\n" ++
        "        .a = 1;\n" ++
        "    tbl // c\n" ++
        "        [0x70].a = 1;\n" ++
        "    x = tbl // c\n" ++
        "        [0x70];\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comma after a comment takes the line zig fmt gives it" {
    const source = "test {\n" ++
        "    f catch // c\n" ++
        "        |e| switch (e) {};\n" ++
        "    f(1 // c\n" ++
        "    , 2);\n" ++
        "    f(1 // c\n" ++
        "    , 2,);\n" ++
        "    const x = .{ 1 // c\n" ++
        "    , 2 };\n" ++
        "    const y = .{ 1, 2 // c\n" ++
        "    , 3, 4 };\n" ++
        "    const z = .{ .a = 1 // c\n" ++
        "    , .b = 2 };\n" ++
        "    switch (x) {\n" ++
        "        1 // c\n" ++
        "        , 2 => {},\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    f catch // c\n" ++
        "        |e|\n" ++
        "        switch (e) {};\n" ++
        "    f(1 // c\n" ++
        "        , 2);\n" ++
        "    f(\n" ++
        "        1 // c\n" ++
        "        ,\n" ++
        "        2,\n" ++
        "    );\n" ++
        "    const x = .{\n" ++
        "        1 // c\n" ++
        "        ,\n" ++
        "        2,\n" ++
        "    };\n" ++
        "    const y = .{\n" ++
        "        1,\n" ++
        "        2 // c\n" ++
        "        ,\n" ++
        "        3,\n" ++
        "        4,\n" ++
        "    };\n" ++
        "    const z = .{\n" ++
        "        .a = 1 // c\n" ++
        "        ,\n" ++
        "        .b = 2,\n" ++
        "    };\n" ++
        "    switch (x) {\n" ++
        "        1 // c\n" ++
        "        ,\n" ++
        "        2,\n" ++
        "        => {},\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comma after a commented parameter or member parts its list" {
    const source = "fn g(a: u8 // c\n" ++
        ", b: u8) void {}\n" ++
        "const E = enum { a // c\n" ++
        ", b };\n" ++
        "const S = struct { a: u8 // c\n" ++
        ", b: u8 };\n";

    const wanted = "fn g(\n" ++
        "    a: u8 // c\n" ++
        "    ,\n" ++
        "    b: u8,\n" ++
        ") void {}\n" ++
        "const E = enum {\n" ++
        "    a // c\n" ++
        "    ,\n" ++
        "    b,\n" ++
        "};\n" ++
        "const S = struct {\n" ++
        "    a: u8 // c\n" ++
        "    ,\n" ++
        "    b: u8,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an array row with a comma after a comment takes the columns zig fmt gives it" {
    const source = "test {\n" ++
        "    const y = .{ 1, 2, 3 // c\n" ++
        "    , 4, 5 };\n" ++
        "    const z = .{\n" ++
        "        1, 2,\n" ++
        "        3, 4,\n" ++
        "        5, 6 // c\n" ++
        "        , 7, 8,\n" ++
        "        9, 10,\n" ++
        "    };\n" ++
        "    const w = .{\n" ++
        "        1, 2,\n" ++
        "        3, 4 // c\n" ++
        "        ,\n" ++
        "        5, 6,\n" ++
        "    };\n" ++
        "    const v = .{ 1 // c\n" ++
        "    , 2, 3 // d\n" ++
        "    , 4 };\n" ++
        "    const u = .{\n" ++
        "        1, 2, // a\n" ++
        "        3, 4 // c\n" ++
        "        , 5,\n" ++
        "    };\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    const y = .{\n" ++
        "        1, 2,\n" ++
        "        3 // c\n" ++
        "        ,\n" ++
        "        4, 5,\n" ++
        "    };\n" ++
        "    const z = .{\n" ++
        "        1, 2,\n" ++
        "        3, 4,\n" ++
        "        5,\n" ++
        "        6 // c\n" ++
        "        ,\n" ++
        "        7, 8,\n" ++
        "        9, 10,\n" ++
        "    };\n" ++
        "    const w = .{\n" ++
        "        1, 2,\n" ++
        "        3,\n" ++
        "        4 // c\n" ++
        "        ,\n" ++
        "        5, 6,\n" ++
        "    };\n" ++
        "    const v = .{\n" ++
        "        1 // c\n" ++
        "        ,\n" ++
        "        2,\n" ++
        "        3 // d\n" ++
        "        ,\n" ++
        "        4,\n" ++
        "    };\n" ++
        "    const u = .{\n" ++
        "        1, 2, // a\n" ++
        "        3,\n" ++
        "        4 // c\n" ++
        "        ,\n" ++
        "        5,\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a header brace takes a line of its own exactly where zig fmt puts it there" {
    const source = "test {\n" ++
        "    ok = while (opt_t // c\n" ++
        "    ) |t| {\n" ++
        "        if (f) break false;\n" ++
        "    } else |_| false;\n" ++
        "    if (a and\n" ++
        "        b) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    for (items, 0..) |item, i| {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    for (aaaa, bbbb) |\n" ++
        "        x,\n" ++
        "        y,\n" ++
        "    | {\n" ++
        "        z();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    ok = while (opt_t // c\n" ++
        "        ) |t| {\n" ++
        "            if (f) break false;\n" ++
        "        } else |_| false;\n" ++
        "    if (a and\n" ++
        "        b)\n" ++
        "    {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    for (items, 0..) |item, i| {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    for (aaaa, bbbb) |\n" ++
        "        x,\n" ++
        "        y,\n" ++
        "    | {\n" ++
        "        z();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a header brace after a parted condition joins or parts as zig fmt does" {
    const source = "test {\n" ++
        "    while (i < n) : (i += 1) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    while (a or\n" ++
        "        b) : (i += 1) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    if (f(\n" ++
        "        a,\n" ++
        "    )) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    while (i < n) : (i += 1) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    while (a or\n" ++
        "        b) : (i += 1)\n" ++
        "    {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    if (f(\n" ++
        "        a,\n" ++
        "    )) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a labeled body or a capture after a parted header places its brace as zig fmt does" {
    const source = "test {\n" ++
        "    if (x) blk: {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    if (a and\n" ++
        "        b) blk: {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    const v = if (a and\n" ++
        "        b) blk: {\n" ++
        "        break :blk 1;\n" ++
        "    } else 2;\n" ++
        "    for (partition_count // c\n" ++
        "    ) |p| {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    if (c) |\n" ++
        "        default_val| {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    if (x) blk: {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    if (a and\n" ++
        "        b)\n" ++
        "    blk: {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    const v = if (a and\n" ++
        "        b)\n" ++
        "    blk: {\n" ++
        "        break :blk 1;\n" ++
        "    } else 2;\n" ++
        "    for (partition_count // c\n" ++
        "    ) |p| {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "    if (c) |default_val| {\n" ++
        "        x();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm operand parted by comments takes the columns zig fmt gives it" {
    const source = "fn f() void {\n" ++
        "    asm volatile (\"trap #0\"\n" ++
        "        : [ret] // c\n" ++
        "          \"={d0}\" (-> u32),\n" ++
        "        : [number] \"{d0}\" (@backingInt // c\n" ++
        "          (number)),\n" ++
        "          [arg1] \"{d1}\" ( // c\n" ++
        "          arg1),\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    asm volatile (\"trap #0\"\n" ++
        "        : [ret] // c\n" ++
        "          \"={d0}\" (-> u32),\n" ++
        "        : [number] \"{d0}\" (@backingInt // c\n" ++
        "          (number)),\n" ++
        "          [arg1] \"{d1}\" ( // c\n" ++
        "          arg1),\n" ++
        "        : .{ .memory = true });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm input or clobber parted by comments takes the columns zig fmt gives it" {
    const source = "fn f() void {\n" ++
        "    asm volatile (\"trap #0\"\n" ++
        "        :\n" ++
        "        : [arg2] \"{d2}\" (@backingInt(SYS // c\n" ++
        "            .sigreturn)),\n" ++
        "          [ // c\n" ++
        "          arg5] \"{r4}\" (arg5),\n" ++
        "          [arg6] \"{r5}\" (f(a, // c\n" ++
        "            b)),\n" ++
        "        : .{\n" ++
        "          . // c\n" ++
        "          memory = true,\n" ++
        "          .xcc = true,\n" ++
        "        });\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    asm volatile (\"trap #0\"\n" ++
        "        :\n" ++
        "        : [arg2] \"{d2}\" (@backingInt(SYS // c\n" ++
        "            .sigreturn)),\n" ++
        "          [ // c\n" ++
        "          arg5] \"{r4}\" (arg5),\n" ++
        "          [arg6] \"{r5}\" (f(a, // c\n" ++
        "            b)),\n" ++
        "        : .{\n" ++
        "          . // c\n" ++
        "          memory = true,\n" ++
        "          .xcc = true,\n" ++
        "        });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm template with commented sections indents as zig fmt indents it" {
    const source = "fn f() void {\n" ++
        "    const y = .{ asm volatile (\n" ++
        "\\\\ nop\n" ++
        "\\\\ nop\n" ++
        "\n" ++
        ": // cout\n" ++
        "[o0] \"=r\" (b0)\n" ++
        ": [i0] \"r\" (v0),\n" ++
        ": // cclobber\n" ++
        ".{ .memory = true }\n" ++
        ") };\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    const y = .{asm volatile (\n" ++
        "        \\\\ nop\n" ++
        "        \\\\ nop\n" ++
        "        : // cout\n" ++
        "          [o0] \"=r\" (b0),\n" ++
        "        : [i0] \"r\" (v0),\n" ++
        "        : // cclobber\n" ++
        "        .{ .memory = true })};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a clobber list after a commented template steps in a full level" {
    const source = "fn f() void {\n" ++
        "    if (a)\n" ++
        "        asm (\"\" // c\n" ++
        "    ::: .{ .memory = true // c\n" ++
        "});\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    if (a)\n" ++
        "        asm (\"\" // c\n" ++
        "            ::: .{\n" ++
        "                .memory = true, // c\n" ++
        "            });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a commented clobber initializer takes the indent zig fmt gives it" {
    const source = "fn f() void {\n" ++
        "    return asm // v\n" ++
        "    volatile (x :\n" ++
        "        // dout\n" ++
        "        :: .{ . // c\n" ++
        "memory // c\n" ++
        "        = true });\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    return asm // v\n" ++
        "    volatile (x :\n" ++
        "        // dout\n" ++
        "        :: .{\n" ++
        "            . // c\n" ++
        "            memory // c\n" ++
        "            = true,\n" ++
        "        });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an asm operand after a commented colon starts at the operand column" {
    const source = "fn f() void {\n" ++
        "    g( // c\n" ++
        "    1, asm // c\n" ++
        "volatile (\n" ++
        "        // p\n" ++
        "            \"\"\n" ++
        "            :\n" ++
        "            // dout\n" ++
        "              [o0] \"=r\" (b0),\n" ++
        "            :\n" ++
        "            : .{ .memory = true }));\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    g( // c\n" ++
        "        1, asm // c\n" ++
        "        volatile (\n" ++
        "        // p\n" ++
        "            \"\"\n" ++
        "            :\n" ++
        "            // dout\n" ++
        "              [o0] \"=r\" (b0),\n" ++
        "            :\n" ++
        "            : .{ .memory = true }));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment after inline in a switch case leaves its items on one line" {
    const source = "fn f(x: E) void {\n" ++
        "    switch (x) {\n" ++
        "        inline // c\n" ++
        "        .c, .d => |c| g(c),\n" ++
        "        inline .a, .b => | // c\n" ++
        "        v| g(v),\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f(x: E) void {\n" ++
        "    switch (x) {\n" ++
        "        inline // c\n" ++
        "        .c, .d => |c| g(c),\n" ++
        "        inline .a, .b => | // c\n" ++
        "        v| g(v),\n" ++
        "        else => {},\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment inside a c pointer type stays where zig fmt puts it" {
    const source = "const A = [*c // c\n" ++
        "]u8;\n" ++
        "test {\n" ++
        "    const p: [*c // c\n" ++
        "]*u32 = undefined;\n" ++
        "    const q: [* // c\n" ++
        "]u8 = undefined;\n" ++
        "    const r: [*c\n" ++
        "]u8 = undefined;\n" ++
        "}\n";

    const wanted = "const A = [*c // c\n" ++
        "    ]u8;\n" ++
        "test {\n" ++
        "    const p: [*c // c\n" ++
        "    ]*u32 = undefined;\n" ++
        "    const q: [* // c\n" ++
        "    ]u8 = undefined;\n" ++
        "    const r: [*c]u8 = undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an own line comment in an array row pads the element after it" {
    const source = "const x = .{\n" ++
        "    1000, 2,\n" ++
        "    3,\n" ++
        "    // c\n" ++
        "    4,\n" ++
        "    5, 6,\n" ++
        "};\n" ++
        "const y = .{\n" ++
        "    1000, 2,\n" ++
        "    3,\n" ++
        "\n" ++
        "    // c\n" ++
        "\n" ++
        "    4, 5,\n" ++
        "    6,\n" ++
        "};\n" ++
        "const z = .{\n" ++
        "    1000, 2, 3,\n" ++
        "    4, // t\n" ++
        "    5, 6,\n" ++
        "    7,\n" ++
        "};\n";

    const wanted = "const x = .{\n" ++
        "    1000, 2,\n" ++
        "    3,\n" ++
        "    // c\n" ++
        "       4,\n" ++
        "    5,    6,\n" ++
        "};\n" ++
        "const y = .{\n" ++
        "    1000, 2,\n" ++
        "    3,\n" ++
        "\n" ++
        "    // c\n" ++
        "\n" ++
        "       4,\n" ++
        "    5,    6,\n" ++
        "};\n" ++
        "const z = .{\n" ++
        "    1000, 2, 3,\n" ++
        "    4, // t\n" ++
        "    5,\n" ++
        "    6,\n" ++
        "    7,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a trailing comma on the line of its closing brace sets one element per line" {
    const source = "const a = .{ 1, 2, \"é\", };\n" ++
        "const b = .{ 1, \"é\", 3, };\n" ++
        "const c = .{ \"é\", 1, 2, };\n" ++
        "const d = .{ 1, 2, .{ 3, }, };\n" ++
        "const e = .{ 1, 2, .{ 3, 4 }, };\n";

    const wanted = "const a = .{\n" ++
        "    1, 2,\n" ++
        "    \"é\",\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    1,\n" ++
        "    \"é\",\n" ++
        "    3,\n" ++
        "};\n" ++
        "const c = .{\n" ++
        "    \"é\",\n" ++
        "    1,\n" ++
        "    2,\n" ++
        "};\n" ++
        "const d = .{\n" ++
        "    1, 2,\n" ++
        "    .{\n" ++
        "        3,\n" ++
        "    },\n" ++
        "};\n" ++
        "const e = .{\n" ++
        "    1,\n" ++
        "    2,\n" ++
        "    .{ 3, 4 },\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a trailing comma array over several lines takes the rows zig fmt gives it" {
    const source = "const f = .{\n" ++
        "    1, 2,\n" ++
        "    3, };\n" ++
        "const g = .{ // c\n" ++
        "    1, 2, };\n" ++
        "const h = .{\n" ++
        "    1, 2, // c\n" ++
        "};\n" ++
        "const i = .{ 1, 2, f(\n" ++
        "    3), };\n" ++
        "const j = .{ 1, 2,\n" ++
        "    3, 4, };\n" ++
        "const k = .{\n" ++
        "    \"é\", 1, 2, };\n";

    const wanted = "const f = .{\n" ++
        "    1, 2,\n" ++
        "    3,\n" ++
        "};\n" ++
        "const g = .{ // c\n" ++
        "    1,\n" ++
        "    2,\n" ++
        "};\n" ++
        "const h = .{\n" ++
        "    1, 2, // c\n" ++
        "};\n" ++
        "const i = .{\n" ++
        "    1,\n" ++
        "    2,\n" ++
        "    f(3),\n" ++
        "};\n" ++
        "const j = .{\n" ++
        "    1, 2,\n" ++
        "    3, 4,\n" ++
        "};\n" ++
        "const k = .{\n" ++
        "    \"é\",\n" ++
        "    1,\n" ++
        "    2,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a field whose value starts below its equals sign ends its line at its comma" {
    const source = "const T = enum(u8) { a =\n" ++
        "1, b, _ };\n" ++
        "const S = struct { a: u8 =\n" ++
        "    1, b: u8 = 2 };\n" ++
        "const U = union(enum) { a: u8, b: u16 align(2) =\n" ++
        "    3, c };\n" ++
        "const V = struct { a: u8 =\n" ++
        "\n" ++
        "1, b: u8 };\n" ++
        "const W = struct { a: u8, b: u8 =\n" ++
        "1 };\n";

    const wanted = "const T = enum(u8) { a =\n" ++
        "    1,\n" ++
        "    b, _ };\n" ++
        "const S = struct { a: u8 =\n" ++
        "    1,\n" ++
        "    b: u8 = 2 };\n" ++
        "const U = union(enum) { a: u8, b: u16 align(2) =\n" ++
        "    3,\n" ++
        "    c };\n" ++
        "const V = struct { a: u8 =\n" ++
        "    1,\n" ++
        "    b: u8 };\n" ++
        "const W = struct { a: u8, b: u8 =\n" ++
        "    1 };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a continue expression keeps the line break after its assignment operator" {
    const source = "fn f() void {\n" ++
        "    b -=\n" ++
        "        1;\n" ++
        "    while (b > 0) : (b -=\n" ++
        "        1) {}\n" ++
        "    while (b > 0) : (b -=\n" ++
        "        1) g();\n" ++
        "    while (b > 0) : (b =\n" ++
        "        1) {}\n" ++
        "    while (b > 0) : (g(\n" ++
        "        1)) {}\n" ++
        "    for (a) |c| g(c -\n" ++
        "        1);\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    b -=\n" ++
        "        1;\n" ++
        "    while (b > 0) : (b -=\n" ++
        "        1)\n" ++
        "    {}\n" ++
        "    while (b > 0) : (b -=\n" ++
        "        1) g();\n" ++
        "    while (b > 0) : (b =\n" ++
        "        1)\n" ++
        "    {}\n" ++
        "    while (b > 0) : (g(1)) {}\n" ++
        "    for (a) |c| g(c -\n" ++
        "        1);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a label colon or a sentinel colon keeps its spacing across a comment" {
    const source = "test {\n" ++
        "    const a = b[0..env_len: // c\n" ++
        "    {\n" ++
        "        break :env_len 1;\n" ++
        "    }];\n" ++
        "    const x = blk: // c\n" ++
        "    {\n" ++
        "        break :blk 1;\n" ++
        "    };\n" ++
        "    outer: // c\n" ++
        "    while (true) {}\n" ++
        "    const s = b[0..n : // c\n" ++
        "    0];\n" ++
        "    const t = b[0.. // c\n" ++
        "    n :0];\n" ++
        "}\n";

    const wanted = "test {\n" ++
        "    const a = b[0..env_len: // c\n" ++
        "        {\n" ++
        "            break :env_len 1;\n" ++
        "        }];\n" ++
        "    const x = blk: // c\n" ++
        "        {\n" ++
        "            break :blk 1;\n" ++
        "        };\n" ++
        "    outer: // c\n" ++
        "    while (true) {}\n" ++
        "    const s = b[0..n : // c\n" ++
        "        0];\n" ++
        "    const t = b[0.. // c\n" ++
        "        n :0];\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment after a token of formatted code agrees with zig fmt" {
    try variants_expected(.commented, 1600);
}

test "a line break between two tokens of formatted code agrees with zig fmt" {
    try variants_expected(.broken, 1400);
}

test "two lines of formatted code joined into one agree with zig fmt" {
    try variants_expected(.joined, 160);
}

test "a trailing multiline string in a container or switch does not gain a comma" {
    const struct_source = "const S = struct {\n" ++
        "    x: u8,\n" ++
        "    y: []const u8 =\n" ++
        "        \\\\abc\n" ++
        "};\n";

    const switch_source = "fn f(x: u8) []const u8 {\n" ++
        "    return switch (x) {\n" ++
        "        else =>\n" ++
        "        \\\\def\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = struct_source, .wanted = struct_source });
    try expect_formatted(&.{ .source = switch_source, .wanted = switch_source });
}

test "a multi-line container with declarations adds a trailing comma to its last field" {
    const source = "const S = struct {\n" ++
        "    const x = 1;\n" ++
        "    a: u8,\n" ++
        "    b: u8\n" ++
        "};\n" ++
        "const F = enum(u8) {\n" ++
        "    pub const y = 2;\n" ++
        "    a,\n" ++
        "    _\n" ++
        "};\n" ++
        "const U = union(enum) {\n" ++
        "    const z = 3;\n" ++
        "    a: u8,\n" ++
        "    b: u8\n" ++
        "};\n" ++
        "const V = struct {\n" ++
        "    a: u8,\n" ++
        "    b: u8,\n" ++
        "    const x = 1;\n" ++
        "};\n" ++
        "const W = struct {\n" ++
        "    const x = 1;\n" ++
        "    a: u8,\n" ++
        "    y: []const u8 =\n" ++
        "        \\\\abc\n" ++
        "};\n";

    const wanted = "const S = struct {\n" ++
        "    const x = 1;\n" ++
        "    a: u8,\n" ++
        "    b: u8,\n" ++
        "};\n" ++
        "const F = enum(u8) {\n" ++
        "    pub const y = 2;\n" ++
        "    a,\n" ++
        "    _,\n" ++
        "};\n" ++
        "const U = union(enum) {\n" ++
        "    const z = 3;\n" ++
        "    a: u8,\n" ++
        "    b: u8,\n" ++
        "};\n" ++
        "const V = struct {\n" ++
        "    a: u8,\n" ++
        "    b: u8,\n" ++
        "    const x = 1;\n" ++
        "};\n" ++
        "const W = struct {\n" ++
        "    const x = 1;\n" ++
        "    a: u8,\n" ++
        "    y: []const u8 =\n" ++
        "        \\\\abc\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a blank line after a doc comment drops before its item and stays before a plain comment" {
    const source = "//! top 1\n\n" ++
        "//! top 2\n\n" ++
        "/// doc const\n\n" ++
        "const a = 1;\n\n" ++
        "/// doc fn\n\n" ++
        "fn f(\n" ++
        "    /// doc param\n\n" ++
        "    x: u8,\n" ++
        ") void {\n" ++
        "    _ = x;\n" ++
        "}\n\n" ++
        "const S = struct {\n" ++
        "    /// doc field\n\n" ++
        "    a: u8,\n\n" ++
        "    /// doc before plain\n\n" ++
        "    // plain\n" ++
        "    b: u8,\n" ++
        "};\n\n" ++
        "const E = enum {\n" ++
        "    /// doc enum\n\n" ++
        "    first,\n" ++
        "};\n\n" ++
        "//// four slashes\n\n" ++
        "const b = 2;\n";

    const wanted = "//! top 1\n" ++
        "//! top 2\n\n" ++
        "/// doc const\n" ++
        "const a = 1;\n\n" ++
        "/// doc fn\n" ++
        "fn f(\n" ++
        "    /// doc param\n" ++
        "    x: u8,\n" ++
        ") void {\n" ++
        "    _ = x;\n" ++
        "}\n\n" ++
        "const S = struct {\n" ++
        "    /// doc field\n" ++
        "    a: u8,\n\n" ++
        "    /// doc before plain\n\n" ++
        "    // plain\n" ++
        "    b: u8,\n" ++
        "};\n\n" ++
        "const E = enum {\n" ++
        "    /// doc enum\n" ++
        "    first,\n" ++
        "};\n\n" ++
        "//// four slashes\n\n" ++
        "const b = 2;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a multi-line array index or array length expands its brackets and indents its block" {
    const source = "fn f(a: []u8, x: u8) void {\n" ++
        "    a[switch (x) { else => 0, }] = 0;\n" ++
        "}\n" ++
        "const S = struct {\n" ++
        "    w: [len: { var len: usize = 0; break :len len; }]u8,\n" ++
        "};\n" ++
        "const T = struct {\n" ++
        "    w: [len: { var len: usize = 0; break :len len; }:0]u8,\n" ++
        "};\n";

    const wanted = "fn f(a: []u8, x: u8) void {\n" ++
        "    a[\n" ++
        "        switch (x) {\n" ++
        "            else => 0,\n" ++
        "        }\n" ++
        "    ] = 0;\n" ++
        "}\n" ++
        "const S = struct {\n" ++
        "    w: [\n" ++
        "        len: {\n" ++
        "            var len: usize = 0;\n" ++
        "            break :len len;\n" ++
        "        }\n" ++
        "    ]u8,\n" ++
        "};\n" ++
        "const T = struct {\n" ++
        "    w: [\n" ++
        "        len: {\n" ++
        "            var len: usize = 0;\n" ++
        "            break :len len;\n" ++
        "        }\n" ++
        "        :\n" ++
        "        0\n" ++
        "    ]u8,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "asm colons after an empty section space their operands and clobbers" {
    const source = "fn f(y: u8) void {\n" ++
        "    asm volatile (\"\" ::[x] \"r\" (y));\n" ++
        "    asm volatile (\"\" ::: \"memory\");\n" ++
        "    asm volatile (\"\" : : : \"memory\");\n" ++
        "    asm volatile (\"\":::\"memory\");\n" ++
        "    const o = asm volatile (\"\"\n" ++
        "        : [o] \"=r\" (-> u8) ::.{ .memory = true }\n" ++
        "    );\n" ++
        "    _ = o;\n" ++
        "}\n";

    const wanted = "fn f(y: u8) void {\n" ++
        "    asm volatile (\"\"\n" ++
        "        :\n" ++
        "        : [x] \"r\" (y),\n" ++
        "    );\n" ++
        "    asm volatile (\"\" ::: \"memory\");\n" ++
        "    asm volatile (\"\" ::: \"memory\");\n" ++
        "    asm volatile (\"\" ::: \"memory\");\n" ++
        "    const o = asm volatile (\"\"\n" ++
        "        : [o] \"=r\" (-> u8),\n" ++
        "        :\n" ++
        "        : .{ .memory = true });\n" ++
        "    _ = o;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a jump label spaces bang and question and a switch suffix stays tight" {
    const source = "fn f(a: bool, s: u8) void {\n" ++
        "    _ = blk: {\n" ++
        "        break :blk!a;\n" ++
        "    };\n" ++
        "    _ = sw: switch (s) {\n" ++
        "        0 => continue :sw!a,\n" ++
        "        else => 0,\n" ++
        "    };\n" ++
        "    _ = blk: {\n" ++
        "        break :blk?u8;\n" ++
        "    };\n" ++
        "    _ = switch (s) {\n" ++
        "        else => g,\n" ++
        "    } (1);\n" ++
        "    _ = switch (s) {\n" ++
        "        else => arr,\n" ++
        "    } [0];\n" ++
        "}\n";

    const wanted = "fn f(a: bool, s: u8) void {\n" ++
        "    _ = blk: {\n" ++
        "        break :blk !a;\n" ++
        "    };\n" ++
        "    _ = sw: switch (s) {\n" ++
        "        0 => continue :sw !a,\n" ++
        "        else => 0,\n" ++
        "    };\n" ++
        "    _ = blk: {\n" ++
        "        break :blk ?u8;\n" ++
        "    };\n" ++
        "    _ = switch (s) {\n" ++
        "        else => g,\n" ++
        "    }(1);\n" ++
        "    _ = switch (s) {\n" ++
        "        else => arr,\n" ++
        "    }[0];\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a then block after a reset line stays on its header line" {
    const source = "fn f(a: bool, b: bool, c: bool) void {\n" ++
        "    if (a or\n" ++
        "        b)\n" ++
        "    {} else if (c) {\n" ++
        "        g();\n" ++
        "    }\n" ++
        "}\n" ++
        "fn h(a: u8, b: u8, r: bool) void {\n" ++
        "    g(.{ a +\n" ++
        "        b, if (r) {} else 1, });\n" ++
        "}\n";

    const wanted = "fn f(a: bool, b: bool, c: bool) void {\n" ++
        "    if (a or\n" ++
        "        b)\n" ++
        "    {} else if (c) {\n" ++
        "        g();\n" ++
        "    }\n" ++
        "}\n" ++
        "fn h(a: u8, b: u8, r: bool) void {\n" ++
        "    g(.{\n" ++
        "        a +\n" ++
        "            b,\n" ++
        "        if (r) {} else 1,\n" ++
        "    });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "array rows align around multi-line elements like zig fmt" {
    const source = "const a = .{\n" ++
        "    \"-mcpu\", b,\n" ++
        "    \"--cache-dir\", c\n" ++
        "        .d, //\n" ++
        "    \"--x\", e,\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    window_num, core.frame.rate, core\n" ++
        "        .rate, num_spawned,\n" ++
        "    window_count, @tagName(v), @tagName(app\n" ++
        "        .m), // c\n" ++
        "    a,\n" ++
        "};\n";

    const wanted = "const a = .{\n" ++
        "    \"-mcpu\",       b,\n" ++
        "    \"--cache-dir\",\n" ++
        "    c\n" ++
        "        .d, //\n" ++
        "    \"--x\",\n" ++
        "    e,\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    window_num,  core.frame.rate,\n" ++
        "    core\n" ++
        "        .rate,\n" ++
        "    num_spawned, window_count,\n" ++
        "    @tagName(v),\n" ++
        "    @tagName(app\n" ++
        "        .m), // c\n" ++
        "    a,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment before a semicolon or comma indents in space mode" {
    const source = "fn f(x: u8, y: u8) void {\n" ++
        "    const s = 1\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    s = x +\n" ++
        "        y\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    const t = g(1)\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    const a = .{\n" ++
        "        1,\n" ++
        "        x.y\n" ++
        "        // c\n" ++
        "    };\n" ++
        "    const b = .{\n" ++
        "        1,\n" ++
        "        x +\n" ++
        "            y\n" ++
        "        // c\n" ++
        "    };\n" ++
        "    _ = s;\n" ++
        "    _ = t;\n" ++
        "    _ = a;\n" ++
        "    _ = b;\n" ++
        "}\n";

    const wanted = "fn f(x: u8, y: u8) void {\n" ++
        "    const s = 1\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    s = x +\n" ++
        "        y\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    const t = g(1)\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    const a = .{\n" ++
        "        1,\n" ++
        "        x.y,\n" ++
        "        // c\n" ++
        "    };\n" ++
        "    const b = .{\n" ++
        "        1,\n" ++
        "        x +\n" ++
        "            y,\n" ++
        "        // c\n" ++
        "    };\n" ++
        "    _ = s;\n" ++
        "    _ = t;\n" ++
        "    _ = a;\n" ++
        "    _ = b;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a blank line before a lone semicolon does not repeat after it" {
    const source = "fn f() void {\n" ++
        "    g()\n" ++
        "    // c\n\n" ++
        "    ;\n" ++
        "    h();\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a semicolon after a nested multiline string keeps its outer indent" {
    const source = "fn f(v: bool) void {\n" ++
        "    const s1 =\n" ++
        "        a ++\n" ++
        "        \\\\b\n" ++
        "    ;\n" ++
        "    const s2 =\n" ++
        "        if (v) 1 else\n" ++
        "        \\\\b\n" ++
        "    ;\n" ++
        "    const s3 =\n" ++
        "        \\\\a\n" ++
        "    ;\n" ++
        "    const s4 =\n" ++
        "        a ++\n" ++
        "        \\\\b\n" ++
        "        // c\n" ++
        "    ;\n" ++
        "    const S = struct {\n" ++
        "        x: []const u8 =\n" ++
        "            a ++\n" ++
        "            \\\\b\n" ++
        "        ,\n" ++
        "    };\n" ++
        "    _ = s1;\n" ++
        "    _ = s2;\n" ++
        "    _ = s3;\n" ++
        "    _ = s4;\n" ++
        "    _ = S;\n" ++
        "}\n";

    const wanted = "fn f(v: bool) void {\n" ++
        "    const s1 =\n" ++
        "        a ++\n" ++
        "        \\\\b\n" ++
        "        ;\n" ++
        "    const s2 =\n" ++
        "        if (v) 1 else\n" ++
        "            \\\\b\n" ++
        "        ;\n" ++
        "    const s3 =\n" ++
        "        \\\\a\n" ++
        "    ;\n" ++
        "    const s4 =\n" ++
        "        a ++\n" ++
        "        \\\\b\n" ++
        "        // c\n" ++
        "        ;\n" ++
        "    const S = struct {\n" ++
        "        x: []const u8 =\n" ++
        "            a ++\n" ++
        "            \\\\b\n" ++
        "        ,\n" ++
        "    };\n" ++
        "    _ = s1;\n" ++
        "    _ = s2;\n" ++
        "    _ = s3;\n" ++
        "    _ = s4;\n" ++
        "    _ = S;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a field access on a number literal keeps a separating space" {
    const source = "const x: f32 = 0xF .A;\n" ++
        "const a = 1 .foo;\n" ++
        "const b = 1.5 .foo;\n" ++
        "const c = 1.5.foo;\n" ++
        "const d = 1\n" ++
        ".foo;\n" ++
        "const e = 1 .?;\n" ++
        "const g = 1 .*;\n";

    const wanted = "const x: f32 = 0xF .A;\n" ++
        "const a = 1 .foo;\n" ++
        "const b = 1.5 .foo;\n" ++
        "const c = 1.5 .foo;\n" ++
        "const d = 1\n" ++
        "    .foo;\n" ++
        "const e = 1.?;\n" ++
        "const g = 1.*;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "blank lines before doc comments drop at opening edges and between parameters" {
    const source = "const E = enum {\n\n" ++
        "    /// doc\n" ++
        "    a,\n\n" ++
        "    /// doc b\n" ++
        "    b,\n" ++
        "};\n" ++
        "const S = struct {\n\n" ++
        "    //! mod\n\n" ++
        "    /// doc\n" ++
        "    a: u8,\n" ++
        "};\n" ++
        "const T = struct {\n\n" ++
        "    //// plain\n" ++
        "    a: u8,\n" ++
        "};\n" ++
        "const Err = error{\n\n" ++
        "    /// doc\n" ++
        "    A,\n\n" ++
        "    /// doc b\n" ++
        "    B,\n" ++
        "};\n" ++
        "fn f(\n\n" ++
        "    /// doc a\n" ++
        "    a: u8,\n\n" ++
        "    /// doc b\n" ++
        "    b: u8,\n" ++
        "    // plain\n\n" ++
        "    /// doc c\n" ++
        "    c: u8,\n" ++
        ") void {}\n";

    const wanted = "const E = enum {\n" ++
        "    /// doc\n" ++
        "    a,\n\n" ++
        "    /// doc b\n" ++
        "    b,\n" ++
        "};\n" ++
        "const S = struct {\n" ++
        "    //! mod\n\n" ++
        "    /// doc\n" ++
        "    a: u8,\n" ++
        "};\n" ++
        "const T = struct {\n\n" ++
        "    //// plain\n" ++
        "    a: u8,\n" ++
        "};\n" ++
        "const Err = error{\n" ++
        "    /// doc\n" ++
        "    A,\n\n" ++
        "    /// doc b\n" ++
        "    B,\n" ++
        "};\n" ++
        "fn f(\n" ++
        "    /// doc a\n" ++
        "    a: u8,\n" ++
        "    /// doc b\n" ++
        "    b: u8,\n" ++
        "    // plain\n\n" ++
        "    /// doc c\n" ++
        "    c: u8,\n" ++
        ") void {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a one-member container body after a comment keeps inner spaces" {
    const source = "const E = enum // c\n" ++
        "(u32) { a };\n" ++
        "const F = enum // c\n" ++
        "(u32) { _ };\n" ++
        "const U = union // c\n" ++
        "(enum) { a: u8 };\n" ++
        "const G = enum // c\n" ++
        "{ a };\n" ++
        "const S = struct // c\n" ++
        "{ a: u8 };\n";

    const wanted = "const E = enum // c\n" ++
        "    (u32) { a };\n" ++
        "const F = enum // c\n" ++
        "    (u32) { _ };\n" ++
        "const U = union // c\n" ++
        "    (enum) { a: u8 };\n" ++
        "const G = enum // c\n" ++
        "    { a };\n" ++
        "const S = struct // c\n" ++
        "    { a: u8 };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a labeled block after a broken header moves down even when commented" {
    const source = "fn f(a: bool, b: bool) void {\n" ++
        "    if (a or\n" ++
        "        b) blk // c\n" ++
        "    : {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    if (a or\n" ++
        "        b) blk: // c\n" ++
        "    {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "fn f(a: bool, b: bool) void {\n" ++
        "    if (a or\n" ++
        "        b)\n" ++
        "    blk // c\n" ++
        "    : {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "    if (a or\n" ++
        "        b)\n" ++
        "    blk: // c\n" ++
        "    {\n" ++
        "        break :blk;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a lone carriage return is not counted as a line break" {
    const joined = "fn f() void {\n" ++
        "    a();\n" ++
        "    b();\n" ++
        "}\n";

    const blanked = "fn f() void {\n" ++
        "    a();\n\n" ++
        "    b();\n" ++
        "}\n";

    const joined_sources = [_][]const u8{
        "fn f() void {\n    a();\r\r\n    b();\n}\n",
        "fn f() void {\n    a();\n\r    b();\n}\n",
        "fn f() void {\n    a();\r\n\r    b();\n}\n",
        "fn f() void {\n    a();\r \r\n    b();\n}\n",
    };

    for (joined_sources) |source| {
        try expect_formatted(&.{ .source = source, .wanted = joined });
    }

    const blanked_sources = [_][]const u8{
        "fn f() void {\n    a();\r\n\r\n    b();\n}\n",
        "fn f() void {\n    a();\n\r\n    b();\n}\n",
    };

    for (blanked_sources) |source| {
        try expect_formatted(&.{ .source = source, .wanted = blanked });
    }
}

test "a comment between dot and question keeps the following index as an index" {
    const source = "fn f(x: ?[]u8, i: usize) u8 {\n" ++
        "    x. // c\n" ++
        "    ?[0] = 1;\n" ++
        "    x. // c\n" ++
        "    ?[0] += 1;\n" ++
        "    return if (true) x. // c\n" ++
        "    ?[i] else 0;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an own-line comment after const or var stays on its own line" {
    const source = "const\n" ++
        "// c\n" ++
        "x = 1;\n" ++
        "var\n" ++
        "// c\n" ++
        "y: u8 = 1;\n" ++
        "pub const\n" ++
        "// c\n" ++
        "z = 1;\n" ++
        "const S = struct {\n" ++
        "    a: []const\n" ++
        "    // c\n" ++
        "    u8,\n" ++
        "    b: *const\n" ++
        "    // c\n" ++
        "    u8,\n" ++
        "    c: ?[]const\n" ++
        "    // c\n" ++
        "    u8,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "comments before an assignment and binary operator do not panic" {
    const source = "fn f(x: *u8) void {\n" ++
        "    x.* // c\n" ++
        "    = 1 // c\n" ++
        "    + 1;\n" ++
        "    x.* // c\n" ++
        "    += 1 // c\n" ++
        "    + 1;\n" ++
        "    x.*\n" ++
        "    // c\n" ++
        "    = 1 // d\n" ++
        "    + 1;\n" ++
        "    x.*\n" ++
        "    // c\n" ++
        "    = 1\n" ++
        "    // d\n" ++
        "    + 1;\n" ++
        "}\n";

    const wanted = "fn f(x: *u8) void {\n" ++
        "    x.* // c\n" ++
        "    = 1 // c\n" ++
        "        + 1;\n" ++
        "    x.* // c\n" ++
        "    += 1 // c\n" ++
        "        + 1;\n" ++
        "    x.*\n" ++
        "    // c\n" ++
        "    = 1 // d\n" ++
        "        + 1;\n" ++
        "    x.*\n" ++
        "    // c\n" ++
        "    = 1\n" ++
        "        // d\n" ++
        "        + 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a switch arrow moved onto its own line keeps the switch prong indent" {
    const source = "fn f(n: u8) !void {\n" ++
        "    const t = switch (n // d\n" ++
        "    ) {\n" ++
        "        0, // c\n" ++
        "        1 => true,\n" ++
        "        else => false,\n" ++
        "    };\n" ++
        "    try h\n" ++
        "        . // c\n" ++
        "        g(switch (n) {\n" ++
        "        .a, // c\n" ++
        "        .b => 1,\n" ++
        "        else => 2,\n" ++
        "    });\n" ++
        "    _ = t;\n" ++
        "}\n";

    const wanted = "fn f(n: u8) !void {\n" ++
        "    const t = switch (n // d\n" ++
        "        ) {\n" ++
        "            0, // c\n" ++
        "            1,\n" ++
        "            => true,\n" ++
        "            else => false,\n" ++
        "        };\n" ++
        "    try h\n" ++
        "        . // c\n" ++
        "        g(switch (n) {\n" ++
        "        .a, // c\n" ++
        "        .b,\n" ++
        "        => 1,\n" ++
        "        else => 2,\n" ++
        "    });\n" ++
        "    _ = t;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an upgraded enumFromInt does not add an extra paren indent scope" {
    const gpa = std.testing.allocator;
    const source = "fn f(a: u8) E {\n" ++
        "    return @enumFromInt // c\n" ++
        "    (a);\n" ++
        "}\n" ++
        "fn g(a: u8) E {\n" ++
        "    return @enumFromInt // c\n" ++
        "    (@enumFromInt // d\n" ++
        "    (a));\n" ++
        "}\n" ++
        "const arr = .{\n" ++
        "    @enumFromInt(1), 2,\n" ++
        "    3, 4,\n" ++
        "};\n";

    const wanted = "fn f(a: u8) E {\n" ++
        "    return @fromBackingInt(@intCast // c\n" ++
        "    (a));\n" ++
        "}\n" ++
        "fn g(a: u8) E {\n" ++
        "    return @fromBackingInt(@intCast // c\n" ++
        "    (@fromBackingInt(@intCast // d\n" ++
        "        (a))));\n" ++
        "}\n" ++
        "const arr = .{\n" ++
        "    @fromBackingInt(@intCast(1)), 2,\n" ++
        "    3,                            4,\n" ++
        "};\n";

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);
    try std.testing.expectEqualStrings(wanted, out.const_slice());

    const reference = try zig_formatted(gpa, source);
    defer gpa.free(reference);

    try std.testing.expectEqualStrings(reference, out.const_slice());
}

test "a destructure target field access indents its comma and following comment" {
    const source = "fn f() void {\n" ++
        "    s.a,\n" ++
        "    // d\n" ++
        "    s.b = .{ 1, 2 };\n" ++
        "    var x: a.B,\n" ++
        "    // d\n" ++
        "    const y = .{ 1, 2 };\n" ++
        "    s.a // c\n" ++
        "    , s.b = .{ 1, 2 };\n" ++
        "    const c: s.T // c\n" ++
        "    , const d = .{ 1, 2 };\n" ++
        "    const link_: ?apprt // c303\n" ++
        "        .action.MouseOverLink // c304\n" ++
        "    , const preview: bool = .{ null, false };\n" ++
        "    a // c\n" ++
        "    , b = .{ 1, 2 };\n" ++
        "    _ = .{ x, y, c, d, link_, preview };\n" ++
        "}\n";

    const wanted = "fn f() void {\n" ++
        "    s.a,\n" ++
        "        // d\n" ++
        "    s.b = .{ 1, 2 };\n" ++
        "    var x: a.B,\n" ++
        "        // d\n" ++
        "    const y = .{ 1, 2 };\n" ++
        "    s.a // c\n" ++
        "        , s.b = .{ 1, 2 };\n" ++
        "    const c: s.T // c\n" ++
        "        , const d = .{ 1, 2 };\n" ++
        "    const link_: ?apprt // c303\n" ++
        "        .action.MouseOverLink // c304\n" ++
        "        , const preview: bool = .{ null, false };\n" ++
        "    a // c\n" ++
        "    , b = .{ 1, 2 };\n" ++
        "    _ = .{ x, y, c, d, link_, preview };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a lone comma or comment after anytype or varargs uses outer comma space mode" {
    const source = "const S = struct {\n" ++
        "    u: struct {\n" ++
        "        fn f(s: anytype // c\n" ++
        "        , t: u8) void {}\n" ++
        "        extern fn g(a: u8, ... // c\n" ++
        "        ,) callconv(.c) void;\n" ++
        "        fn h(s: anytype\n" ++
        "        // c\n" ++
        "        , t: u8) void {}\n" ++
        "        fn k(s: u8 // c\n" ++
        "        , t: u8) void {}\n" ++
        "    },\n" ++
        "};\n" ++
        "const T = struct {\n" ++
        "    fn f(s: anytype // c\n" ++
        "    , t: u8) void {}\n" ++
        "};\n";

    const wanted = "const S = struct {\n" ++
        "    u: struct {\n" ++
        "        fn f(\n" ++
        "            s: anytype // c\n" ++
        "    ,\n" ++
        "            t: u8,\n" ++
        "        ) void {}\n" ++
        "        extern fn g(\n" ++
        "            a: u8,\n" ++
        "            ... // c\n" ++
        "    ,\n" ++
        "        ) callconv(.c) void;\n" ++
        "        fn h(\n" ++
        "            s: anytype\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "            t: u8,\n" ++
        "        ) void {}\n" ++
        "        fn k(\n" ++
        "            s: u8 // c\n" ++
        "            ,\n" ++
        "            t: u8,\n" ++
        "        ) void {}\n" ++
        "    },\n" ++
        "};\n" ++
        "const T = struct {\n" ++
        "    fn f(\n" ++
        "        s: anytype // c\n" ++
        "        ,\n" ++
        "        t: u8,\n" ++
        "    ) void {}\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment after a non-final aligned array element with binop or field access indents deeper" {
    const source = "const a = .{\n" ++
        "    a ++ b, c ++ d,\n" ++
        "    f ++ g,\n" ++
        "    // h\n" ++
        "    i,\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    a.b, c.d,\n" ++
        "    f.g,\n" ++
        "    // h\n" ++
        "    i,\n" ++
        "};\n" ++
        "const c = .{\n" ++
        "    a ++ b, c ++ d,\n" ++
        "    // h\n" ++
        "    f ++ g, i,\n" ++
        "};\n" ++
        "const d = .{\n" ++
        "    a ++ b,\n" ++
        "    // h\n" ++
        "    c ++ d,\n" ++
        "};\n" ++
        "const e = .{\n" ++
        "    a.b(), c.d(),\n" ++
        "    f.g(),\n" ++
        "    // h\n" ++
        "    i,\n" ++
        "};\n" ++
        "const g = .{\n" ++
        "    aaaaaa ++ b, c ++ d,\n" ++
        "    f ++ g,\n" ++
        "    // h\n" ++
        "    i,\n" ++
        "};\n";

    const wanted = "const a = .{\n" ++
        "    a ++ b, c ++ d,\n" ++
        "    f ++ g,\n" ++
        "        // h\n" ++
        "    i,\n" ++
        "};\n" ++
        "const b = .{\n" ++
        "    a.b, c.d,\n" ++
        "    f.g,\n" ++
        "        // h\n" ++
        "    i,\n" ++
        "};\n" ++
        "const c = .{\n" ++
        "    a ++ b, c ++ d,\n" ++
        "    // h\n" ++
        "    f ++ g, i,\n" ++
        "};\n" ++
        "const d = .{\n" ++
        "    a ++ b,\n" ++
        "    // h\n" ++
        "    c ++ d,\n" ++
        "};\n" ++
        "const e = .{\n" ++
        "    a.b(), c.d(),\n" ++
        "    f.g(),\n" ++
        "    // h\n" ++
        "    i,\n" ++
        "};\n" ++
        "const g = .{\n" ++
        "    aaaaaa ++ b, c ++ d,\n" ++
        "    f ++ g,\n" ++
        "        // h\n" ++
        "         i,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a trailing declaration with a braced return type does not gain a comma" {
    const gpa = std.testing.allocator;

    const unchanged = "const A = struct {\n" ++
        "    a: u8,\n" ++
        "    pub fn f() error{OutOfMemory}!void {}\n" ++
        "};\n" ++
        "const B = struct {\n" ++
        "    a: u8,\n" ++
        "    fn g() struct {\n" ++
        "        x: u8,\n" ++
        "    } {\n" ++
        "        return .{ .x = 1 };\n" ++
        "    }\n" ++
        "};\n" ++
        "const C = union(enum) {\n" ++
        "    a: u8,\n" ++
        "    fn h() union(enum) {\n" ++
        "        x,\n" ++
        "        y: u8,\n" ++
        "    } {\n" ++
        "        return .x;\n" ++
        "    }\n" ++
        "};\n" ++
        "const E = enum(u8) {\n" ++
        "    a,\n" ++
        "    _,\n" ++
        "    pub fn f() error{A}!void {}\n" ++
        "};\n";

    const trailing_field = "const D = struct {\n" ++
        "    pub fn f() error{OutOfMemory}!void {}\n" ++
        "    a: u8\n" ++
        "};\n";

    const trailing_wanted = "const D = struct {\n" ++
        "    pub fn f() error{OutOfMemory}!void {}\n" ++
        "    a: u8,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = unchanged, .wanted = unchanged });
    try expect_formatted(&.{ .source = trailing_field, .wanted = trailing_wanted });

    const reference_unchanged = try zig_formatted(gpa, unchanged);
    defer gpa.free(reference_unchanged);

    try std.testing.expectEqualStrings(reference_unchanged, unchanged);

    const reference_trailing = try zig_formatted(gpa, trailing_field);
    defer gpa.free(reference_trailing);

    try std.testing.expectEqualStrings(reference_trailing, trailing_wanted);
}

test "kind comparison accounts for enumFromInt upgrades and rejects unmatched parens" {
    const gpa = std.testing.allocator;

    const source = "fn f(a: u8) E {\n" ++
        "    return @enumFromInt // c\n" ++
        "    (@enumFromInt(a));\n" ++
        "}\n";

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var before: std.ArrayList(Kind) = .empty;
    defer before.deinit(gpa);

    var after: std.ArrayList(Kind) = .empty;
    defer after.deinit(gpa);

    try held.format(source, &out);

    const reference = try zig_formatted(gpa, source);
    defer gpa.free(reference);

    try std.testing.expectEqualStrings(reference, out.const_slice());

    try held.kinds(gpa, source, &before);
    try held.kinds(gpa, out.const_slice(), &after);
    try std.testing.expectEqualSlices(Kind, before.items, after.items);

    try held.kinds(gpa, "const x = @enumFromInt(a);\n", &before);
    try held.kinds(gpa, "const x = @fromBackingInt(@intCast(a);\n", &after);
    try std.testing.expect(!std.mem.eql(Kind, before.items, after.items));

    try held.kinds(gpa, "const x = @fromBackingInt(@intCast(a)));\n", &after);
    try std.testing.expect(!std.mem.eql(Kind, before.items, after.items));
}

test "a then block keeps its brace on a line that began deeper in the source" {
    const sources = [_][]const u8{
        "fn f() void {\n    if (a or\n        b)\n    {} else if (c) {\n        g();\n" ++
            "    }\n}\n",
        "fn f() void {\n    g(.{ a +\n        b, if (r) {} else 1, });\n}\n",
        "fn f() void {\nswitch (a) {\nx // c\n.b => if (d) {\nreturn 1;\n},\n" ++
            "else => {},\n}\n}\n",
        "fn f() void {\nswitch (a) {\n.x,\n// c\n.b => while (d) {\nreturn 1;\n},\n" ++
            "else => {},\n}\n}\n",
        "fn f() void {\nswitch (a) {\n.x, // c\n.b => for (d) |e| {\nreturn e;\n},\n" ++
            "else => {},\n}\n}\n",
    };

    try expect_zig_settled(&sources);
}

test "a comment before a semicolon or a comma takes the indent of its statement or list" {
    const sources = [_][]const u8{
        "fn f() void {\nconst s = 1\n// c\n;\n}\n",
        "fn f() void {\ns = x +\ny\n// c\n;\n}\n",
        "fn f() void {\nconst s = g(1)\n// c\n;\n}\n",
        "fn f() void {\nconst a = .{\n1,\nx.y\n// c\n};\n}\n",
        "fn f() void {\nconst a = .{\n1,\nx +\ny\n// c\n};\n}\n",
        "fn f() void {\nswitch (x) {\nm.a,\nm.b\n// c\n,\nm.c,\n=> 1,\n}\n}\n",
    };

    try expect_zig_settled(&sources);
}

test "a comment inside an asm operand takes the asm indent" {
    const sources = [_][]const u8{
        "fn f() void {\nasm volatile (\n\\\\ret\n:\n: [a] \"r\" (\n// c\n1),\n);\n}\n",
        "fn f() void {\nreturn asm (\"\"\n: [o] \"=r\" (->\n// c\nu8),\n);\n}\n",
        "fn f() void {\nasm volatile (\"\"\n:\n: [a] \"r\" (1),\n: .{ .w15 = true,\n.\n" ++
            "// c\nw16 = true });\n}\n",
        "fn f() void {\nasm volatile (\"\"\n: [o] \"=r\" (x),\n// c\n[p] \"=r\" (y),\n" ++
            ": [a] \"r\" (g(\n1,\n// d\n2,\n))\n);\n}\n",
    };

    try expect_zig_settled(&sources);
}

test "a blank line before a doc comment stays only between container members" {
    const sources = [_][]const u8{
        "const S = struct {\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n};\n",
        "const S = extern struct {\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n};\n",
        "const S = packed struct(u16) {\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n};\n",
        "const S = union {\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n};\n",
        "const S = extern union {\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n};\n",
        "const S = union(enum) {\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n};\n",
        "const S = extern struct {\n\n/// doc\npub const A = 1;\n};\n",
        "const S = struct {\na: extern struct {\n\n/// doc\nb: u8,\n},\n};\n",
        "fn g() extern struct {\n\n/// doc\nb: u8,\n} {}\n",
        "const E = error{\n\n/// doc\nA,\n\n/// doc\nB,\n};\n",
        "fn g(\n\n/// doc\na: u8,\n\n/// doc\nb: u8,\n) void {}\n",
    };

    try expect_zig_settled(&sources);
}

test "a comment before a container field's comma keeps the indent of its value" {
    const sources = [_][]const u8{
        "const S = struct {\na: bool =\nfalse\n// c\n,\n};\n",
        "const E = enum(u16) {\na =\n0xC000\n// c\n,\nb,\n};\n",
        "const S = struct {\na: bool = false\n// c\n,\n};\n",
        "const S = struct {\na: bool align(4)\n// c\n,\nb: u8\n// d\n,\n};\n",
        "fn f() void {\ng(.{ .a =\n1\n// c\n, });\n}\n",
    };

    try expect_zig_settled(&sources);
}

test "a then block after a commented broken condition stays at the statement indent" {
    const sources = [_][]const u8{
        "fn f() void {\nconst n: u8 = if (a or\nb) // c\n{\ng();\n} else 2;\n}\n",
        "fn f() void {\nx = if (a or\nb) // c\n{\ng();\n} else 2;\n}\n",
        "fn f() void {\nx = while (a or\nb) // c\n{\ng();\n} else 2;\n}\n",
        "fn f() void {\nx = for (a,\nb) |c, d| // c\n{\ng();\n} else 2;\n}\n",
        "fn f() void {\nconst n = if (a or\nb) // c\nt: {\nbreak :t 1;\n} else 2;\n}\n",
        "fn f() void {\nreturn if (a or\nb) // c\n{\ng();\n} else 2;\n}\n",
        "fn f() void {\nconst n: u8 = if (a) // c\n{\ng();\n} else 2;\n}\n",
    };

    try expect_zig_settled(&sources);
}

test "a one item initializer after a commented type has no spaces" {
    const sources = [_][]const u8{
        "const x = struct { u8 } // c\n{ 1 };\n",
        "const x = enum(u8) { a } // c\n{ 1 };\n",
        "const x = [_]struct { a: u8 } // c\n{ .{ .a = 1 } };\n",
        "const x = struct { void } // c\n{ {} };\n",
        "const x = T // c\n{ 1 };\n",
        "const x = struct { u8, u8 } // c\n{ 1, 2 };\n",
        "const x = struct { u8 } // c\n{ 1, };\n",
        "const x = struct { a: u8 } // c\n{ .a = 1 };\n",
    };

    try expect_zig_settled(&sources);
}

test "a blank line before a comptime destructure of an existing name is dropped" {
    const sources = [_][]const u8{
        "fn f() void {\ng();\n\ncomptime x, z = a;\n}\n",
        "fn f() void {\ng();\n\ncomptime x.y, var z = a;\n}\n",
        "fn f() void {\ng();\n\ncomptime var q, x = a;\n}\n",
        "fn f() void {\ng();\n\ncomptime x = a;\n}\n",
        "fn f() void {\ng();\n\nx, z = a;\n}\n",
        "fn f() void {\ng();\n\n// c\ncomptime x, z = a;\n}\n",
        "fn f() void {\ng();\n\ncomptime {\nx, z = a;\n}\n}\n",
    };

    try expect_zig_settled(&sources);
}

const gap_source =
    \\const E = enum(u8) { a, b = 2 };
    \\extern "c" fn g(a: u8, ...) callconv(.c) *align(4:1:2) const volatile u8;
    \\pub fn f(comptime T: type, b: []const u8) !?T {
    \\    var x: [2:0]u8 align(4) = .{ 1, 2 };
    \\    const s = S{ .a = 1, .b = a[0..n :0] };
    \\    lbl: for (b, 0..) |*c, i| if (i > 0) continue :lbl else break;
    \\    while (it.next()) |v| : (n += 1) g(v) else return error.A;
    \\    x, const y = @as(u8, a.b.*.? catch |e| -h(e, 1) orelse d);
    \\    switch (y) {
    \\        1, 2...3 => |z| k(z),
    \\        inline else => {},
    \\    }
    \\    defer asm volatile ("a"
    \\        : [o] "=r" (x),
    \\        : [i] "r" (y),
    \\        : .{ .m = true });
    \\}
    \\
;

test "a comment before any token takes the place zig fmt gives it" {
    try expect_zig_gaps(&.{ .inserted = "\n// c\n", .source = gap_source });
    try expect_zig_gaps(&.{ .inserted = " // c\n", .source = gap_source });
    try expect_zig_gaps(&.{ .inserted = "\n\n// c\n\n", .source = gap_source });
}

test "a line break before any token takes the layout zig fmt gives it" {
    try expect_zig_gaps(&.{ .inserted = "\n", .source = gap_source });
    try expect_zig_gaps(&.{ .inserted = "\n\n", .source = gap_source });
}

test "a formatting pragma before any token has the extent zig fmt gives it" {
    try expect_zig_gaps(&.{ .inserted = "\n// zig fmt: off\n", .source = gap_source });

    try expect_zig_gaps(&.{
        .inserted = "\n// zig fmt: off\n// zig fmt: on\n",
        .source = gap_source,
    });
}

test "array columns are measured as zig fmt measures them" {
    const sources = [_][]const u8{
        "const a = .{\n    1, 22, 333,\n    4444, 5, 6,\n};\n",
        "const a = .{\n    1, 22, 333, // c\n    4444, 5, 6,\n};\n",
        "const a = .{\n    1, 22,\n    .{ 1, 2, },\n    4444, 5,\n};\n",
        "const a = .{\n    1, 22,\n    \"\u{e9}\", 7,\n    4444, 5,\n};\n",
        "const a = .{\n    1, 22, 333,\n    4,\n\n    5, 6, 7,\n};\n",
        "const a = .{ 1, 22, 333, };\n",
        "const a = .{\n    1,\n    22, 333, // c\n    4, 5,\n};\n",
        "const a = .{\n    1, 22,\n    b[c[d]], e([_]u8{1}),\n    3, 4,\n};\n",
    };

    try expect_zig_settled(&sources);
}

test "an index and a length join only when nothing in them breaks a line" {
    const sources = [_][]const u8{
        "const a = b[c[\n1]];\n",
        "const a = b[c: { d(); }];\n",
        "const a = b[c[d[e]]][f({ g(); })];\n",
        "const a: [c: { d(); }]u8 = b;\n",
        "const a: [b:\n0]u8 = c;\n",
        "const a: [b[c]:0][.{ 1, }]u8 = d;\n",
    };

    try expect_zig_settled(&sources);
}

test "a parameter typed by a labelled block writes its label once" {
    const sources = [_][]const u8{
        "fn f(a: a: { break :a u8; }) void {}\n",
        "fn f(\n    a: a: { break :a u8; },\n    b: anytype,\n) void {}\n",
    };

    try expect_zig_settled(&sources);
}

test "a range before a declaration literal keeps its space in a loop" {
    const source = "fn f() void {\n    for (0.. .x) |a| g(a);\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "brackets nested past the limit report their depth" {
    const gpa = std.testing.allocator;
    const depth_max: u32 = 8_192;
    const shapes = [_]Bracketed{ .{ .close = ")", .open = "(" }, .{ .close = "}", .open = ".{" } };
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var source: Buffer = try .init(gpa, out_bytes_max);
    defer source.deinit(gpa);

    for (&shapes) |*shape| {
        try shape.push(depth_max, &source);
        try held.format(source.const_slice(), &out);
        try std.testing.expectEqualStrings(source.const_slice(), out.const_slice());
        try shape.push(depth_max + 1, &source);
        try std.testing.expectError(error.DepthExceeded, held.format(source.const_slice(), &out));
    }
}

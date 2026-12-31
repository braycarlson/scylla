const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../syntax.zig").brackets.Brackets;
const Language = @import("../syntax.zig").language.Language;
const Span = @import("../stdx.zig").bounded.Span;
const Tokens = @import("../syntax.zig").Tokens;
const javascript = @import("javascript.zig");
const lex = @import("../syntax.zig").lex.lex;

const Built = struct {
    outline: javascript.Outline,
    pairs: Brackets,
    source: []const u8,
    tokens: Tokens,

    fn init(built: *Built, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        return built.init_language(.javascript, source);
    }

    fn init_language(built: *Built, language: Language, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        const gpa = std.testing.allocator;

        built.source = source;

        built.tokens = try .init(gpa, token_count_max);
        errdefer built.tokens.deinit(gpa);

        try lex(.of(language), source, &built.tokens);

        built.pairs = try .init(gpa, token_count_max);
        errdefer built.pairs.deinit(gpa);

        try built.pairs.build(language, source, built.tokens.slice());

        try built.outline.init(gpa, .{
            .row_count_max = row_count_max,
            .segment_count_max = segment_count_max,
            .token_count_max = token_count_max,
        });

        javascript.build(source, built.tokens.slice(), &built.pairs, &built.outline);

        assert(built.outline.braces.count() == built.tokens.count());
        assert(built.outline.scopes.count() >= 1);
    }

    fn deinit(built: *Built) void {
        const gpa = std.testing.allocator;

        assert(built.tokens.count() <= token_count_max);
        assert(built.pairs.count() == built.tokens.count());

        built.outline.deinit(gpa);
        built.pairs.deinit(gpa);
        built.tokens.deinit(gpa);
    }

    fn callee(built: *const Built, call: javascript.Call, buffer: []u8) []const u8 {
        assert(buffer.len > 0);
        assert(call.paren_open < call.paren_close);
        assert(call.callee_segment_count > 0);

        const segments = built.outline.segments_of(.{
            .count = call.callee_segment_count,
            .first = call.callee_segment_first,
        });

        return built.join(segments, buffer);
    }

    fn calls_contain(built: *const Built, name: []const u8) bool {
        assert(name.len > 0);
        assert(name.len < name_bytes_max);

        var buffer: [name_bytes_max]u8 = undefined;

        for (built.outline.calls.const_slice()) |call| {
            if (std.mem.eql(u8, built.callee(call, &buffer), name)) return true;
        }

        return false;
    }

    fn declaration_named(built: *const Built, name: []const u8) ?javascript.Declaration {
        assert(name.len > 0);

        for (built.outline.declarations.const_slice()) |declaration| {
            if (!std.mem.eql(u8, built.text(declaration.name), name)) continue;

            assert(declaration.scope_token_start < declaration.scope_token_end);

            return declaration;
        }

        return null;
    }

    fn declarations_expect(
        built: *const Built,
        kind: javascript.DeclarationKind,
        expected: []const []const u8,
    ) !void {
        assert(expected.len <= row_count_max);

        var matched: u32 = 0;

        for (built.outline.declarations.const_slice()) |declaration| {
            if (declaration.kind != kind) continue;

            try std.testing.expect(matched < expected.len);
            try std.testing.expectEqualStrings(expected[matched], built.text(declaration.name));

            matched += 1;
        }

        assert(matched <= built.outline.declarations.count());

        try std.testing.expectEqual(expected.len, matched);
    }

    fn declarations_hold(
        built: *const Built,
        kind: javascript.DeclarationKind,
        name: []const u8,
    ) bool {
        assert(name.len > 0);
        assert(built.outline.scopes.count() >= 1);

        for (built.outline.declarations.const_slice()) |declaration| {
            if (declaration.kind != kind) continue;
            if (std.mem.eql(u8, built.text(declaration.name), name)) return true;
        }

        return false;
    }

    fn fate_of(built: *const Built, call: javascript.Call) javascript.Fate {
        assert(call.paren_close < built.tokens.count());

        const statements = built.outline.statements.const_slice();
        const fate = javascript.chain_fate(&call, built.source, built.tokens.slice(), statements);

        if (fate.floating) assert(!fate.chained);

        return fate;
    }

    fn join(built: *const Built, segments: []const Span, buffer: []u8) []const u8 {
        assert(buffer.len > 0);
        assert(segments.len <= std.math.maxInt(u32));

        var length: usize = 0;

        for (segments, 0..) |segment, index| {
            if (index > 0) {
                buffer[length] = '.';
                length += 1;
            }

            const text_held = built.text(segment);

            @memcpy(buffer[length..][0..text_held.len], text_held);
            length += text_held.len;
        }

        assert(length <= buffer.len);

        return buffer[0..length];
    }

    fn text(built: *const Built, span: Span) []const u8 {
        assert(span.end() <= built.source.len);
        assert(built.tokens.count() > 0);

        return span.text(built.source);
    }

    fn token_text(built: *const Built, index: u32) []const u8 {
        assert(index < built.tokens.count());
        assert(built.outline.braces.count() == built.tokens.count());

        return built.tokens.slice()[index].text(built.source);
    }
};

const name_bytes_max = 256;
const row_count_max = 1 << 12;
const segment_count_max = 1 << 13;
const token_count_max = 1 << 14;

test "a brace after an equals is an object and a function body is a block" {
    var built: Built = undefined;

    try built.init("const state = { a: 1 };\nfunction run() { return 2; }\n");
    defer built.deinit();

    var objects: u32 = 0;
    var blocks: u32 = 0;

    for (0..built.tokens.count()) |index| {
        switch (built.outline.brace_kind(@intCast(index))) {
            .object => objects += 1,
            .block => blocks += 1,
            .none => {},
        }
    }

    try std.testing.expectEqual(1, objects);
    try std.testing.expectEqual(1, blocks);
}

test "a declaration records its kind and its name" {
    var built: Built = undefined;

    try built.init("var a = 1;\nlet b = 2;\nconst c = 3;\nfunction d() {}\nclass E {}\n");
    defer built.deinit();

    try built.declarations_expect(.variable, &.{"a"});
    try built.declarations_expect(.let, &.{"b"});
    try built.declarations_expect(.@"const", &.{"c"});
    try built.declarations_expect(.function, &.{"d"});
    try built.declarations_expect(.class, &.{"E"});
}

test "using declares a name only where TypeScript reads a declaration" {
    const rows = [_]struct { names: []const []const u8, source: []const u8 }{
        .{
            .names = &.{ "a", "b" },
            .source = "{ using a = open(); await using b = open(); }",
        },
        .{ .names = &.{ "a", "b" }, .source = "using a = f(), b = g();" },
        .{ .names = &.{ "a", "b" }, .source = "using a = f()\nusing b = g()" },
        .{ .names = &.{"a"}, .source = "foo\nusing a = f();" },
        .{ .names = &.{"a"}, .source = "using a: Resource = f();" },
        .{ .names = &.{"a"}, .source = "async () => { await using a = f(); }" },
        .{ .names = &.{"a"}, .source = "class C { static { using a = f(); } }" },
        .{ .names = &.{ "a", "b" }, .source = "{ using a, b; }" },
        .{ .names = &.{"as"}, .source = "using as = f();" },
        .{ .names = &.{"using"}, .source = "using using = f();" },
        .{ .names = &.{"using"}, .source = "for (const using of xs) {}" },
        .{ .names = &.{"x"}, .source = "for (using x of xs) {}" },
        .{ .names = &.{"x"}, .source = "for (await using x of xs) {}" },
        .{ .names = &.{"of"}, .source = "for (await using of of xs) {}" },
        .{ .names = &.{"of"}, .source = "for (using of = f(); ; ) {}" },
        .{ .names = &.{"of"}, .source = "for (const of of xs) {}" },
        .{ .names = &.{"x"}, .source = "for (using x = f(); ; ) {}" },
        .{ .names = &.{ "v", "c" }, .source = "const v = a < b\nusing c = d;" },
        .{ .names = &.{"v"}, .source = "const v = <Foo\n  bar\n  using a={1} />;" },
        .{ .names = &.{"v"}, .source = "const v = <Foo using a={1} />;" },
        .{ .names = &.{"v"}, .source = "const v = <p>using a = b</p>;" },
        .{ .names = &.{"v"}, .source = "const v = <p>a<br />\n- using tools: b</p>;" },
        .{ .names = &.{}, .source = "using\na = f();" },
        .{ .names = &.{}, .source = "for (using of xs) {}" },
        .{ .names = &.{}, .source = "for (using of of xs) {}" },
        .{ .names = &.{}, .source = "for (using in xs) {}" },
        .{ .names = &.{}, .source = "import using from \"x\";" },
        .{ .names = &.{}, .source = "import { using as b } from \"x\";" },
        .{ .names = &.{}, .source = "import { using as as } from \"x\";" },
        .{ .names = &.{}, .source = "using [a] = b;" },
        .{ .names = &.{}, .source = "using(a);" },
        .{ .names = &.{}, .source = "await using[a];" },
        .{ .names = &.{}, .source = "function g(using: any): using is string {}" },
    };

    for (rows) |row| {
        var built: Built = undefined;

        try built.init(row.source);
        defer built.deinit();

        errdefer std.debug.print("source: {s}\n", .{row.source});

        try built.declarations_expect(.@"const", row.names);
    }
}

test "several declarators on one keyword each bind" {
    var built: Built = undefined;

    try built.init("let a = 1, b = 2, c;\n");
    defer built.deinit();

    try built.declarations_expect(.let, &.{ "a", "b", "c" });
}

test "a function binds its parameters" {
    var built: Built = undefined;

    try built.init("function run(first, second) { return first; }\n");
    defer built.deinit();

    try built.declarations_expect(.parameter, &.{ "first", "second" });
}

test "an arrow binds its parameters in both forms" {
    var bare: Built = undefined;

    try bare.init("const f = value => value + 1;\n");
    defer bare.deinit();

    var parenthesized: Built = undefined;

    try parenthesized.init("const f = (a, b) => a + b;\n");
    defer parenthesized.deinit();

    try bare.declarations_expect(.parameter, &.{"value"});
    try parenthesized.declarations_expect(.parameter, &.{ "a", "b" });
}

test "a catch clause binds its parameter" {
    var built: Built = undefined;

    try built.init("try { run(); } catch (error) { report(error); }\n");
    defer built.deinit();

    try built.declarations_expect(.catch_parameter, &.{"error"});
}

test "a destructuring pattern binds its leaves" {
    var built: Built = undefined;

    try built.init("const { first, second: renamed } = source;\n");
    defer built.deinit();

    try std.testing.expect(built.declarations_hold(.@"const", "first"));
    try std.testing.expect(built.declarations_hold(.@"const", "renamed"));
    try std.testing.expect(!built.declarations_hold(.@"const", "second"));
}

test "a block scoped declaration names a narrower scope than a var" {
    var built: Built = undefined;

    try built.init(
        "function run() {\n    var wide = 1;\n    if (x) {\n        let narrow = 2;\n    }\n}\n",
    );

    defer built.deinit();

    const wide = built.declaration_named("wide") orelse return error.TestUnexpectedResult;
    const narrow = built.declaration_named("narrow") orelse return error.TestUnexpectedResult;
    const wide_width = wide.scope_token_end - wide.scope_token_start;
    const narrow_width = narrow.scope_token_end - narrow.scope_token_start;

    try std.testing.expect(narrow_width < wide_width);
}

test "an object literal records each member" {
    var built: Built = undefined;

    try built.init("const data = { count: 1, name, run() { return 1; }, ...rest };\n");
    defer built.deinit();

    try std.testing.expectEqual(1, built.outline.objects.count());

    const members = built.outline.members_of(built.outline.objects.get(0));

    try std.testing.expectEqual(4, members.len);
    try std.testing.expectEqualStrings("count", built.text(members[0].name));
    try std.testing.expect(!members[0].is_shorthand);
    try std.testing.expectEqualStrings("name", built.text(members[1].name));
    try std.testing.expect(members[1].is_shorthand);
    try std.testing.expectEqualStrings("run", built.text(members[2].name));
    try std.testing.expect(members[2].is_method);
    try std.testing.expect(members[3].is_spread);
}

test "an async member that awaits is marked" {
    var built: Built = undefined;

    try built.init(
        "const data = { async load() { await fetch(url); }, plain() { return 1; } };\n",
    );

    defer built.deinit();

    const members = built.outline.members_of(built.outline.objects.get(0));

    try std.testing.expectEqual(2, members.len);
    try std.testing.expect(members[0].is_async);
    try std.testing.expect(members[0].has_await);
    try std.testing.expect(!members[1].is_async);
    try std.testing.expect(!members[1].has_await);
}

test "an await inside a nested function does not mark the member" {
    var built: Built = undefined;

    try built.init("const data = { run() { return async () => { await go(); }; } };\n");
    defer built.deinit();

    const members = built.outline.members_of(built.outline.objects.get(0));

    try std.testing.expectEqual(1, members.len);
    try std.testing.expect(!members[0].has_await);
}

test "a call records its chain and a new records its keyword" {
    var built: Built = undefined;

    try built.init("Alpine.directive('x-thing', handler);\nnew ViewGlue(root);\n");
    defer built.deinit();

    try std.testing.expect(built.calls_contain("Alpine.directive"));
    try std.testing.expect(built.calls_contain("new.ViewGlue"));
}

test "a call names the scope that encloses it" {
    var built: Built = undefined;

    try built.init("function run() { inner(); }\n");
    defer built.deinit();

    var buffer: [name_bytes_max]u8 = undefined;
    var found: ?javascript.Call = null;

    for (built.outline.calls.const_slice()) |call| {
        if (std.mem.eql(u8, built.callee(call, &buffer), "inner")) {
            found = call;

            break;
        }
    }

    const call = found orelse return error.TestUnexpectedResult;
    const scopes = built.outline.scopes.const_slice();
    const expected = [_]javascript.ScopeKind{ .block, .function, .program };
    var kinds: [expected.len + 1]javascript.ScopeKind = undefined;
    var kind_count: u32 = 0;
    var index = call.scope;

    while (index) |held| {
        try std.testing.expect(kind_count < kinds.len);

        kinds[kind_count] = scopes[held].kind;
        kind_count += 1;
        index = scopes[held].parent;
    }

    try std.testing.expectEqualSlices(javascript.ScopeKind, &expected, kinds[0..kind_count]);
}

test "a reassigned binding is recorded and a member write is not" {
    var built: Built = undefined;

    try built.init("let a = 1;\na = 2;\na += 3;\na++;\nb.c = 4;\n");
    defer built.deinit();

    const assigned = built.outline.assigned.const_slice();

    try std.testing.expectEqual(4, assigned.len);

    for (assigned) |held| {
        try std.testing.expectEqualStrings("a", built.text(held.name));
    }
}

test "a statement splits at a semicolon and at a line break" {
    var built: Built = undefined;

    try built.init("run();\nother()\nthird();\n");
    defer built.deinit();

    try std.testing.expectEqual(3, built.outline.statements.count());
}

test "a floating call is separated from a chained one" {
    var built: Built = undefined;

    try built.init("fetch(url);\nfetch(other).then(read);\nconst held = fetch(third);\n");
    defer built.deinit();

    var buffer: [name_bytes_max]u8 = undefined;
    var bare: ?javascript.Fate = null;
    var chained: ?javascript.Fate = null;
    var held_count: u32 = 0;

    for (built.outline.calls.const_slice()) |call| {
        const fate = built.fate_of(call);
        const fetches = std.mem.eql(u8, built.callee(call, &buffer), "fetch");

        if (bare == null) {
            if (fetches) {
                if (!fate.chained) bare = fate;
            }
        }

        if (chained == null) {
            if (fate.chained) chained = fate;
        }

        if (fetches) {
            if (!fate.floating) held_count += 1;
        }
    }

    try std.testing.expect(bare != null);
    try std.testing.expect(bare.?.floating);
    try std.testing.expect(chained != null);
    try std.testing.expect(!chained.?.floating);
    try std.testing.expect(held_count >= 1);
}

test "a floating call is graded against the innermost statement" {
    var built: Built = undefined;

    try built.init(
        "{ items: [], init() { fetch(one); this.load(); }, " ++
            "load() { return fetch(two).then(read); } }\n" ++
            "function run() { const held = 1;\n fetch(three); }\n" ++
            "send(() => { fetch(four); });\nsend(fetch(five));\n",
    );

    defer built.deinit();

    const Expected = struct {
        floating: bool,
        name: []const u8,
    };

    const expected = [_]Expected{
        .{ .floating = false, .name = "init" },
        .{ .floating = true, .name = "fetch" },
        .{ .floating = true, .name = "this.load" },
        .{ .floating = false, .name = "load" },
        .{ .floating = false, .name = "fetch" },
        .{ .floating = false, .name = "then" },
        .{ .floating = false, .name = "run" },
        .{ .floating = true, .name = "fetch" },
        .{ .floating = true, .name = "send" },
        .{ .floating = true, .name = "fetch" },
        .{ .floating = true, .name = "send" },
        .{ .floating = false, .name = "fetch" },
    };

    var buffer: [name_bytes_max]u8 = undefined;
    const calls = built.outline.calls.const_slice();

    try std.testing.expectEqual(expected.len, calls.len);

    for (expected, calls) |want, call| {
        try std.testing.expectEqualStrings(want.name, built.callee(call, &buffer));
        try std.testing.expectEqual(want.floating, built.fate_of(call).floating);
    }
}

test "the x data reading walks the first object literal" {
    var built: Built = undefined;

    try built.init("{ open: false, toggle() { this.open = !this.open; } }");
    defer built.deinit();

    try std.testing.expect(!built.outline.objects.empty());

    const object = built.outline.objects.get(0);
    const members = built.outline.members_of(object);

    try std.testing.expectEqual(2, members.len);
    try std.testing.expectEqualStrings("open", built.text(members[0].name));
    try std.testing.expectEqualStrings("toggle", built.text(members[1].name));
    try std.testing.expectEqualStrings("{", built.token_text(object.brace_open));
    try std.testing.expectEqualStrings("}", built.token_text(object.brace_close));
}

test "an empty source records only the program scope" {
    var built: Built = undefined;

    try built.init("");
    defer built.deinit();

    try std.testing.expectEqual(1, built.outline.scopes.count());
    try std.testing.expectEqual(.program, built.outline.scopes.get(0).kind);
    try std.testing.expect(built.outline.calls.empty());
    try std.testing.expect(built.outline.declarations.empty());
}

test "multiline destructuring and declarator lists record every binding" {
    var object: Built = undefined;

    try object.init("const {\n  a,\n  b\n} = o;\n");
    defer object.deinit();

    try object.declarations_expect(.@"const", &.{ "a", "b" });

    var arr: Built = undefined;

    try arr.init("let [\n  x,\n  y\n] = arr;\n");
    defer arr.deinit();

    try arr.declarations_expect(.let, &.{ "x", "y" });

    var mixed: Built = undefined;

    try mixed.init("var {\n  m\n} = o, n = 2;\n");
    defer mixed.deinit();

    try mixed.declarations_expect(.variable, &.{ "m", "n" });

    var list: Built = undefined;

    try list.init("const a = 1,\n  b = 2;\n");
    defer list.deinit();

    try list.declarations_expect(.@"const", &.{ "a", "b" });

    var commented: Built = undefined;

    try commented.init("const a = 1, // first\n  b = 2;\n");
    defer commented.deinit();

    try commented.declarations_expect(.@"const", &.{ "a", "b" });

    var separate: Built = undefined;

    try separate.init("const a = 1\nconst b = 2\n");
    defer separate.deinit();

    try separate.declarations_expect(.@"const", &.{ "a", "b" });
}

test "typescript type annotations and return types do not become bindings" {
    var arrow: Built = undefined;

    try arrow.init_language(.typescript, "const m = (p: number, q: Map<string, number>) => p;\n");
    defer arrow.deinit();

    try arrow.declarations_expect(.@"const", &.{"m"});
    try arrow.declarations_expect(.parameter, &.{ "p", "q" });

    var caught: Built = undefined;

    try caught.init_language(.typescript, "try { h(); } catch (e: unknown) { k(e); }\n");
    defer caught.deinit();

    try caught.declarations_expect(.catch_parameter, &.{"e"});

    var annotated: Built = undefined;

    try annotated.init_language(.typescript, "let { u, v }: Point = pt;\n");
    defer annotated.deinit();

    try annotated.declarations_expect(.let, &.{ "u", "v" });

    var returned: Built = undefined;

    try returned.init_language(
        .typescript,
        "function f(a: string, b: number): void { g(a, b); }\n",
    );

    defer returned.deinit();

    try returned.declarations_expect(.function, &.{"f"});
    try returned.declarations_expect(.parameter, &.{ "a", "b" });

    var arrow_returned: Built = undefined;

    try arrow_returned.init_language(
        .typescript,
        "const r = (a: number, b: string): Map<string, number> => new Map();\n",
    );

    defer arrow_returned.deinit();

    try arrow_returned.declarations_expect(.@"const", &.{"r"});
    try arrow_returned.declarations_expect(.parameter, &.{ "a", "b" });

    var generic_declaration: Built = undefined;

    try generic_declaration.init_language(
        .typescript,
        "const x: Map<string, number> = new Map(), y: number = 2;\n",
    );

    defer generic_declaration.deinit();

    try generic_declaration.declarations_expect(.@"const", &.{ "x", "y" });

    var complex: Built = undefined;

    try complex.init_language(
        .typescript,
        "function h<T>({ a, b: c }: { a: number; b: string }, d?: T[], ...rest: string[]): " ++
            "{ ok: boolean } { return { ok: true }; }\n",
    );

    defer complex.deinit();

    try complex.declarations_expect(.function, &.{"h"});
    try complex.declarations_expect(.parameter, &.{ "a", "c", "d", "rest" });

    var ctor: Built = undefined;

    try ctor.init_language(
        .typescript,
        "class C { constructor(public readonly x: number, private y?: string) {} }\n",
    );

    defer ctor.deinit();

    try ctor.declarations_expect(.class, &.{"C"});
    try ctor.declarations_expect(.parameter, &.{ "x", "y" });
}

test "for await loop body is a block and not a function" {
    var built: Built = undefined;

    try built.init(
        "async function g() {\n  for await (const x of y) { f(x); }\n}\n",
    );

    defer built.deinit();

    try built.declarations_expect(.function, &.{"g"});
    try built.declarations_expect(.@"const", &.{"x"});
    try built.declarations_expect(.parameter, &.{});

    var destructured: Built = undefined;

    try destructured.init(
        "async function run(items) {\n" ++
            "  for await (const { directory, ok } of items) { use(ok); }\n}\n",
    );

    defer destructured.deinit();

    try destructured.declarations_expect(.parameter, &.{"items"});
    try destructured.declarations_expect(.@"const", &.{ "directory", "ok" });
}

test "declarations inside initializer callbacks are recorded" {
    var callback: Built = undefined;

    try callback.init(
        "let x = run(() => {\n" ++
            "  function inner() {}\n" ++
            "  try { h(); } catch (err) { k(err); }\n" ++
            "  let y = 2;\n" ++
            "  return y;\n" ++
            "});\n",
    );

    defer callback.deinit();

    try callback.declarations_expect(.let, &.{ "x", "y" });
    try callback.declarations_expect(.function, &.{"inner"});
    try callback.declarations_expect(.catch_parameter, &.{"err"});

    var mapped: Built = undefined;

    try mapped.init(
        "const x = items.map((item) => {\n" ++
            "  const part = item;\n" ++
            "  return part;\n" ++
            "});\n",
    );

    defer mapped.deinit();

    try mapped.declarations_expect(.@"const", &.{ "x", "part" });
    try mapped.declarations_expect(.parameter, &.{"item"});

    var typed: Built = undefined;

    try typed.init_language(
        .typescript,
        "const x = [1, 2] as const\n" ++
            "foo()\n" ++
            "const enum Color { Red }\n" ++
            "function id<const T>(v: T) { return v; }\n",
    );

    defer typed.deinit();

    try typed.declarations_expect(.@"const", &.{"x"});
    try typed.declarations_expect(.class, &.{});
    try typed.declarations_expect(.@"enum", &.{"Color"});
    try typed.declarations_expect(.function, &.{"id"});
    try typed.declarations_expect(.parameter, &.{"v"});
}

test "generator function declarations bind their names" {
    var built: Built = undefined;

    try built.init(
        "function* gen(a) {\n" ++
            "  yield a;\n" ++
            "}\n" ++
            "async function* agen(b) {\n" ++
            "  yield b;\n" ++
            "}\n" ++
            "function *spaced(c) {\n" ++
            "  yield c;\n" ++
            "}\n" ++
            "const anon = function*(d) { yield d; };\n",
    );

    defer built.deinit();

    try built.declarations_expect(.function, &.{ "gen", "agen", "spaced" });
    try built.declarations_expect(.@"const", &.{"anon"});
    try built.declarations_expect(.parameter, &.{ "a", "b", "c", "d" });

    var generic: Built = undefined;

    try generic.init_language(
        .typescript,
        "function* items<T>(first: T): Generator<T> { yield first; }\n",
    );

    defer generic.deinit();

    try generic.declarations_expect(.function, &.{"items"});
    try generic.declarations_expect(.parameter, &.{"first"});
}

test "class expressions keep their own scope and interfaces do not bind" {
    var expression: Built = undefined;

    try expression.init("module.exports = class SkipCursor {};\n");
    defer expression.deinit();

    const skip = expression.declaration_named(
        "SkipCursor",
    ) orelse return error.TestUnexpectedResult;

    try std.testing.expectEqual(.class, skip.kind);
    try std.testing.expect(skip.scope_token_start > 0);
    try std.testing.expect(skip.scope_token_end < expression.tokens.count());
    try std.testing.expectEqualStrings("class", expression.token_text(skip.scope_token_start));

    var declared: Built = undefined;

    try declared.init("class Declared {}\n");
    defer declared.deinit();

    const declaration = declared.declaration_named(
        "Declared",
    ) orelse return error.TestUnexpectedResult;

    try std.testing.expectEqual(0, declaration.scope_token_start);
    try std.testing.expectEqual(declared.tokens.count(), declaration.scope_token_end);

    var contexts: Built = undefined;

    try contexts.init(
        "const obj = { c: class MemberClass {}, default: class DefaultKey {} };\n" ++
            "const sub = class Child extends getBase(a, b) { m() { return Child; } };\n" ++
            "const pick = ok ? class First {} : class Second {};\n" ++
            "const inst = new class InlineNew {}();\n" ++
            "(class WrappedExpr {});\n" ++
            "function make() { return class ReturnedExpr {}; }\n",
    );

    defer contexts.deinit();

    try contexts.declarations_expect(.parameter, &.{});

    const expression_names = [_][]const u8{
        "MemberClass",
        "DefaultKey",
        "Child",
        "First",
        "Second",
        "InlineNew",
        "WrappedExpr",
        "ReturnedExpr",
    };

    for (expression_names) |name| {
        const held = contexts.declaration_named(name) orelse return error.TestUnexpectedResult;

        try std.testing.expectEqual(.class, held.kind);
        try std.testing.expect(held.scope_token_start > 0);
        try std.testing.expect(held.scope_token_end < contexts.tokens.count());
        try std.testing.expectEqualStrings("class", contexts.token_text(held.scope_token_start));
    }

    var switched: Built = undefined;

    try switched.init(
        "switch (x) { case 1: class InCase {} break; default: class InDefault {} }\n",
    );

    defer switched.deinit();

    for ([_][]const u8{ "InCase", "InDefault" }) |name| {
        const held = switched.declaration_named(name) orelse return error.TestUnexpectedResult;

        try std.testing.expectEqual(.class, held.kind);
        try std.testing.expectEqualStrings("switch", switched.token_text(held.scope_token_start));
    }

    var interfaces: Built = undefined;

    try interfaces.init_language(
        .typescript,
        "interface Foo { a: number }\n" ++
            "export interface Bar { b: string }\n" ++
            "export default class Exported {}\n" ++
            "abstract class AbstractBase {}\n" ++
            "enum Kind { A }\n",
    );

    defer interfaces.deinit();

    try interfaces.declarations_expect(.class, &.{ "Exported", "AbstractBase" });
    try interfaces.declarations_expect(.@"enum", &.{"Kind"});

    for ([_][]const u8{ "Exported", "AbstractBase", "Kind" }) |name| {
        const held = interfaces.declaration_named(name) orelse return error.TestUnexpectedResult;

        try std.testing.expectEqual(0, held.scope_token_start);
        try std.testing.expectEqual(interfaces.tokens.count(), held.scope_token_end);
    }
}

test "a declarator list ends where a semicolon is inserted" {
    const cases = [_]struct {
        kind: javascript.DeclarationKind,
        language: Language,
        names: []const []const u8,
        source: []const u8,
    }{
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "value", "other" },
            .source = "var value = options.value\n    ?? defaults.value, other = 1;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "a", "d" },
            .source = "var a = b\n    | c, d = 1;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "a", "d" },
            .source = "var a = b\n    instanceof C, d = 1;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "a", "b" },
            .source = "var a = foo\n(1), b = 2;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "a", "c" },
            .source = "var a = !\n    b, c = 1;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{"a"},
            .source = "var a = b++\nc = 1, d;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{"a"},
            .source = "var a = x.in\nb, c;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "a", "b" },
            .source = "var a = class\n    Foo\n    extends Bar\n{}, b = 1;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "f", "g" },
            .source = "var f = function\n()\n{\n}, g = 2;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{"a"},
            .source = "var a = b\n{ c, d }\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{"x"},
            .source = "var x\n(function () {})(), z;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{"of"},
            .source = "var of\nof = 1, x;\n",
        },
        .{
            .kind = .variable,
            .language = .javascript,
            .names = &.{ "a", "b", "c" },
            .source = "var a\n    , b\n    , c;\n",
        },
        .{
            .kind = .@"const",
            .language = .typescript,
            .names = &.{ "cache", "other" },
            .source = "const cache: Map<\n    string,\n    number\n> = new Map(), other = 1;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{"x"},
            .source = "let x: Map<a, b>\ny = 1, z;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{"x"},
            .source = "let x: void\ny = 1, z;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{"x"},
            .source = "let x: A\n[y, z] = [1, 2];\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{ "x", "y" },
            .source = "let x: A extends B\n    ? C\n    : D, y;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{ "x", "y" },
            .source = "let x = new Map<string, number>(), y = 1;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{ "x", "y" },
            .source = "let x = <T, U>(a: T, b: U) => a, y;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{"x"},
            .source = "let x = a as Map<b, c>\ny = 1, z;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{ "x", "c" },
            .source = "let x = a < b, c = d > e;\n",
        },
        .{
            .kind = .let,
            .language = .typescript,
            .names = &.{"x"},
            .source = "let x = a!\ny = 1, z;\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init_language(case.language, case.source);
        defer built.deinit();

        errdefer std.debug.print("{s}", .{case.source});

        try built.declarations_expect(case.kind, case.names);
    }
}

test "for of and for in heads stop at the loop separator" {
    var built: Built = undefined;

    try built.init(
        "for (const [k, v] of Object.entries(obj)) {\n" ++
            "  use(k, v);\n" ++
            "}\n" ++
            "for (const { a } of list) {\n" ++
            "  use(a);\n" ++
            "}\n" ++
            "for (let [i] in table) {}\n",
    );

    defer built.deinit();

    try built.declarations_expect(.@"const", &.{ "k", "v", "a" });
    try built.declarations_expect(.let, &.{"i"});

    var comma_in: Built = undefined;

    try comma_in.init(
        "for (const key in first, second) {}\n" ++
            "for (let [item] in third, fourth) {}\n" ++
            "const has = \"a\" in obj, after = 2;\n",
    );

    defer comma_in.deinit();

    try comma_in.declarations_expect(.@"const", &.{ "key", "has", "after" });
    try comma_in.declarations_expect(.let, &.{"item"});

    var iterable_callback: Built = undefined;

    try iterable_callback.init(
        "for (const item of load(() => { let inner = 1; return inner; })) {}\n" ++
            "for (const [k = 1, v = 2] of entries) {}\n" ++
            "for (const { a: renamed = fallback } of items) {}\n",
    );

    defer iterable_callback.deinit();

    try iterable_callback.declarations_expect(.@"const", &.{ "item", "k", "v", "renamed" });
    try iterable_callback.declarations_expect(.let, &.{"inner"});
}

test "template holes do not shift outer brackets into fake function parameters" {
    var built: Built = undefined;

    try built.init(
        "f(() => {\n" ++
            "  x = `${b}`;\n" ++
            "  for (const c of [`${d}`]) {\n" ++
            "  }\n" ++
            "});\n",
    );

    defer built.deinit();

    try built.declarations_expect(.parameter, &.{});
    try built.declarations_expect(.@"const", &.{"c"});
    try std.testing.expect(built.calls_contain("f"));
}

test "type arguments, decorators, and return types do not hide a name" {
    const cases = [_]struct {
        kind: javascript.DeclarationKind,
        names: []const []const u8,
        source: []const u8,
    }{
        .{
            .kind = .@"const",
            .names = &.{"entries"},
            .source = "const entries = new Map<string, number>();\n",
        },
        .{
            .kind = .let,
            .names = &.{ "a", "b" },
            .source = "let a = f<X, Y>(1), b = 2;\n",
        },
        .{
            .kind = .let,
            .names = &.{ "u", "w" },
            .source = "let u = x as Map<K, V>, w = y;\n",
        },
        .{
            .kind = .let,
            .names = &.{ "h", "i" },
            .source = "let h = <Map<K, V>>x, i = 1;\n",
        },
        .{
            .kind = .parameter,
            .names = &.{"seen"},
            .source = "function f(seen = new WeakMap<object, Item>()): void { seen; }\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "m", "k", "o", "p" },
            .source = "function f(m = new Map<K, V>(), k: I, o = g < h, p = 2) {}\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "a", "b", "c" },
            .source = "function f(a: M<K, V> = z<K, V>(), b?: A<M<K, V>>, c = z<K, M<L, M>>()) " ++
                "{}\n",
        },
        .{
            .kind = .@"const",
            .names = &.{ "a", "c", "d" },
            .source = "const { a = new Map<K, V>(), b: c = f<X, Y>(), d } = o;\n",
        },
        .{
            .kind = .@"const",
            .names = &.{ "a", "b", "c" },
            .source = "const [a = new Map<K, V>(), b = x < y, c] = o;\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "size", "log" },
            .source = "class C { constructor(@Inject(A) private size: number, " ++
                "@ILog log: ILog) {} }\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "e", "g", "j", "l" },
            .source = "class C { m(@a.b.c() @d e = 1, @f<A, B>(1) readonly g?: H, " ++
                "@i { j, k: l }: M) {} }\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "o", "v", "y", "r" },
            .source = "class C { m(@n [o]: P, @(t.u) v: W, @x\ny: Z, @q ...r: S[]) {} }\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "s", "l" },
            .source = "class C { check(s: T, l: number): undefined | (() => void) {} }\n",
        },
        .{
            .kind = .parameter,
            .names = &.{"b"},
            .source = "function g(b): A & (B | C) {}\n",
        },
        .{
            .kind = .parameter,
            .names = &.{ "a", "b", "l", "r" },
            .source = "x = p\n    ? (a, b) => fs.join(a, b)\n    : (l, r) => { fs.join(l, r); };\n",
        },
        .{
            .kind = .parameter,
            .names = &.{"d"},
            .source = "class C { catch(d: any) {} }\n",
        },
        .{
            .kind = .@"const",
            .names = &.{ "b", "c" },
            .source = "class C { get enum(): V<T> { const b: any = {}; const c = 2; } }\n",
        },
        .{
            .kind = .let,
            .names = &.{ "q", "r" },
            .source = "class C { class() { let q = 1, r = 2; } interface() {} }\n",
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init_language(.typescript, case.source);
        defer built.deinit();

        errdefer std.debug.print("{s}", .{case.source});

        try built.declarations_expect(case.kind, case.names);
    }
}

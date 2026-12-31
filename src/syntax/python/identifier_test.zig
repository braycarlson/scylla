const std = @import("std");
const assert = std.debug.assert;
const Capacity = @import("../front.zig").Front.Capacity;
const Front = @import("../front.zig").Front;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Scratch = @import("../front.zig").Front.Scratch;
const Semantic = @import("semantic.zig").Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Spans = @import("../../stdx.zig").bounded.ArrayType(Span);
const View = @import("ast.zig").View;
const exports_exact = @import("semantic.zig").exports_exact;
const identifier = @import("identifier.zig");
const matches = @import("semantic.zig").matches;
const python_checks_of = @import("../front.zig").python_checks_of;
const spelling_of = @import("semantic.zig").spelling_of;

pub const Built = struct {
    front: Front,
    out: Spans,
    scratch: Scratch,

    pub fn init(built: *Built) !void {
        const gpa = std.testing.allocator;

        try built.scratch.init(gpa, &capacity_test, .initOne(.python));
        errdefer built.scratch.deinit(gpa);

        built.out = try .init(gpa, segment_count_max);
        errdefer built.out.deinit(gpa);

        try built.front.init(gpa, &capacity_test, .python);

        assert(built.front.node_count() == 0);
        assert(built.out.empty());
    }

    pub fn deinit(built: *Built) void {
        const gpa = std.testing.allocator;

        assert(built.front.language == .python);
        assert(built.out.capacity() == segment_count_max);

        built.front.deinit(gpa);
        built.out.deinit(gpa);
        built.scratch.deinit(gpa);
        built.* = undefined;
    }

    pub fn build(built: *Built, source: []const u8, version: PythonVersion) !*const Semantic {
        assert(source.len > 0);
        assert(source.len <= source_bytes_max);

        try built.front.parse(&built.scratch, .of(.python), source, &.{
            .globals = &.{},
            .python_version = version,
            .vocabulary = .empty,
        });

        try std.testing.expectEqual(0, built.front.diagnostics().len);

        return built.front.bindings().python;
    }

    fn described(built: *const Built, buffer: []u8) ![]const u8 {
        assert(buffer.len > 0);
        assert(built.front.source.len > 0);

        const semantic = built.front.bindings().python;
        const source = built.front.source;
        var name: [identifier.bytes_max]u8 = undefined;
        var writer: std.Io.Writer = .fixed(buffer);

        for (semantic.binding_slice()) |*held| {
            try writer.print("{s} {s} node {d} scope {d} {any}\n", .{
                @tagName(held.kind),
                identifier.normalized(spelling_of(semantic, source, held), &name),
                held.node,
                held.scope,
                held.extension.flags,
            });
        }

        for (semantic.reference_slice()) |*held| {
            try writer.print("read {s} node {d} scope {d} {any} {any}\n", .{
                identifier.normalized(spelling_of(semantic, source, held), &name),
                held.node,
                held.scope,
                held.resolution,
                held.extension.flags,
            });
        }

        for (semantic.fact_slice()) |held| {
            try writer.print("fact {s} {any}\n", .{ held.kind.name(), held.binding });
        }

        try writer.print("exact {}\n", .{exports_exact(semantic)});

        assert(writer.buffered().len > 0);

        return writer.buffered();
    }

    fn read_last(built: *const Built) View {
        const references = built.front.bindings().python.reference_slice();

        assert(references.len > 0);

        const node = references[references.len - 1].node;

        assert(node < built.front.node_count());

        return built.front.view_as(View, node);
    }
};

const description_bytes_max: u32 = 1 << 14;
const segment_count_max: u32 = 1 << 8;
const source_bytes_max: u32 = 1 << 12;

const capacity_test: Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 14,
    .node_count_max = 1 << 12,
    .semantic = .{
        .binding_count_max = 1 << 8,
        .fact_count_max = 1 << 8,
        .reference_count_max = 1 << 8,
        .scope_count_max = 1 << 8,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 12,
};

fn spelled(buffer: []u8, template: []const u8, compatible: bool) ![]const u8 {
    assert(buffer.len >= template.len * 3);
    assert(std.mem.countScalar(u8, template, '%') == 1);

    const marked = std.mem.findScalar(u8, template, '%').?;
    const shift: u21 = if (compatible) 0xfee0 else 0;

    return std.mem.print(buffer, "{s}{u}{s}", .{
        template[0..marked],
        template[marked + 1] + shift,
        template[marked + 2 ..],
    });
}

fn spellings_expect(templates: []const []const u8, version: PythonVersion) !void {
    assert(templates.len > 0);

    var built: Built = undefined;
    var described: [2][description_bytes_max]u8 = undefined;
    var sources: [2][source_bytes_max]u8 = undefined;

    try built.init();
    defer built.deinit();

    for (templates) |template| {
        errdefer std.debug.print("{s}\n", .{template});

        _ = try built.build(try spelled(&sources[0], template, false), version);

        const expected = try built.described(&described[0]);

        _ = try built.build(try spelled(&sources[1], template, true), version);

        try std.testing.expectEqualStrings(expected, try built.described(&described[1]));
    }
}

test "a compatibility spelling of a name binds and reads like the name itself" {
    const templates = [_][]const u8{
        "%a = 1\n__all__ = ['a']\n",
        "@%overload\ndef f(): ...\n\n\ndef f(): ...\n",
        "@typing.%overload\ndef f(): ...\n\n\ndef f(): ...\n",
        "a = 1\n__%all__ = ['a']\n",
        "a = 1\n__all__ = %list(['a'])\n",
        "a = 1\n__all__ = %tuple(['a'])\n",
        "class A:\n    def f(self):\n        return __%class__\n",
        "class A:\n    x = __%module__\n",
        "from %typing import cast\ncast('A', 1)\n",
        "from a import b as %b\n",
        "from typing import %cast\ncast('A', 1)\n",
        "from typing import Literal\nx: %Literal['A']\n",
        "from typing import TypeAlias\nx: %TypeAlias = 'A'\n",
        "from typing import cast\n%cast('A', 1)\n",
        "from typing import cast as c\n%c('A', 1)\n",
        "if %TYPE_CHECKING:\n    import a\n",
        "if typing.TYPE_%CHECKING:\n    import a\n",
        "import %typing\ntyping.cast('A', 1)\n",
        "import a as %a\n",
        "import mypy_extensions\nmypy_extensions.Arg(%type='A')\n",
        "import typing\n%typing.cast('A', 1)\n",
        "import typing\ntyping.%cast('A', 1)\n",
        "import typing\ntyping.NewType('B', %tp='A')\n",
        "import typing\ntyping.TypeAliasType('T', %value='A')\n",
        "import typing\ntyping.TypeAliasType('T', value=int, type_%params='A')\n",
        "import typing\ntyping.TypeVar('T', %bound='A')\n",
        "import typing\ntyping.TypeVar('T', %default='A')\n",
        "import typing\ntyping.cast(%typ='A', val=1)\n",
        "import typing\ntyping.cast(val=1, %typ='A')\n",
        "import typing\nx: typing.%Literal['A']\n",
        "import typing\nx: typing.%TypeAlias = 'A'\n",
        "x: %list['A']\n",
        "x: '(lambda %y: y)(1)'\n",
        "x: '(lambda: (%y := 1) + y)()'\n",
        "x: '[%y for y in z]'\n",
        "x: '[(lambda: (%y := 1) + y) for z in w]'\n",
    };

    try spellings_expect(&templates, .py310);
    try spellings_expect(&.{"class A[T]:\n    x = __type_%params__\n"}, .py312);
}

test "a private name mangles in its normalized form with the normalized class name" {
    const templates = [_][]const u8{
        "_A__%x = 1\n\n\nclass A:\n    y = __x\n",
        "_A__x = 1\n\n\nclass %A:\n    def f(self):\n        return __x\n",
        "_A__x = 1\n\n\nclass A:\n    def f(self):\n        return __%x\n",
        "_A__x = 1\n\n\nclass _%_A:\n    y = __x\n",
        "_A__x = 1\n\n\nclass A:\n    y = _%_x\n",
        "__x__ = 1\n\n\nclass A:\n    y = __x_%_\n",
        "class A:\n    __%x = 1\n    y = __x\n",
        "class A:\n    global __%x\n    __x = 1\n\n\nprint(_A__x)\n",
        "class A:\n    import __%x\n    y = __x\n",
    };

    try spellings_expect(&templates, .py310);
    try spellings_expect(&.{"class A[__%T]:\n    x: __T\n"}, .py312);

    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const semantic = try built.build(
        "_fi__fl = 1\n\n\nclass _\u{ff3f}\u{fb01}:\n    x = _\u{ff3f}\u{fb02}\n",
        .py310,
    );

    const reference = &semantic.reference_slice()[0];

    try std.testing.expectEqualStrings(
        "_fi__fl",
        spelling_of(semantic, built.front.source, reference),
    );

    try std.testing.expectEqual(0, reference.resolution.bound);
}

test "a match reads a module member spelled with a compatibility character" {
    const sources = [_][]const u8{
        "from typing import \u{ff33}elf\n\nprint(Self)\n",
        "from \u{ff54}yping import Self\n\nprint(Self)\n",
        "from typing_\u{ff45}xtensions import Self\n\nprint(Self)\n",
    };
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    for (sources) |source| {
        const semantic = try built.build(source, .py310);
        const read = built.read_last();
        const out = &built.out;

        try std.testing.expect(matches(
            semantic,
            &.{
                .member = "Self",
                .module = "typing",
                .source = source,
                .view = read,
            },
            out,
        ));
        try std.testing.expect(!matches(
            semantic,
            &.{
                .member = "elf",
                .module = "typing",
                .source = source,
                .view = read,
            },
            out,
        ));
        try std.testing.expect(!matches(
            semantic,
            &.{
                .member = "Self",
                .module = "os",
                .source = source,
                .view = read,
            },
            out,
        ));
    }

    const source = "import \u{ff54}yping\n\nprint(typing.Self)\n";
    const semantic = try built.build(source, .py310);
    const read = built.read_last().parent().?;

    try std.testing.expect(matches(
        semantic,
        &.{
            .member = "Self",
            .module = "typing",
            .source = source,
            .view = read,
        },
        &built.out,
    ));
}

test "a name that only ends like a typing name is not that name" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const literal = try built.build("from m import MyLiteral\n\nx: MyLiteral['A']\n", .py310);

    try std.testing.expectEqual(2, literal.reference_slice().len);

    const named = try built.build("@my_overload\ndef f(): ...\n\n\ndef f(): ...\n", .py310);

    try std.testing.expect(!named.at(0).extension.flags.overload);

    const grouped = try built.build("@(overload)\ndef f(): ...\n\n\ndef f(): ...\n", .py310);

    try std.testing.expect(grouped.at(0).extension.flags.overload);
}

test "a string in all names its binding only in the normalized form" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const normal = try built.build("\u{ff58} = 1\n__all__ = ['x']\n", .py310);

    try std.testing.expect(normal.at(0).extension.flags.export_explicit);
    try std.testing.expectEqual(0, normal.fact_slice()[0].binding.unwrap());

    const other = try built.build("x = 1\n__all__ = ['\u{ff58}']\n", .py310);

    try std.testing.expect(!other.at(0).extension.flags.export_explicit);
    try std.testing.expectEqual(null, other.fact_slice()[0].binding.unwrap());
}

test "a long identifier past 512 scalars binds and rejects duplicates under NFKC" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const tail: [600]u8 = @splat('a');
    const bound_source = "\u{fb01}" ++ tail ++ " = 1\nprint(fi" ++ tail ++ ")\n";
    const semantic = try built.build(bound_source, .py310);
    const read = semantic.reference_slice()[1];

    try std.testing.expectEqual(0, read.resolution.bound);

    const duplicate_parameter = "def f(\u{fb01}" ++ tail ++ ", fi" ++ tail ++ "):\n    pass\n";

    _ = try built.build(duplicate_parameter, .py314);

    try std.testing.expectEqual(1, python_checks_of(&built.front).len);
    try std.testing.expectEqual(.duplicate_parameter, python_checks_of(&built.front)[0].kind);

    const duplicate_type = "def f[\u{fb01}" ++ tail ++ ", fi" ++ tail ++ "]():\n    pass\n";

    _ = try built.build(duplicate_type, .py314);

    try std.testing.expectEqual(1, python_checks_of(&built.front).len);
    try std.testing.expectEqual(
        .type_parameter_duplicate,
        python_checks_of(&built.front)[0].kind,
    );

    const global_parameter = "def f(\u{fb01}" ++ tail ++ "):\n    global fi" ++ tail ++ "\n";

    _ = try built.build(global_parameter, .py314);

    try std.testing.expectEqual(1, python_checks_of(&built.front).len);
}

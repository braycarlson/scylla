const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a collapsed ellipsis body counts toward the header's width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f() -> (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "b | cccccccccccccccc): ...\n",
            .wanted = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccc" ++
                "cccccccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb | cccccccccccccccc): ...\n",
            .wanted = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccc" ++
                "ccccccccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccccc" ++
                "ccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccccccc" ++
                "cccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccc" ++
                "ccccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccccc" ++
                "ccccccc\n" ++
                "):\n" ++
                "    ...\n",
            .wanted = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccccc" ++
                "ccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccccccc" ++
                "cccccccc\n" ++
                "):\n" ++
                "    ...\n",
            .wanted = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccccccc" ++
                "cccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccc" ++
                "ccccccccc\n" ++
                "):\n" ++
                "    ...\n",
            .wanted = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccc" ++
                "ccccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccccccccccccc" ++
                "cc\n" ++
                "): ...  # c\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccccccccc" ++
                "ccc\n" ++
                "): ...  # c\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccccccccccc" ++
                "cccc\n" ++
                "): ...  # c\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccc" ++
                "ccccccccccc\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccc" ++
                "cccccccccccc\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccc" ++
                "ccccccccccccc\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb, ccc): ...\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb, ccc\n" ++
                "): ...\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb, ccc): ...\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb, ccc\n" ++
                "): ...\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb, ccc): ...\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb, ccc\n" ++
                "): ...\n",
        },
        .{
            .source = "while (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or" ++
                " cccccccccccccccccc): ...\n",
            .wanted = "while (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or cc" ++
                "cccccccccccccccc\n" ++
                "):\n" ++
                "    ...\n",
        },
        .{
            .source = "while (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb o" ++
                "r cccccccccccccccccc): ...\n",
            .wanted = "while (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or c" ++
                "ccccccccccccccccc\n" ++
                "):\n" ++
                "    ...\n",
        },
        .{
            .source = "while (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
                "or cccccccccccccccccc): ...\n",
            .wanted = "while (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or " ++
                "cccccccccccccccccc\n" ++
                "):\n" ++
                "    ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a collapsed ellipsis body counts toward any stub header's width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    runner.held.stub = true;

    const cases = [_]Case{
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccccc" ++
                "ccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cccccccc" ++
                "cccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "def f() -> (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccccccc" ++
                "ccccccccc\n" ++
                "): ...\n",
        },
        .{
            .source = "if (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or cc" ++
                "cccccccccccc): ...\n",
            .wanted = "if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or ccc" ++
                "ccccccccccc: ...\n",
        },
        .{
            .source = "if (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or c" ++
                "ccccccccccccc): ...\n",
            .wanted = "if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or cc" ++
                "cccccccccccc: ...\n",
        },
        .{
            .source = "if (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or " ++
                "cccccccccccccc): ...\n",
            .wanted = "if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb or c" ++
                "ccccccccccccc: ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb): ...\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb: ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb): ...\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb: ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb): ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ): ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized ellipsis body splits after its header" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    def method(self, first_argument: int, second_argument: str, third:" ++
                " bytes) -> None: (...)\n",
            .wanted = "class A:\n" ++
                "    def method(self, first_argument: int, second_argument: str, third:" ++
                " bytes) -> None: (\n" ++
                "        ...\n" ++
                "    )\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb): (...)\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb): (...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb): (...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb): (...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb): (...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb): (...)\n",
            .wanted = "def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb,\n" ++
                "): (...)\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb): (...)\n",
            .wanted = "def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb,\n" ++
                "): (...)\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb): (...)\n",
            .wanted = "def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb,\n" ++
                "): (...)\n",
        },
        .{
            .source = "async def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb): (...)\n",
            .wanted = "async def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb,\n" ++
                "): (...)\n",
        },
        .{
            .source = "async def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb): (...)\n",
            .wanted = "async def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb,\n" ++
                "): (...)\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb): (\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\n" ++
                "): (...)\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\n" ++
                "): (...)\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "): (...)\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb\n" ++
                "): (...)\n",
        },
        .{
            .source = "class A(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb):\n" ++
                "    (...)\n",
            .wanted = "class A(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb\n" ++
                "): (...)\n",
        },
        .{
            .source = "class A:\n" ++
                "    def get(self) -> tuple[Any, Any]: (...)  # Not implemented here, b" ++
                "ut expected to exist\n",
            .wanted = "class A:\n" ++
                "    def get(self) -> tuple[Any, Any]: (\n" ++
                "        ...\n" ++
                "    )  # Not implemented here, but expected to exist\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb): (  # c\n" ++
                "...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb): (  # c\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb): (  # c\n" ++
                "...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb): (  # c\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb): (  # c\n" ++
                "...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb): (  # c\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb): (  # c\n" ++
                "...)\n",
            .wanted = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb): (  # c\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb): (  # c\n" ++
                "...)\n",
            .wanted = "def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb,\n" ++
                "): (  # c\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb): (  # c\n" ++
                "...)\n",
            .wanted = "def f(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb,\n" ++
                "): (  # c\n" ++
                "    ...\n" ++
                ")\n",
        },
        .{
            .source = "def f(): (\n    # c\n    ...)\n",
            .wanted = "def f(): (\n    # c\n    ...\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a soft keyword takes a blank before the brackets that follow it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb): ...\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb:\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb): ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case ((bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb)): ...\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb:\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case ((bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb)): ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | c" ++
                "ccccccccccccccccccc): ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | ccc" ++
                "ccccccccccccccccc\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | " ++
                "cccccccccccccccccccc): ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | cc" ++
                "cccccccccccccccccc\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb | c):\n" ++
                "    case 1: ...\n",
            .wanted = "match bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb | c:\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb | c):\n" ++
                "    case 1: ...\n",
            .wanted = "match bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb | c:\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb | c):\n" ++
                "    case 1: ...\n",
            .wanted = "match bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb | c:\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb | c):\n" ++
                "    case 1: ...\n",
            .wanted = "match (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb | c\n" ++
                "):\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb | c):\n" ++
                "    case 1: ...\n",
            .wanted = "match (\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb | c\n" ++
                "):\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb:\n" ++
                "    case 1: ...\n",
            .wanted = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb:\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb:\n" ++
                "    case 1: ...\n",
            .wanted = "match (\n" ++
                "    -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb\n" ++
                "):\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb:\n" ++
                "    case 1: ...\n",
            .wanted = "match (\n" ++
                "    -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb\n" ++
                "):\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb:\n" ++
                "    case 1: ...\n",
            .wanted = "match (\n" ++
                "    -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb\n" ++
                "):\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
        .{
            .source = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb:\n" ++
                "    case 1: ...\n",
            .wanted = "match -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb:\n" ++
                "    case 1:\n" ++
                "        ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a capture pattern past the width takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb:\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb: ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb): ...\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb.c: ...\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb.c:\n" ++
                "        ...\n",
        },
        .{
            .source = "match x:\n    case _: ...\n",
            .wanted = "match x:\n    case _:\n        ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a guard drops redundant parentheses when it fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n    case x if (a | b): c\n",
            .wanted = "match x:\n    case x if a | b:\n        c\n",
        },
        .{
            .source = "match x:\n    case x if (y): c\n",
            .wanted = "match x:\n    case x if y:\n        c\n",
        },
        .{
            .source = "match x:\n    case x if (f(y)): c\n",
            .wanted = "match x:\n    case x if f(y):\n        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb)): c\n",
            .wanted = "match x:\n" ++
                "    case x if f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb)): c\n",
            .wanted = "match x:\n" ++
                "    case x if f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb)): c\n",
            .wanted = "match x:\n" ++
                "    case x if f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (f(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb)): c\n",
            .wanted = "match x:\n" ++
                "    case x if f(\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case x if (not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb): c\n",
            .wanted = "match x:\n" ++
                "    case x if (\n" ++
                "        not bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n    case x if (yield): c\n",
            .wanted = "match x:\n    case x if (yield):\n        c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a pattern is measured up to the bracket its guard opens" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb) if x: c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb if x:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb) if x: c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb if (\n" ++
                "        x\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb) if x: c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ) if x:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb) if f(x): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb if f(\n" ++
                "        x\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb) if f(x): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb) if f(x): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb) if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb if (\n" ++
                "        x and y\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb) if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb if (\n" ++
                "        x and y\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb) if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ) if x and y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb if (\n" ++
                "        x and y\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb if (\n" ++
                "        x and y\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ) if x and y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb if (x and y): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        a | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb\n" ++
                "    ) if x and y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case A(a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb) if (x | y): c\n",
            .wanted = "match x:\n" ++
                "    case A(\n" ++
                "        a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\n" ++
                "    ) if x | y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case A(a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb) if (x | y): c\n",
            .wanted = "match x:\n" ++
                "    case A(\n" ++
                "        a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\n" ++
                "    ) if x | y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case A(a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb) if (x | y): c\n",
            .wanted = "match x:\n" ++
                "    case A(\n" ++
                "        a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n" ++
                "    ) if x | y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case A(a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb) if (x | y): c\n",
            .wanted = "match x:\n" ++
                "    case A(\n" ++
                "        a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb\n" ++
                "    ) if x | y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case A(a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb) if (x | y): c\n",
            .wanted = "match x:\n" ++
                "    case A(\n" ++
                "        a, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb\n" ++
                "    ) if x | y:\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb.c\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb.c\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb.c\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb.c\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb.c\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb.c\n" ++
                "    ) if f(x):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb.c) if (f(x)): c\n",
            .wanted = "match x:\n" ++
                "    case bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb.c if (\n" ++
                "        f(x)\n" ++
                "    ):\n" ++
                "        c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

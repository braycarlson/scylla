const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../../stdx.zig").bounded.ArrayType;
const Children = @import("../../../syntax.zig").python.Children;
const Fixture = @import("fixture.zig");
const Semantic = @import("../../../syntax.zig").python.Semantic;
const Span = @import("../../../stdx.zig").bounded.Span;
const View = @import("../../../syntax.zig").python.View;
const matches = @import("../../../syntax.zig").python.semantic.matches;
const TypingQuery = struct {
    member: []const u8,
    source: []const u8,
};

pub const annotation_stack_max: u32 = 1 << 6;
const typing_modules = [_][]const u8{ "typing", "typing_extensions" };

const immutable_plain = [_][2][]const u8{
    .{ "builtins", "bool" },
    .{ "builtins", "bytes" },
    .{ "builtins", "complex" },
    .{ "builtins", "float" },
    .{ "builtins", "int" },
    .{ "builtins", "object" },
    .{ "builtins", "range" },
    .{ "builtins", "str" },
    .{ "collections.abc", "Sized" },
    .{ "typing", "LiteralString" },
    .{ "typing", "Sized" },
    .{ "typing_extensions", "LiteralString" },
    .{ "typing_extensions", "Sized" },
};

const immutable_generic = [_][2][]const u8{
    .{ "builtins", "frozendict" },
    .{ "builtins", "frozenset" },
    .{ "builtins", "tuple" },
    .{ "collections.abc", "ByteString" },
    .{ "collections.abc", "Callable" },
    .{ "collections.abc", "Collection" },
    .{ "collections.abc", "Container" },
    .{ "collections.abc", "Iterable" },
    .{ "collections.abc", "Mapping" },
    .{ "collections.abc", "Reversible" },
    .{ "collections.abc", "Sequence" },
    .{ "collections.abc", "Set" },
    .{ "typing", "AbstractSet" },
    .{ "typing", "ByteString" },
    .{ "typing", "Callable" },
    .{ "typing", "Collection" },
    .{ "typing", "Container" },
    .{ "typing", "FrozenSet" },
    .{ "typing", "Iterable" },
    .{ "typing", "Literal" },
    .{ "typing", "Mapping" },
    .{ "typing", "Never" },
    .{ "typing", "NoReturn" },
    .{ "typing", "Reversible" },
    .{ "typing", "Sequence" },
    .{ "typing", "Tuple" },
    .{ "typing_extensions", "AbstractSet" },
    .{ "typing_extensions", "Callable" },
    .{ "typing_extensions", "Collection" },
    .{ "typing_extensions", "Container" },
    .{ "typing_extensions", "FrozenSet" },
    .{ "typing_extensions", "Iterable" },
    .{ "typing_extensions", "Literal" },
    .{ "typing_extensions", "Mapping" },
    .{ "typing_extensions", "Never" },
    .{ "typing_extensions", "NoReturn" },
    .{ "typing_extensions", "Reversible" },
    .{ "typing_extensions", "Sequence" },
    .{ "typing_extensions", "Tuple" },
};

const mutable_calls = [_][2][]const u8{
    .{ "builtins", "dict" },
    .{ "builtins", "list" },
    .{ "builtins", "set" },
    .{ "collections", "Counter" },
    .{ "collections", "OrderedDict" },
    .{ "collections", "defaultdict" },
    .{ "collections", "deque" },
};

comptime {
    assert(immutable_plain.len == 13);
    assert(immutable_generic.len == 39);
    assert(mutable_calls.len == 7);
}

pub fn is_immutable_annotation(
    source: []const u8,
    semantic: *const Semantic,
    view: View,
    out: *ArrayType(Span),
    stack: *ArrayType(u32),
) error{Overflow}!bool {
    assert(stack.capacity() > 0);
    assert(view.index() < view.tree.count());
    assert(source.len <= std.math.maxInt(u32));

    stack.clear();

    try stack_push(stack, view.index());

    for (0..view.tree.count() + 1) |_| {
        const node = stack.pop() orelse return true;
        if (!try immutable_at(source, semantic, view.at(node), out, stack)) return false;
    }

    return false;
}

pub fn is_mutable_expression(
    source: []const u8,
    semantic: *const Semantic,
    view: View,
    out: *ArrayType(Span),
) bool {
    assert(view.index() < view.tree.count());
    assert(source.len <= std.math.maxInt(u32));

    switch (view.kind()) {
        .dict, .dict_comp, .list, .list_comp, .set, .set_comp => return true,
        .call => {},
        else => return false,
    }

    const callee = view.child_first() orelse return false;

    assert(callee.index() > view.index());

    for (mutable_calls) |path| {
        if (matches(
            semantic,
            &.{
                .member = path[1],
                .module = path[0],
                .source = source,
                .view = callee,
            },
            out,
        )) return true;
    }

    return false;
}

fn immutable_at(
    source: []const u8,
    semantic: *const Semantic,
    view: View,
    out: *ArrayType(Span),
    stack: *ArrayType(u32),
) error{Overflow}!bool {
    assert(stack.count() <= stack.capacity());
    assert(source.len <= std.math.maxInt(u32));
    assert(view.span().end() <= source.len);

    return switch (view.kind()) {
        .attribute, .name_node => immutable_name(source, semantic, view, out),
        .bin_op => immutable_union(view, stack),
        .constant => immutable_constant(view),
        .parenthesized => {
            try push_all(view.children(), stack);

            return true;
        },
        .subscript => immutable_subscript(source, semantic, view, out, stack),
        else => false,
    };
}

fn immutable_constant(view: View) bool {
    assert(view.kind() == .constant);

    const held = view.as_constant() orelse return false;
    return held.literal_class() == .none;
}

fn immutable_union(view: View, stack: *ArrayType(u32)) error{Overflow}!bool {
    assert(view.kind() == .bin_op);

    const operation = view.as_operation() orelse return false;
    var operators = operation.operator_tokens();
    const operator = operators.next() orelse return false;
    if (view.token_kind(operator) != .bar) return false;

    try push_all(view.children(), stack);

    return true;
}

fn immutable_subscript(
    source: []const u8,
    semantic: *const Semantic,
    view: View,
    out: *ArrayType(Span),
    stack: *ArrayType(u32),
) error{Overflow}!bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(view.span().end() <= source.len);

    const head = view.child_first() orelse return false;
    const slice = view.child_at(1) orelse return false;

    assert(view.kind() == .subscript);

    for (immutable_generic) |path| {
        if (matches(
            semantic,
            &.{
                .member = path[1],
                .module = path[0],
                .source = source,
                .view = head,
            },
            out,
        )) return true;
    }

    if (matches_typing(&.{ .member = "Union", .source = source }, semantic, head, out)) {
        if (slice.kind() == .tuple) {
            try push_all(slice.children(), stack);
        } else {
            try stack_push(stack, slice.index());
        }

        return true;
    }

    if (matches_typing(&.{ .member = "Optional", .source = source }, semantic, head, out)) {
        try stack_push(stack, slice.index());

        return true;
    }

    const query_annotated: TypingQuery = .{ .member = "Annotated", .source = source };
    if (!matches_typing(&query_annotated, semantic, head, out)) return false;
    if (slice.kind() != .tuple) return false;

    const first = slice.child_first() orelse return false;

    try stack_push(stack, first.index());

    return true;
}

fn matches_typing(
    query: *const TypingQuery,
    semantic: *const Semantic,
    head: View,
    out: *ArrayType(Span),
) bool {
    assert(out.capacity() > 0);
    assert(query.source.len <= std.math.maxInt(u32));
    assert(head.span().end() <= query.source.len);
    assert(query.member.len > 0);

    for (typing_modules) |module| {
        if (matches(
            semantic,
            &.{
                .member = query.member,
                .module = module,
                .source = query.source,
                .view = head,
            },
            out,
        )) return true;
    }

    return false;
}

fn immutable_name(
    source: []const u8,
    semantic: *const Semantic,
    view: View,
    out: *ArrayType(Span),
) bool {
    assert(out.capacity() > 0);
    assert(source.len <= std.math.maxInt(u32));
    assert(view.span().end() <= source.len);

    for (immutable_plain) |path| {
        if (matches(
            semantic,
            &.{
                .member = path[1],
                .module = path[0],
                .source = source,
                .view = view,
            },
            out,
        )) return true;
    }

    for (immutable_generic) |path| {
        if (matches(
            semantic,
            &.{
                .member = path[1],
                .module = path[0],
                .source = source,
                .view = view,
            },
            out,
        )) return true;
    }

    return false;
}

fn push_all(children: Children, stack: *ArrayType(u32)) error{Overflow}!void {
    var held = children;
    const child_count = held.count();
    const stack_count = stack.count();

    for (0..child_count) |_| {
        const child = held.next() orelse break;

        try stack_push(stack, child.index());
    }

    assert(stack.count() == stack_count + child_count);
}

fn stack_push(stack: *ArrayType(u32), node: u32) error{Overflow}!void {
    if (stack.full()) return error.Overflow;
    assert(node < std.math.maxInt(u32));

    stack.push(node);

    assert(stack.count() > 0);
}

fn annotated(source: []const u8) !bool {
    assert(source.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit();

    var stack: ArrayType(u32) = try .init(gpa, annotation_stack_max);
    defer stack.deinit(gpa);

    try fixture.build(source);

    const assign = fixture.view(fixture.first(.ann_assign).?).as_assign().?;
    const annotation = assign.annotation().?;

    return is_immutable_annotation(
        fixture.source,
        &fixture.semantic,
        annotation,
        &fixture.out,
        &stack,
    );
}

fn assigned(source: []const u8) !bool {
    assert(source.len <= std.math.maxInt(u32));

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const children = fixture.view(fixture.first(.assign).?).children();
    const value = children.last().?;

    return is_mutable_expression(fixture.source, &fixture.semantic, value, &fixture.out);
}

test "an immutable builtin reads as immutable" {
    try std.testing.expect(try annotated("held: int = 1\n"));
    try std.testing.expect(try annotated("held: str = \"text\"\n"));
    try std.testing.expect(try annotated("held: frozenset = frozenset()\n"));
    try std.testing.expect(try annotated("held: tuple = ()\n"));
    try std.testing.expect(!try annotated("held: list = []\n"));
    try std.testing.expect(!try annotated("held: dict = {}\n"));
}

test "a union and an optional carry their arguments" {
    try std.testing.expect(try annotated("import typing\nheld: typing.Optional[int] = None\n"));
    try std.testing.expect(try annotated("import typing\nheld: typing.Union[int, str] = 1\n"));
    try std.testing.expect(try annotated("import typing\nheld: typing.Union[int] = 1\n"));
    try std.testing.expect(!try annotated("import typing\nheld: typing.Union[list] = []\n"));
    try std.testing.expect(!try annotated("import typing\nheld: typing.Optional[list] = None\n"));
    try std.testing.expect(!try annotated("import typing\nheld: typing.Union[int, list] = 1\n"));

    const extension_optional = "import typing_extensions\n" ++
        "held: typing_extensions.Optional[int] = None\n";

    const extension_union = "import typing_extensions\n" ++
        "held: typing_extensions.Union[int, str] = 1\n";

    try std.testing.expect(try annotated(extension_optional));
    try std.testing.expect(try annotated(extension_union));
}

test "an annotated reads its first argument alone" {
    const typing_annotated = "import typing\nheld: typing.Annotated[int, list] = 1\n";
    const typing_list = "import typing\nheld: typing.Annotated[list, int] = []\n";

    const extensions = "import typing_extensions\n" ++
        "held: typing_extensions.Annotated[int, 1] = 1\n";

    try std.testing.expect(try annotated(typing_annotated));
    try std.testing.expect(!try annotated(typing_list));
    try std.testing.expect(try annotated(extensions));
}

test "an immutable generic passes whatever it is subscripted with" {
    const named = "from typing import Sequence\nheld: Sequence[list] = ()\n";
    const literal = "import typing\nheld: typing.Literal[\"one\"] = \"one\"\n";
    const tuple = "import typing\nheld: typing.Tuple[int, list] = (1, [])\n";
    const abstract = "import collections.abc\nheld: collections.abc.Sequence = ()\n";
    const callable = "from collections.abc import Callable\nheld: Callable[[int], int] = f\n";

    const extension_literal = "import typing_extensions\n" ++
        "held: typing_extensions.Literal[\"one\"] = \"one\"\n";

    const extension_string = "from typing_extensions import LiteralString\n" ++
        "held: LiteralString = \"one\"\n";

    try std.testing.expect(try annotated("import typing\nheld: typing.Sequence[int] = ()\n"));
    try std.testing.expect(try annotated(named));
    try std.testing.expect(try annotated(literal));
    try std.testing.expect(try annotated(tuple));
    try std.testing.expect(try annotated(abstract));
    try std.testing.expect(try annotated(callable));
    try std.testing.expect(try annotated(extension_literal));
    try std.testing.expect(try annotated(extension_string));
}

test "a final and a class var read as mutable the way ruff reads them" {
    try std.testing.expect(!try annotated("import typing\nheld: typing.Final[int] = 1\n"));
    try std.testing.expect(!try annotated("import typing\nheld: typing.ClassVar[int] = 1\n"));
}

test "a union written with a bar reads both sides" {
    try std.testing.expect(try annotated("held: int | str = 1\n"));
    try std.testing.expect(try annotated("held: int | None = 1\n"));
    try std.testing.expect(try annotated("held: None = None\n"));
    try std.testing.expect(!try annotated("held: int | list = 1\n"));
    try std.testing.expect(!try annotated("held: int + str = 1\n"));
}

test "each container literal reads as mutable" {
    try std.testing.expect(try assigned("held = []\n"));
    try std.testing.expect(try assigned("held = {}\n"));
    try std.testing.expect(try assigned("held = {1}\n"));
    try std.testing.expect(try assigned("held = [value for value in values]\n"));
    try std.testing.expect(!try assigned("held = ()\n"));
    try std.testing.expect(!try assigned("held = 1\n"));
}

test "each container constructor reads as mutable" {
    try std.testing.expect(try assigned("held = list()\n"));
    try std.testing.expect(try assigned("held = dict()\n"));

    const deferred = "import collections\nheld = collections.defaultdict(list)\n";

    try std.testing.expect(try assigned(deferred));
    try std.testing.expect(!try assigned("held = tuple()\n"));
    try std.testing.expect(!try assigned("held = read()\n"));
}

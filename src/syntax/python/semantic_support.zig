const std = @import("std");
const assert = std.debug.assert;
const Call = @import("ast.zig").Call;
const Kind = @import("kind.zig").Kind;
const Positions = @import("ast.zig").Positions;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const View = @import("ast.zig").View;
const identifier = @import("identifier.zig");
const literal = @import("literal.zig");
const none = @import("../semantic.zig").none;
const walk = @import("../tree.zig").walk;
const walk_from = @import("../tree.zig").walk_from;
const Tree = TreeType(Kind);

pub const Argument = struct {
    keyword: bool,
    name: ?[]const u8,
    ordinal: u32,
    positional: u32,
    positionals: u32,
};

pub const ArgumentPosition = struct {
    ordinal: u32,
    total: u32,
};

pub const BoundQuery = struct {
    spelled: []const u8,
    text: []const u8,
};

pub const Callable = enum {
    bool,
    cast,
    mypy_extension,
    named_tuple,
    new_type,
    type_alias_type,
    type_variable,
    typed_dictionary,
};

pub const ComprehensionChild = struct {
    below: ?View,
    child: View,
    construct: View,
};

pub const DebugRead = struct {
    is_load: bool,
    is_postponed: bool,
    node: u32,
};

pub const Delimiters = struct {
    close: Kind,
    open: Kind,
};

pub const Entry = enum {
    key,
    unpacked,
    value,
};

pub const JoinParts = struct {
    head: []const u8,
    tail: []const u8,
};

pub const LambdaChild = struct {
    child: View,
    lambda: View,
};

pub const LambdaTarget = struct {
    lambda: View,
    target: View,
};

pub const Located = struct {
    base: u32,
    origins: []const u32,
    relocated: ?u32,

    pub fn origin_at(located: *const Located, offset: u32) u32 {
        assert(offset < std.math.maxInt(u32));
        assert(located.origins.len <= std.math.maxInt(u32));

        if (located.origins.len == 0) {
            assert(located.base + offset < std.math.maxInt(u32));

            return located.base + offset;
        }

        return located.origins[offset];
    }

    pub fn span_of(located: *const Located, span: Span) ?Span {
        assert(located.origins.len <= std.math.maxInt(u32));
        assert(span.length <= std.math.maxInt(u32) - span.offset);

        if (located.origins.len == 0) return shifted(span, located.base);
        if (span.length == 0) return null;

        assert(located.relocated != null);
        assert(span.end() <= located.origins.len);

        const first = located.origins[span.offset];
        if (first == literal.origin_escaped) return null;

        for (located.origins[span.offset..span.end()], 0..) |origin, index| {
            if (origin != first + index) return null;
        }

        return .{ .offset = first, .length = span.length };
    }
};

pub const ModuleCheck = struct {
    module: []const u8,
    text: []const u8,
};

pub const Named = struct {
    name: Span,
    relocated: ?u32,
};

pub const Nested = struct {
    count: u32,
    pending: [annotation_nest_max]Pending,
    seen: u32,
};

pub const PathQuery = struct {
    path: []const u8,
    source: []const u8,
};

pub const Pending = struct {
    content: Span,
    relocated: ?u32,
};

pub const SimpleString = struct {
    decoded: []const u8,
    text: []const u8,
};

pub const Stores = struct {
    count: u32,
    spans: [annotation_store_max]Span,
};

pub const Subscripted = enum {
    annotated,
    generic,
    literal,
    typed_dictionary,
};

pub const Typed = enum {
    climb,
    literal,
    type,
    value,
};

pub const TypedAliasChild = struct {
    alias: View,
    child: View,
};

pub const VisitPair = struct {
    first: u32,
    second: u32,
};

pub const WalrusTarget = struct {
    target: View,
    walrus: View,
};

pub const annotation_depth_max: u32 = 1 << 6;
pub const annotation_nest_max: u32 = 1 << 4;
pub const annotation_store_max: u32 = 1 << 4;
pub const attribute_depth_max: u32 = 1 << 6;
pub const qualified_bytes_max: u32 = 1 << 8;
pub const located_source: Located = .{ .base = 0, .origins = &.{}, .relocated = null };

pub const callable_names = std.StaticStringMap(Callable).initComptime(.{
    .{ "_typeshed.NamedTuple", .named_tuple },
    .{ "_typeshed.NewType", .new_type },
    .{ "_typeshed.TypeAliasType", .type_alias_type },
    .{ "_typeshed.TypeVar", .type_variable },
    .{ "_typeshed.TypedDict", .typed_dictionary },
    .{ "_typeshed.cast", .cast },
    .{ "builtins.bool", .bool },
    .{ "mypy_extensions.Arg", .mypy_extension },
    .{ "mypy_extensions.DefaultArg", .mypy_extension },
    .{ "mypy_extensions.DefaultNamedArg", .mypy_extension },
    .{ "mypy_extensions.KwArg", .mypy_extension },
    .{ "mypy_extensions.NamedArg", .mypy_extension },
    .{ "mypy_extensions.VarArg", .mypy_extension },
    .{ "typing.NamedTuple", .named_tuple },
    .{ "typing.NewType", .new_type },
    .{ "typing.TypeAliasType", .type_alias_type },
    .{ "typing.TypeVar", .type_variable },
    .{ "typing.TypedDict", .typed_dictionary },
    .{ "typing.cast", .cast },
    .{ "typing_extensions.NamedTuple", .named_tuple },
    .{ "typing_extensions.NewType", .new_type },
    .{ "typing_extensions.TypeAliasType", .type_alias_type },
    .{ "typing_extensions.TypeVar", .type_variable },
    .{ "typing_extensions.TypedDict", .typed_dictionary },
    .{ "typing_extensions.cast", .cast },
});

pub const subscript_names = std.StaticStringMap(Subscripted).initComptime(.{
    .{ "builtins.dict", .generic },
    .{ "builtins.frozenset", .generic },
    .{ "builtins.list", .generic },
    .{ "builtins.set", .generic },
    .{ "builtins.tuple", .generic },
    .{ "builtins.type", .generic },
    .{ "collections.ChainMap", .generic },
    .{ "collections.Counter", .generic },
    .{ "collections.OrderedDict", .generic },
    .{ "collections.abc.AsyncGenerator", .generic },
    .{ "collections.abc.AsyncIterable", .generic },
    .{ "collections.abc.AsyncIterator", .generic },
    .{ "collections.abc.Awaitable", .generic },
    .{ "collections.abc.ByteString", .generic },
    .{ "collections.abc.Callable", .generic },
    .{ "collections.abc.Collection", .generic },
    .{ "collections.abc.Container", .generic },
    .{ "collections.abc.Coroutine", .generic },
    .{ "collections.abc.Generator", .generic },
    .{ "collections.abc.ItemsView", .generic },
    .{ "collections.abc.Iterable", .generic },
    .{ "collections.abc.Iterator", .generic },
    .{ "collections.abc.KeysView", .generic },
    .{ "collections.abc.Mapping", .generic },
    .{ "collections.abc.MappingView", .generic },
    .{ "collections.abc.MutableMapping", .generic },
    .{ "collections.abc.MutableSequence", .generic },
    .{ "collections.abc.MutableSet", .generic },
    .{ "collections.abc.Reversible", .generic },
    .{ "collections.abc.Sequence", .generic },
    .{ "collections.abc.Set", .generic },
    .{ "collections.abc.ValuesView", .generic },
    .{ "collections.defaultdict", .generic },
    .{ "collections.deque", .generic },
    .{ "contextlib.AbstractAsyncContextManager", .generic },
    .{ "contextlib.AbstractContextManager", .generic },
    .{ "re.Match", .generic },
    .{ "re.Pattern", .generic },
    .{ "typing.AbstractSet", .generic },
    .{ "typing.Annotated", .annotated },
    .{ "typing.AsyncContextManager", .generic },
    .{ "typing.AsyncGenerator", .generic },
    .{ "typing.AsyncIterator", .generic },
    .{ "typing.Awaitable", .generic },
    .{ "typing.BinaryIO", .generic },
    .{ "typing.ByteString", .generic },
    .{ "typing.Callable", .generic },
    .{ "typing.ChainMap", .generic },
    .{ "typing.ClassVar", .generic },
    .{ "typing.Collection", .generic },
    .{ "typing.Concatenate", .generic },
    .{ "typing.Container", .generic },
    .{ "typing.ContextManager", .generic },
    .{ "typing.Coroutine", .generic },
    .{ "typing.Counter", .generic },
    .{ "typing.DefaultDict", .generic },
    .{ "typing.Deque", .generic },
    .{ "typing.Dict", .generic },
    .{ "typing.Final", .generic },
    .{ "typing.FrozenSet", .generic },
    .{ "typing.Generator", .generic },
    .{ "typing.Generic", .generic },
    .{ "typing.IO", .generic },
    .{ "typing.ItemsView", .generic },
    .{ "typing.Iterable", .generic },
    .{ "typing.Iterator", .generic },
    .{ "typing.KeysView", .generic },
    .{ "typing.List", .generic },
    .{ "typing.Literal", .literal },
    .{ "typing.Mapping", .generic },
    .{ "typing.Match", .generic },
    .{ "typing.MutableMapping", .generic },
    .{ "typing.MutableSequence", .generic },
    .{ "typing.MutableSet", .generic },
    .{ "typing.Optional", .generic },
    .{ "typing.OrderedDict", .generic },
    .{ "typing.Pattern", .generic },
    .{ "typing.Reversible", .generic },
    .{ "typing.Sequence", .generic },
    .{ "typing.Set", .generic },
    .{ "typing.TextIO", .generic },
    .{ "typing.Tuple", .generic },
    .{ "typing.Type", .generic },
    .{ "typing.TypeGuard", .generic },
    .{ "typing.TypedDict", .typed_dictionary },
    .{ "typing.Union", .generic },
    .{ "typing.Unpack", .generic },
    .{ "typing.ValuesView", .generic },
    .{ "typing.io.BinaryIO", .generic },
    .{ "typing.io.IO", .generic },
    .{ "typing.io.TextIO", .generic },
    .{ "typing.re.Match", .generic },
    .{ "typing.re.Pattern", .generic },
    .{ "typing_extensions.Annotated", .annotated },
    .{ "typing_extensions.AsyncContextManager", .generic },
    .{ "typing_extensions.AsyncGenerator", .generic },
    .{ "typing_extensions.AsyncIterable", .generic },
    .{ "typing_extensions.AsyncIterator", .generic },
    .{ "typing_extensions.Awaitable", .generic },
    .{ "typing_extensions.ChainMap", .generic },
    .{ "typing_extensions.ClassVar", .generic },
    .{ "typing_extensions.Concatenate", .generic },
    .{ "typing_extensions.ContextManager", .generic },
    .{ "typing_extensions.Coroutine", .generic },
    .{ "typing_extensions.Counter", .generic },
    .{ "typing_extensions.DefaultDict", .generic },
    .{ "typing_extensions.Deque", .generic },
    .{ "typing_extensions.Literal", .literal },
    .{ "typing_extensions.Type", .generic },
    .{ "typing_extensions.TypedDict", .typed_dictionary },
    .{ "weakref.WeakKeyDictionary", .generic },
    .{ "weakref.WeakSet", .generic },
    .{ "weakref.WeakValueDictionary", .generic },
});

pub fn alias_name(alias: View) ?Span {
    assert(alias.node < alias.tree.count());

    var positions = alias.positions_of(.identifier);
    const first: ?Span = if (positions.next()) |position| alias.token_at(position).span() else null;
    const cast = alias.as_alias() orelse return first;
    const position = cast.asname_token() orelse return first;

    assert(position > alias.token_start());
    assert(position < alias.token_end());

    return alias.token_at(position).span();
}

pub fn annotation_names_of(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    text: []const u8,
    located: *const Located,
    found: []Named,
) ?u32 {
    assert(raw.len <= std.math.maxInt(u32));
    assert(text.len <= std.math.maxInt(u32));
    assert(located.origins.len <= std.math.maxInt(u32));

    var total: u32 = 0;
    var steps = walk(Tree, tree);

    assert(tree.count() > 0);
    assert(tokens.len <= std.math.maxInt(u32));
    assert(found.len <= annotation_depth_max);

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        const inner = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        if (tree.kind_at(inner) != .name_node) continue;
        if (bound_inside(View.init(tree, tokens, raw, inner), text)) continue;

        const name = located.span_of(tree.at(inner).span(Token, tokens)) orelse continue;

        if (total == found.len) return null;

        found[total] = .{ .name = name, .relocated = located.relocated };
        total += 1;
    }

    assert(total <= found.len);

    return total;
}

pub fn annotation_stores_of(
    root: View,
    text: []const u8,
    located: *const Located,
    stores: *Stores,
) void {
    assert(root.node < root.tree.count());
    assert(text.len <= std.math.maxInt(u32));
    assert(located.origins.len <= std.math.maxInt(u32));

    var steps = walk_from(Tree, root.tree, root.index());

    assert(stores.count <= annotation_store_max);

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        const inner = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        if (root.tree.kind_at(inner) != .named_expr) continue;

        const walrus = root.at(inner);
        const target = walrus.child_first() orelse continue;
        if (target.kind() != .name_node) continue;
        if (lambda_reads(&.{ .target = target, .walrus = walrus }, text)) continue;

        const name = located.span_of(target.span()) orelse continue;

        if (stores.count == annotation_store_max) return;

        stores.spans[stores.count] = name;
        stores.count += 1;
    }
}

pub fn argument_sole(call: Call, position: ArgumentPosition) ?View {
    assert(position.ordinal < position.total);
    assert(call.view.kind() == .call);

    var keywords = call.keywords();
    var arguments = call.arguments();
    var found: ?View = null;
    var count: u32 = 0;

    if (keywords.next() != null) return null;

    for (0..call.view.tree.count()) |_| {
        const argument = arguments.next() orelse break;
        if (argument.kind() == .starred) return null;
        if (count == position.ordinal) found = argument;

        count += 1;
    }

    if (count != position.total) return null;

    assert(found != null);

    return found;
}

pub fn attribute_name(source: []const u8, attribute: View) ?[]const u8 {
    assert(attribute.kind() == .attribute);
    assert(attribute.span().end() <= source.len);

    var positions = attribute.positions_of(.identifier);
    var last: ?u32 = null;

    for (0..attribute.raw.len + 1) |_| {
        last = positions.next() orelse break;
    }

    const position = last orelse return null;

    assert(position >= attribute.token_start());

    return attribute.token_at(position).text(source);
}

pub fn bare(view: View) View {
    assert(view.node < view.tree.count());

    var current = view;

    for (0..view.tree.count()) |_| {
        if (current.kind() != .parenthesized) break;

        current = current.child_first() orelse break;
    }

    assert(current.kind() != .parenthesized or current.child_first() == null);

    return current;
}

pub fn between(held: View, delimiters: Delimiters) Span {
    assert(held.node < held.tree.count());
    assert(delimiters.open != delimiters.close);

    var positions = held.positions();
    var started = false;
    var first = Span.empty;
    var last = Span.empty;

    for (0..held.raw.len + 1) |_| {
        const position = positions.next() orelse break;
        const kind = held.token_kind(position);
        if (kind == delimiters.close) break;

        if (kind == delimiters.open) {
            started = true;

            continue;
        }

        if (!started) continue;

        const span = held.token_at(position).span();

        if (span_empty(first)) first = span;

        last = span;
    }

    if (span_empty(first)) return Span.empty;

    assert(last.end() >= first.offset);

    return .{ .offset = first.offset, .length = last.end() - first.offset };
}

pub fn bound_inside(name: View, text: []const u8) bool {
    assert(name.kind() == .name_node);
    assert(text.len <= std.math.maxInt(u32));

    const spelled = name.text(text);
    const query: BoundQuery = .{ .spelled = spelled, .text = text };
    var below: ?View = null;
    var child = name;
    var targeted = true;

    for (0..annotation_depth_max) |_| {
        const parent = child.parent() orelse return false;

        switch (parent.kind()) {
            .comprehension, .named_expr => {
                if (targeted) {
                    const target = parent.child_first() orelse return false;
                    if (target.index() == child.index()) return true;
                }
            },
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                const views: ComprehensionChild = .{
                    .below = below,
                    .child = child,
                    .construct = parent,
                };

                if (comprehension_binds(&views, &query)) return true;
            },
            .lambda => {
                if (lambda_binds(&.{ .child = child, .lambda = parent }, &query)) return true;
            },
            else => {},
        }

        switch (parent.kind()) {
            .list, .parenthesized, .starred, .tuple => {},
            else => targeted = false,
        }

        below = child;
        child = parent;
    }

    return false;
}

pub fn comprehension_binds(views: *const ComprehensionChild, query: *const BoundQuery) bool {
    assert(views.construct.node < views.construct.tree.count());
    assert(views.child.node < views.child.tree.count());
    assert(query.spelled.len <= std.math.maxInt(u32));
    assert(query.text.len <= std.math.maxInt(u32));
    if (views.below) |held| assert(held.node < held.tree.count());

    var clauses = views.construct.children_of(.comprehension);
    var first = true;

    for (0..views.construct.tree.count()) |_| {
        const clause = clauses.next() orelse break;
        const target = clause.child_first() orelse continue;
        defer first = false;

        if (first) {
            if (clause.index() == views.child.index()) {
                const iterable = clause.child_at(1) orelse return false;
                const held = views.below orelse return false;
                if (held.index() == iterable.index()) return false;
            }
        }

        if (names_spelled(target, query)) return true;
    }

    return false;
}

pub fn dictionary_entry(entry: View) Entry {
    assert(entry.node < entry.tree.count());

    var before = entry.token_start();
    var after = entry.token_end();

    assert(before < after);
    assert(after <= entry.raw.len);

    for (0..entry.raw.len) |_| {
        if (before == 0) break;

        before -= 1;

        if (entry.raw[before] != .comment) break;
    }

    if (before < entry.token_start()) {
        if (entry.raw[before] == .star_star) return .unpacked;
    }

    for (0..entry.raw.len) |_| {
        if (after >= entry.raw.len) return .value;
        if (entry.raw[after] != .comment) break;

        after += 1;
    }

    if (after >= entry.raw.len) return .value;
    return if (entry.raw[after] == .colon) .key else .value;
}

pub fn exported_value(statement: View, kind: Kind) ?View {
    assert(statement.node < statement.tree.count());
    assert(kind.is_node());

    var children = statement.children();
    var last: ?View = null;
    var count: u32 = 0;

    for (0..statement.tree.count()) |_| {
        const child = children.next() orelse break;

        last = child;
        count += 1;
    }

    const owed: u32 = if (kind == .ann_assign) 3 else 2;
    if (count < owed) return null;
    return last;
}

pub fn expression_root(tree: *const Tree, tokens: []const Token, raw: []const Kind) ?u32 {
    if (tree.count() == 0) return null;
    assert(tokens.len <= std.math.maxInt(u32));
    assert(raw.len <= std.math.maxInt(u32));

    const module = View.init(tree, tokens, raw, 0);
    var statements = module.children();
    const statement = statements.next() orelse return null;

    if (statements.next() != null) return null;
    if (statement.kind() != .expr) return null;

    const expression = statement.child_first() orelse return null;

    assert(expression.index() > statement.index());

    return expression.index();
}

pub fn forwards(check: *const ModuleCheck) bool {
    assert(check.module.len > 0);
    assert(check.text.len <= std.math.maxInt(u32));

    if (identifier.equal(check.text, check.module)) return true;
    return std.mem.eql(u8, check.module, "typing") and
        identifier.equal(check.text, "typing_extensions");
}

pub fn is_annotation_target(tree: *const Tree, node: u32) bool {
    if (node >= tree.count()) return false;
    if (tree.kind_at(node) != .name_node) return false;

    const parent = tree.parent_of(node) orelse return false;

    assert(parent < node);

    if (tree.kind_at(parent) != .ann_assign) return false;
    return tree.child_first_of(parent) == node;
}

pub fn is_augmented_target(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    var child = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;

        switch (tree.kind_at(parent)) {
            .parenthesized => child = parent,
            .aug_assign => return tree.child_first_of(parent) == child,
            else => return false,
        }
    }

    return false;
}

pub fn is_debug_folded(tree: *const Tree, version: PythonVersion, read: DebugRead) bool {
    assert(read.node < tree.count());
    assert(version.at_least(.py38));

    const refused = version == .py38 or version.at_least(.py314);

    if (!read.is_load) return refused;
    if (is_augmented_target(tree, read.node)) return refused;
    if (version.at_least(.py314)) return !is_pattern_constant(tree, read.node);
    if (version.at_least(.py310)) return true;

    const is_postponed = version == .py39 and read.is_postponed;

    return !is_postponed and !is_named_expression_part(tree, read.node);
}

fn is_named_expression_part(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    var child = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;

        assert(parent < child);

        if (tree.kind_at(parent) == .named_expr) return true;

        child = parent;
    }

    return false;
}

fn is_pattern_constant(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    var child = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;

        assert(parent < child);

        switch (tree.kind_at(parent)) {
            .attribute => child = parent,
            .match_mapping, .match_value => return true,
            else => return false,
        }
    }

    return false;
}

pub fn is_visited_before(tree: *const Tree, version: PythonVersion, pair: VisitPair) bool {
    assert(pair.first < tree.count());
    assert(pair.second < tree.count());

    if (pair.first == pair.second) return false;
    if (version.at_least(.py313)) return pair.first < pair.second;

    var child_low = @min(pair.first, pair.second);
    var child_high = @max(pair.first, pair.second);
    var lca: u32 = none;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child_high) orelse return pair.first < pair.second;
        if (parent == child_low) return pair.first < pair.second;

        if (parent < child_low) {
            lca = parent;

            break;
        }

        child_high = parent;
    }

    if (lca == none) return pair.first < pair.second;

    switch (tree.kind_at(lca)) {
        .@"try", .try_star => {},
        else => return pair.first < pair.second,
    }

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child_low) orelse return pair.first < pair.second;
        if (parent == lca) break;

        child_low = parent;
    }

    const swapped = tree.kind_at(child_low) == .except_handler and
        tree.kind_at(child_high) == .else_clause;

    return (pair.first < pair.second) != swapped;
}

pub fn joined(buffer: *[qualified_bytes_max]u8, parts: *const JoinParts) ?u32 {
    assert(parts.head.len <= std.math.maxInt(u32));
    assert(parts.tail.len <= std.math.maxInt(u32));

    if (parts.head.len == 0) return null;

    const first = identifier.written(parts.head, buffer) orelse return null;
    const middle: u32 = @intCast(first.len);

    assert(middle <= buffer.len);

    if (parts.tail.len == 0) return middle;
    if (middle == buffer.len) return null;

    const second = identifier.written(parts.tail, buffer[middle + 1 ..]) orelse return null;
    const length = middle + 1 + @as(u32, @intCast(second.len));

    buffer[middle] = '.';

    assert(length <= buffer.len);

    return length;
}

pub fn lambda_binds(views: *const LambdaChild, query: *const BoundQuery) bool {
    assert(views.lambda.node < views.lambda.tree.count());
    assert(query.spelled.len <= std.math.maxInt(u32));
    assert(query.text.len <= std.math.maxInt(u32));

    var children = views.lambda.children();
    var last: ?View = null;

    for (0..views.lambda.tree.count()) |_| {
        last = children.next() orelse break;
    }

    const body = last orelse return false;
    if (body.index() != views.child.index()) return false;

    var parameters = views.lambda.children_of(.arg);

    for (0..views.lambda.tree.count()) |_| {
        const parameter = parameters.next() orelse break;
        const position = parameter.token_first(.identifier) orelse continue;

        if (identifier.equal(parameter.token_at(position).text(query.text), query.spelled)) {
            return true;
        }
    }

    return walrus_spelled(body, query);
}

pub fn lambda_reads(views: *const WalrusTarget, text: []const u8) bool {
    assert(views.walrus.kind() == .named_expr);
    assert(views.target.node < views.target.tree.count());
    assert(text.len <= std.math.maxInt(u32));

    const query: BoundQuery = .{ .spelled = views.target.text(text), .text = text };
    var held = views.walrus;

    for (0..annotation_depth_max) |_| {
        const parent = held.parent() orelse return false;

        if (parent.kind() == .lambda) {
            return names_read(&.{ .lambda = parent, .target = views.target }, &query);
        }

        held = parent;
    }

    return false;
}

pub fn listed_of(source: []const u8, call: View) ?View {
    assert(source.len <= std.math.maxInt(u32));
    assert(call.span().end() <= source.len);

    const held = call.as_call() orelse return null;
    var callee = held.callee() orelse return null;
    if (callee.kind() == .subscript) callee = callee.child_first() orelse return null;
    if (callee.kind() != .name_node) return null;

    const name = callee.text(source);

    if (!identifier.equal(name, "list")) {
        if (!identifier.equal(name, "tuple")) return null;
    }

    var keywords = held.keywords();
    if (keywords.next() != null) return null;

    var arguments = held.arguments();
    const argument = arguments.next() orelse return null;

    if (arguments.next() != null) return null;

    const inner = bare(argument);

    return switch (inner.kind()) {
        .list, .set, .tuple => inner,
        else => null,
    };
}

pub fn may_have_block(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .async_for,
        .async_function_def,
        .async_with,
        .class_def,
        .else_clause,
        .except_handler,
        .finally_clause,
        .@"for",
        .function_def,
        .@"if",
        .match_case,
        .@"try",
        .try_star,
        .@"while",
        .with,
        => true,
        else => false,
    };

    if (kind == .tuple) assert(!result);
    if (kind == .function_def) assert(result);

    return result;
}

pub fn name_last(source: []const u8, expression: View) ?[]const u8 {
    assert(expression.span().end() <= source.len);

    return switch (expression.kind()) {
        .attribute => attribute_name(source, expression),
        .name_node => expression.text(source),
        else => null,
    };
}

pub fn names_read(views: *const LambdaTarget, query: *const BoundQuery) bool {
    assert(views.lambda.kind() == .lambda);
    assert(views.target.node < views.target.tree.count());
    assert(query.spelled.len <= std.math.maxInt(u32));
    assert(query.text.len <= std.math.maxInt(u32));

    var steps = walk_from(Tree, views.lambda.tree, views.lambda.index());

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        const inner = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        if (inner == views.target.index()) continue;
        if (views.lambda.tree.kind_at(inner) != .name_node) continue;
        if (identifier.equal(views.lambda.at(inner).text(query.text), query.spelled)) return true;
    }

    return false;
}

pub fn names_spelled(target: View, query: *const BoundQuery) bool {
    assert(target.node < target.tree.count());
    assert(query.text.len <= std.math.maxInt(u32));

    var steps = walk_from(Tree, target.tree, target.index());

    assert(query.spelled.len > 0);

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        const inner = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        if (target.tree.kind_at(inner) != .name_node) continue;
        if (identifier.equal(target.at(inner).text(query.text), query.spelled)) return true;
    }

    return false;
}

pub fn opens_a_scope(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .async_function_def,
        .class_def,
        .dict_comp,
        .function_def,
        .generator_exp,
        .lambda,
        .list_comp,
        .set_comp,
        .type_alias,
        => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (kind == .block) assert(!result);

    return result;
}

pub fn path_is(segments: []const Span, query: *const PathQuery) bool {
    assert(query.source.len <= std.math.maxInt(u32));
    assert(query.path.len > 0);

    var buffer: [identifier.bytes_max]u8 = undefined;
    var rest = query.path;

    assert(segments.len <= attribute_depth_max);

    for (segments, 0..) |span, index| {
        if (index > 0) {
            if (!std.mem.startsWith(u8, rest, ".")) return false;

            rest = rest[1..];
        }

        const text = identifier.normalized(span.text(query.source), &buffer);
        if (!std.mem.startsWith(u8, rest, text)) return false;

        rest = rest[text.len..];
    }

    return rest.len == 0;
}

pub fn plain_string(held: View, text: []const u8) bool {
    assert(held.node < held.tree.count());
    assert(text.len <= std.math.maxInt(u32));

    const total = positions_total(held.positions());
    var positions = held.positions();

    if (held.as_constant() == null) return false;
    if (total == 0) return false;

    for (0..total) |_| {
        const position = positions.next() orelse return false;
        if (held.token_kind(position) != .string_plain) return false;

        const prefix = literal.prefix_of(held.token_at(position).text(text));
        if (prefix.bytes) return false;
        if (prefix.format) return false;
        if (prefix.template) return false;
    }

    return true;
}

pub fn position_last(positions: Positions) ?u32 {
    var rest = positions;
    var found: ?u32 = null;

    assert(rest.limit <= rest.raw.len);

    for (0..rest.raw.len + 1) |_| {
        found = rest.next() orelse break;
    }

    if (found) |position| assert(position < rest.limit);

    return found;
}

pub fn positions_total(positions: Positions) u32 {
    var rest = positions;
    var total: u32 = 0;

    assert(rest.limit <= rest.raw.len);

    for (0..rest.raw.len + 1) |_| {
        if (rest.next() == null) break;

        total += 1;
    }

    assert(total <= rest.limit);

    return total;
}

pub fn relocation_of(named: Named) ?u16 {
    assert(named.name.length <= std.math.maxInt(u32) - named.name.offset);

    const relocated = named.relocated orelse return 0;

    assert(relocated < named.name.offset);

    return std.math.cast(u16, named.name.offset - relocated);
}

pub fn shifted(span: Span, base: u32) Span {
    assert(span.end() <= std.math.maxInt(u32) - base);

    return .{ .offset = span.offset + base, .length = span.length };
}

pub fn simple_content(string: View, input: *const SimpleString) ?Span {
    assert(string.node < string.tree.count());
    assert(input.text.len <= std.math.maxInt(u32));

    var positions = string.positions();
    if (positions_total(string.positions()) != 1) return null;

    const position = positions.next() orelse return null;
    const token = string.token_at(position).span();
    const shape = literal.shape_of(token.text(input.text), token.offset) orelse return null;

    assert(shape.content.end() <= token.end());

    const pair: literal.TranslatedPair = .{
        .content = shape.content.text(input.text),
        .value = input.decoded,
    };

    if (!literal.translated_equal(&pair)) return null;
    return shape.content;
}

pub fn span_empty(span: Span) bool {
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    const result = span.offset == 0 and span.length == 0;

    if (result) assert(span.end() == 0);
    if (span.length > 0) assert(!result);

    return result;
}

pub fn statement_owner(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());
    assert(tree.count() > 0);

    var held = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return 0;

        if (tree.kind_at(held) == .block) {
            switch (tree.kind_at(parent)) {
                .async_function_def, .class_def, .function_def => return parent,
                else => {},
            }
        }

        held = parent;
    }

    return 0;
}

pub fn submodule(alias: View) bool {
    assert(alias.kind() == .alias);

    if (alias.as_alias()) |cast| {
        if (cast.asname_token() != null) return false;
    }

    const identifiers = positions_total(alias.positions_of(.identifier));

    assert(identifiers <= alias.token_end() - alias.token_start());

    return identifiers > 1;
}

pub fn typed_alias(views: *const TypedAliasChild) Typed {
    assert(views.alias.kind() == .type_alias);
    assert(views.child.node < views.child.tree.count());

    var children = views.alias.children();
    var last: ?View = null;

    for (0..views.alias.tree.count()) |_| {
        last = children.next() orelse break;
    }

    const value = last orelse return .value;
    return typed_if(value.index() == views.child.index());
}

pub fn typed_dictionary_entry(holder: View, path: []const u32, unpacked: Typed) Typed {
    assert(holder.node < holder.tree.count());
    assert(path.len > 0);

    const slot = unwrapped(holder, path, path.len - 1);
    const dictionary = holder.at(path[slot]);

    if (dictionary.kind() != .dict) return .value;
    if (slot == 0) return .value;

    return switch (dictionary_entry(holder.at(path[slot - 1]))) {
        .key => .value,
        .unpacked => unpacked,
        .value => .type,
    };
}

pub fn typed_if(condition: bool) Typed {
    return if (condition) .type else .value;
}

pub fn typed_metadata(subscript: View, path: []const u32) Typed {
    assert(subscript.kind() == .subscript);
    assert(path.len <= std.math.maxInt(u32));

    const slot = unwrapped(subscript, path, path.len - 1);
    const slice = subscript.at(path[slot]);

    if (slice.kind() != .tuple) return .climb;
    if (slot == 0) return .value;

    const first = slice.child_first() orelse return .value;
    return typed_if(first.index() == path[slot - 1]);
}

pub fn typed_named_entry(call: View, path: []const u32, argument: *const Argument) Typed {
    assert(argument.keyword);
    assert(path.len > 0);
    assert(call.node < call.tree.count());

    if (argument.name != null) return .type;
    if (path.len < 2) return .value;
    return typed_dictionary_entry(call, path[0 .. path.len - 1], .value);
}

pub fn typed_named_fields(call: View, path: []const u32) Typed {
    assert(call.kind() == .call);
    assert(path.len <= std.math.maxInt(u32));

    const slot = unwrapped(call, path, path.len - 1);
    const fields = call.at(path[slot]);

    switch (fields.kind()) {
        .list, .tuple => {},
        else => return .value,
    }

    if (slot == 0) return .value;

    const inner = unwrapped(call, path, slot - 1);
    const field = call.at(path[inner]);

    switch (field.kind()) {
        .list, .tuple => {},
        else => return .value,
    }

    if (inner == 0) return .value;

    var parts = field.children();
    const first = parts.next() orelse return .value;
    const second = parts.next() orelse return .value;

    if (parts.next() != null) return .value;

    assert(first.index() < second.index());

    return typed_if(path[inner - 1] == second.index());
}

pub fn typed_through(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .attribute,
        .await,
        .bin_op,
        .bool_op,
        .compare,
        .comprehension,
        .dict,
        .dict_comp,
        .formatted_value,
        .generator_exp,
        .if_exp,
        .joined_str,
        .keyword,
        .lambda,
        .list,
        .list_comp,
        .named_expr,
        .parenthesized,
        .set,
        .set_comp,
        .slice,
        .starred,
        .tuple,
        .unary_op,
        .yield,
        .yield_from,
        => true,
        else => false,
    };
}

pub fn unwrapped(holder: View, path: []const u32, top: usize) usize {
    assert(holder.node < holder.tree.count());
    assert(top < path.len);

    var slot = top;

    for (0..path.len) |_| {
        if (slot == 0) break;
        if (holder.at(path[slot]).kind() != .parenthesized) break;

        slot -= 1;
    }

    assert(slot <= top);

    return slot;
}

pub fn upto(held: View, close: Kind) Span {
    assert(held.node < held.tree.count());

    var positions = held.positions();
    var first = Span.empty;
    var last = Span.empty;

    assert(close.is_token());

    for (0..held.raw.len + 1) |_| {
        const position = positions.next() orelse break;
        if (held.token_kind(position) == close) break;

        const span = held.token_at(position).span();

        if (span_empty(first)) first = span;

        last = span;
    }

    if (span_empty(first)) return Span.empty;

    assert(last.end() >= first.offset);

    return .{ .offset = first.offset, .length = last.end() - first.offset };
}

pub fn walrus_spelled(body: View, query: *const BoundQuery) bool {
    assert(body.node < body.tree.count());
    assert(query.spelled.len <= std.math.maxInt(u32));
    assert(query.text.len <= std.math.maxInt(u32));

    var steps = walk_from(Tree, body.tree, body.index());

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        const inner = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        if (body.tree.kind_at(inner) != .named_expr) continue;

        const target = body.at(inner).child_first() orelse continue;
        if (target.kind() != .name_node) continue;
        if (identifier.equal(target.text(query.text), query.spelled)) return true;
    }

    return false;
}

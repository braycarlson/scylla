const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const PythonKind = @import("../syntax.zig").python.Kind;
const Brackets = @import("../syntax.zig").brackets.Brackets;
const Span = @import("../stdx.zig").bounded.Span;
const Summary = @import("../syntax.zig").summary.Summary;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(PythonKind);
const View = @import("../syntax.zig").python.View;
const stream = @import("../syntax.zig").stream;
const summary = @import("../syntax.zig").summary;
const walk = @import("../syntax.zig").tree.walk;

pub const Argument = struct {
    name: Span,
    summary: Summary,
    value_token_end: u32,
    value_token_start: u32,
};

pub const Assignment = struct {
    annotation: Span,
    scope: ?u32,
    target: Span,
    target_is_simple: bool,
    value_token_end: u32,
    value_token_start: u32,
};

pub const Base = struct {
    class_definition: u32,
    summary: Summary,
};

pub const Call = struct {
    argument_count: u32,
    argument_first: u32,
    callee_segment_count: u32,
    callee_segment_first: u32,
    paren_close: u32,
    paren_open: u32,
    scope: ?u32,
};

pub const Decorator = struct {
    call: ?u32,
    definition: ?u32,
    segment_count: u32,
    segment_first: u32,
};

pub const Definition = struct {
    header: u32,
    kind: Kind,
    name: u32,
    parent: ?u32,
    token_end: u32,
    token_start: u32,

    pub const Kind = enum {
        function,
        @"struct",
    };
};

pub const Limits = struct {
    row_count_max: u32,
    segment_count_max: u32,
};

pub const Outline = struct {
    arguments: ArrayType(Argument),
    assignments: ArrayType(Assignment),
    bases: ArrayType(Base),
    calls: ArrayType(Call),
    decorators: ArrayType(Decorator),
    definitions: ArrayType(Definition),
    items: ArrayType(Summary),
    segments: ArrayType(Span),

    pub fn init(
        outline: *Outline,
        gpa: std.mem.Allocator,
        limits: Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.row_count_max > 0);
        assert(limits.segment_count_max > 0);

        const row_count_max = limits.row_count_max;

        outline.arguments = try .init(gpa, row_count_max);
        errdefer outline.arguments.deinit(gpa);

        outline.assignments = try .init(gpa, row_count_max);
        errdefer outline.assignments.deinit(gpa);

        outline.bases = try .init(gpa, row_count_max);
        errdefer outline.bases.deinit(gpa);

        outline.calls = try .init(gpa, row_count_max);
        errdefer outline.calls.deinit(gpa);

        outline.decorators = try .init(gpa, row_count_max);
        errdefer outline.decorators.deinit(gpa);

        outline.definitions = try .init(gpa, row_count_max);
        errdefer outline.definitions.deinit(gpa);

        outline.items = try .init(gpa, row_count_max);
        errdefer outline.items.deinit(gpa);

        outline.segments = try .init(gpa, limits.segment_count_max);

        assert(outline.calls.empty());
        assert(outline.segments.capacity() == limits.segment_count_max);
    }

    pub fn deinit(outline: *Outline, gpa: std.mem.Allocator) void {
        assert(outline.calls.count() <= outline.calls.capacity());
        assert(outline.segments.count() <= outline.segments.capacity());

        outline.segments.deinit(gpa);
        outline.items.deinit(gpa);
        outline.definitions.deinit(gpa);
        outline.decorators.deinit(gpa);
        outline.calls.deinit(gpa);
        outline.bases.deinit(gpa);
        outline.assignments.deinit(gpa);
        outline.arguments.deinit(gpa);
        outline.* = undefined;
    }

    pub fn clear(outline: *Outline) void {
        outline.arguments.clear();
        outline.assignments.clear();
        outline.bases.clear();
        outline.calls.clear();
        outline.decorators.clear();
        outline.definitions.clear();
        outline.items.clear();
        outline.segments.clear();

        assert(outline.calls.empty());
        assert(outline.segments.empty());
    }

    pub fn segments_of(outline: *const Outline, rows: Rows) []const Span {
        assert(rows.first <= outline.segments.count());
        assert(rows.count <= outline.segments.count() - rows.first);

        return outline.segments.const_slice()[rows.first..][0..rows.count];
    }
};

const Builder = struct {
    outline: *Outline,
    pairs: *const Brackets,
    source: []const u8,
    tokens: []const Token,

    fn build_definitions(builder: *Builder, root: View) void {
        assert(root.index() < root.node_count());

        const recorded = &builder.outline.definitions;
        var open: [definition_depth_max]Open = undefined;
        var depth: u32 = 0;
        var walker = walk(Tree, root.tree);

        assert(recorded.empty());

        for (0..2 * root.tree.count() + 1) |_| {
            const step = walker.next() orelse break;

            switch (step) {
                .enter => |node| {
                    const parent = if (depth == 0) null else open[depth - 1].definition;
                    const definition = definition_of(root.at(node), parent) orelse continue;

                    if (recorded.full()) continue;
                    if (depth == definition_depth_max) continue;

                    open[depth] = .{ .definition = recorded.count(), .node = node };
                    depth += 1;

                    recorded.push(definition);
                },
                .leave => |node| {
                    if (depth == 0) continue;
                    if (open[depth - 1].node != node) continue;

                    depth -= 1;
                },
            }
        }

        assert(depth == 0);
        assert(walker.node == null);
    }

    fn build_calls(builder: *Builder, root: View) void {
        assert(root.parent() == null);
        assert(builder.outline.calls.empty());

        var scopes: Scopes = .init(builder.definitions());

        for (0..root.node_count()) |node| {
            const held = root.at(@intCast(node));
            const call = held.as_call() orelse continue;
            const callee = call.callee() orelse continue;
            if (held.token_end() == held.token_start()) continue;

            const chain = chain_of(callee) orelse continue;
            const close = held.token_end() - 1;
            const open = builder.pairs.partner_of(close) orelse continue;

            if (!builder.tokens[close].is_punctuation(.paren_close)) continue;
            if (open < callee.token_end()) continue;

            scopes.advance(callee.token_start());

            const scope = scopes.current();
            const segments = builder.push_chain(&chain);
            const arguments = builder.build_arguments(held);

            if (builder.outline.calls.full()) continue;

            builder.outline.calls.push(.{
                .argument_count = arguments.count,
                .argument_first = arguments.first,
                .callee_segment_count = segments.count,
                .callee_segment_first = segments.first,
                .paren_close = close,
                .paren_open = open,
                .scope = scope,
            });
        }
    }

    fn push_chain(builder: *Builder, chain: *const Chain) Rows {
        assert(chain.count > 0);
        assert(chain.count <= chain_depth_max);

        const segments = &builder.outline.segments;
        const segment_first = segments.count();
        var segment_count: u32 = 0;

        for (0..chain.count) |step| {
            if (segments.full()) break;

            segments.push(chain.spans[chain.count - 1 - step]);
            segment_count += 1;
        }

        assert(segment_first + segment_count == segments.count());

        return .{ .count = segment_count, .first = segment_first };
    }

    fn push_segments(builder: *Builder, range: ChainRange) Rows {
        assert(range.first <= range.last);
        assert(range.last < builder.count());

        const segments = &builder.outline.segments;
        const segment_first = segments.count();
        var segment_count: u32 = 0;
        var segment = range.first;

        while (segment <= range.last) : (segment += 2) {
            if (!builder.is_name(segment)) continue;
            if (segments.full()) continue;

            segments.push(builder.tokens[segment].span());
            segment_count += 1;
        }

        assert(segment_first + segment_count == segments.count());

        return .{ .count = segment_count, .first = segment_first };
    }

    fn build_arguments(builder: *Builder, call: View) Rows {
        assert(call.kind() == .call);

        const arguments = &builder.outline.arguments;
        const argument_first = arguments.count();
        var children = call.children();
        var argument_count: u32 = 0;

        _ = children.next();

        for (0..call.node_count()) |_| {
            const child = children.next() orelse break;
            const argument = builder.read_argument(child);

            if (arguments.full()) continue;

            arguments.push(argument);
            argument_count += 1;
        }

        assert(argument_first + argument_count == arguments.count());

        return .{ .count = argument_count, .first = argument_first };
    }

    fn read_argument(builder: *Builder, child: View) Argument {
        assert(child.token_start() <= child.token_end());

        var name: Span = .empty;
        var value = child;

        if (keyword_named(child)) |named| {
            name = builder.tokens[named.name].span();
            value = named.value;
        }

        const start = value.token_start();
        const end = value.token_end();

        assert(start <= end);

        return .{
            .name = name,
            .summary = builder.summarize(.{ .end = end, .start = start }),
            .value_token_end = end,
            .value_token_start = start,
        };
    }

    fn summarize(builder: *Builder, range: TokenRange) Summary {
        assert(range.start <= range.end);
        assert(range.end <= builder.count());

        return summary.read(
            builder.source,
            builder.tokens,
            builder.pairs,
            .{ .token_end = range.end, .token_start = range.start },
            .{ .items = &builder.outline.items, .segments = &builder.outline.segments },
        );
    }

    fn build_statements(builder: *Builder, root: View) void {
        assert(root.parent() == null);
        assert(builder.outline.assignments.empty());

        var scopes: Scopes = .init(builder.definitions());

        for (0..root.node_count()) |node| {
            const held = root.at(@intCast(node));

            switch (held.kind()) {
                .ann_assign, .assign => {
                    scopes.advance(held.token_start());
                    builder.read_assignment(held, scopes.current());
                },
                .decorator => builder.read_decorated(held),
                else => {},
            }
        }
    }

    fn read_assignment(builder: *Builder, statement: View, scope: ?u32) void {
        assert(statement.kind() == .assign or statement.kind() == .ann_assign);
        if (scope) |held| assert(held < builder.definitions().len);

        const assign = statement.as_assign() orelse return;
        const value = assign.value();
        const annotation: Span = if (assign.annotation()) |held| held.span() else .empty;
        const value_token_start = if (value) |held| held.token_start() else statement.token_end();
        const value_token_end = if (value) |held| held.token_end() else statement.token_end();
        var targets = assign.targets();

        assert(value_token_start <= value_token_end);

        for (0..statement.node_count()) |_| {
            const target = targets.next() orelse break;

            switch (target.kind()) {
                .attribute, .name_node => {},
                else => continue,
            }

            if (builder.outline.assignments.full()) return;

            builder.outline.assignments.push(.{
                .annotation = annotation,
                .scope = scope,
                .target = target.span(),
                .target_is_simple = target.kind() == .name_node,
                .value_token_end = value_token_end,
                .value_token_start = value_token_start,
            });
        }
    }

    fn read_decorated(builder: *Builder, decorator: View) void {
        assert(decorator.kind() == .decorator);

        const first = decorator.token_start();
        const end = decorator.token_end();
        if (first == end) return;

        const prefixed = std.mem.eql(u8, builder.text(first), decorator_prefix);
        const start = if (prefixed) first + 1 else first;

        builder.read_decorator(.{ .end = end, .start = start });
    }

    fn read_decorator(builder: *Builder, range: TokenRange) void {
        assert(range.start <= range.end);
        assert(range.end <= builder.count());

        const first = builder.significant_next(range) orelse return;
        if (!builder.is_name(first)) return;

        const chain = builder.chain_end(first);
        const segments = builder.push_segments(.{ .first = first, .last = chain });
        const open = builder.significant_next(.{ .end = range.end, .start = chain + 1 });
        var call: ?u32 = null;

        if (open) |held| {
            if (builder.tokens[held].is_punctuation(.paren_open)) call = builder.call_at(held);
        }

        if (builder.outline.decorators.full()) return;

        builder.outline.decorators.push(.{
            .call = call,
            .definition = builder.definition_after(range.end),
            .segment_count = segments.count,
            .segment_first = segments.first,
        });
    }

    fn call_at(builder: *const Builder, open: u32) ?u32 {
        assert(open < builder.count());
        assert(builder.tokens[open].is_punctuation(.paren_open));

        for (builder.outline.calls.const_slice(), 0..) |call, index| {
            if (call.paren_open == open) {
                assert(index < builder.outline.calls.count());

                return @intCast(index);
            }
        }

        return null;
    }

    fn definition_after(builder: *const Builder, token: u32) ?u32 {
        assert(token <= builder.count());

        for (builder.definitions(), 0..) |definition, index| {
            if (definition.token_start >= token) {
                assert(index < builder.definitions().len);

                return @intCast(index);
            }
        }

        return null;
    }

    fn build_bases(builder: *Builder) void {
        const definition_count = builder.outline.definitions.count();

        for (0..definition_count) |index| {
            builder.read_bases(@intCast(index));
        }

        assert(builder.outline.bases.count() <= builder.outline.bases.capacity());
    }

    fn read_bases(builder: *Builder, definition: u32) void {
        assert(definition < builder.outline.definitions.count());

        const held = builder.outline.definitions.get(definition);
        if (held.kind != .@"struct") return;

        const name = held.name;
        const end = @min(held.token_end, builder.count());
        var after = builder.significant_next(.{ .end = end, .start = name + 1 }) orelse return;

        if (builder.tokens[after].is_punctuation(.bracket_open)) {
            const bracket_close = builder.pairs.partner_of(after) orelse return;

            after = builder.significant_next(.{
                .end = end,
                .start = bracket_close + 1,
            }) orelse return;
        }

        if (!builder.tokens[after].is_punctuation(.paren_open)) return;

        const close = builder.pairs.partner_of(after) orelse return;
        const depth = builder.pairs.depth_of(after) + 1;
        var start = after + 1;
        var index = after + 1;

        assert(close > after);

        while (index <= close) : (index += 1) {
            if (!builder.splits(.{ .close = close, .depth = depth, .index = index })) continue;

            if (builder.significant_next(.{ .end = index, .start = start }) != null) {
                if (!builder.outline.bases.full()) {
                    const base = builder.summarize(.{ .end = index, .start = start });

                    builder.outline.bases.push(.{
                        .class_definition = definition,
                        .summary = base,
                    });
                }
            }

            start = index + 1;
        }
    }

    fn splits(builder: *const Builder, position: SplitPosition) bool {
        assert(position.index <= position.close);
        assert(position.depth > 0);

        if (position.index == position.close) return true;
        if (!builder.tokens[position.index].is_punctuation(.comma)) return false;
        return builder.pairs.depth_of(position.index) == position.depth;
    }

    fn chain_end(builder: *const Builder, first: u32) u32 {
        assert(first < builder.count());

        var last = first;

        while (last + 2 < builder.count()) : (last += 2) {
            if (!builder.tokens[last + 1].is_punctuation(.dot)) break;
            if (!builder.is_name(last + 2)) break;
        }

        assert(last >= first);
        assert(last < builder.count());

        return last;
    }

    fn is_name(builder: *const Builder, index: u32) bool {
        assert(builder.tokens.len <= std.math.maxInt(u32));

        if (index >= builder.count()) return false;

        return switch (builder.tokens[index].kind) {
            .identifier, .keyword => true,
            .block_end, .block_start, .comment, .newline, .number, .punctuation, .string => false,
        };
    }

    fn significant_next(builder: *const Builder, range: TokenRange) ?u32 {
        assert(range.start < none);
        assert(range.end < none);

        return stream.significant_next(builder.tokens, .{
            .from = range.start,
            .until = range.end,
        });
    }

    fn text(builder: *const Builder, index: u32) []const u8 {
        assert(index < builder.count());

        return builder.tokens[index].text(builder.source);
    }

    fn definitions(builder: *const Builder) []const Definition {
        return builder.outline.definitions.const_slice();
    }

    fn count(builder: *const Builder) u32 {
        assert(builder.tokens.len <= std.math.maxInt(u32));

        return @intCast(builder.tokens.len);
    }
};

const ChainRange = struct {
    first: u32,
    last: u32,
};

const SplitPosition = struct {
    close: u32,
    depth: u32,
    index: u32,
};

const TokenRange = struct {
    end: u32,
    start: u32,
};

const Chain = struct {
    count: u32,
    spans: [chain_depth_max]Span,
};

const Named = struct {
    name: u32,
    value: View,
};

const Open = struct {
    definition: u32,
    node: u32,
};

pub const Rows = struct {
    count: u32,
    first: u32,
};

const Scopes = struct {
    definitions: []const Definition,
    depth: u32,
    next: u32,
    stack: [scope_depth_max]u32,

    fn init(definitions: []const Definition) Scopes {
        assert(definitions.len <= std.math.maxInt(u32));

        if (definitions.len > 0) assert(definitions[0].parent == null);

        return .{
            .definitions = definitions,
            .depth = 0,
            .next = 0,
            .stack = @splat(none),
        };
    }

    fn advance(scopes: *Scopes, token: u32) void {
        assert(scopes.next <= scopes.definitions.len);

        while (scopes.depth > 0) {
            const index = scopes.stack[scopes.depth - 1];
            if (scopes.definitions[index].token_end > token) break;

            scopes.depth -= 1;
        }

        while (scopes.next < scopes.definitions.len) : (scopes.next += 1) {
            const definition = scopes.definitions[scopes.next];
            if (definition.token_start > token) break;
            if (definition.token_end <= token) continue;

            if (scopes.depth < scope_depth_max) {
                scopes.stack[scopes.depth] = scopes.next;
                scopes.depth += 1;
            }
        }

        assert(scopes.depth <= scope_depth_max);
        assert(scopes.depth <= scopes.next);
    }

    fn current(scopes: *const Scopes) ?u32 {
        assert(scopes.depth <= scope_depth_max);

        if (scopes.depth == 0) return null;

        const index = scopes.stack[scopes.depth - 1];

        assert(index < scopes.definitions.len);

        return index;
    }
};

const chain_depth_max: u32 = 64;
const decorator_prefix = "@";
const definition_depth_max: u32 = 64;
const none = std.math.maxInt(u32);
const scope_depth_max: u32 = 64;

comptime {
    assert(scope_depth_max > 0);
    assert(scope_depth_max < none);
    assert(definition_depth_max >= scope_depth_max);
}

fn definition_of(view: View, parent: ?u32) ?Definition {
    assert(view.index() < view.node_count());
    if (parent) |held| assert(held < std.math.maxInt(u32));

    const kind: Definition.Kind = switch (view.kind()) {
        .class_def => .@"struct",
        .async_function_def, .function_def => .function,
        else => return null,
    };

    const header_kind: PythonKind = if (kind == .@"struct") .class_keyword else .def_keyword;
    const header = view.token_first(header_kind) orelse return null;
    const name = view.token_first(.identifier) orelse return null;
    const body = view.child_first_of(.block) orelse return null;

    assert(header < name);
    assert(name < body.token_start());
    assert(body.token_start() <= body.token_end());

    return .{
        .header = header,
        .kind = kind,
        .name = name,
        .parent = parent,
        .token_end = body.token_end(),
        .token_start = body.token_start(),
    };
}

fn chain_of(callee: View) ?Chain {
    assert(callee.token_start() <= callee.token_end());

    var chain: Chain = .{ .count = 0, .spans = undefined };
    var current = callee;

    for (0..callee.node_count()) |_| {
        if (current.token_end() == current.token_start()) return null;

        switch (current.kind()) {
            .name_node => {
                if (chain.count == chain_depth_max) return null;

                chain.spans[chain.count] = current.token_at(current.token_start()).span();
                chain.count += 1;

                return chain;
            },
            .attribute => {
                const name = current.token_end() - 1;
                if (current.token_kind(name) != .identifier) return null;
                if (chain.count == chain_depth_max) return null;

                chain.spans[chain.count] = current.token_at(name).span();
                chain.count += 1;
                current = current.child_first() orelse return null;
            },
            .parenthesized => current = current.child_first() orelse return null,
            else => return null,
        }
    }

    return null;
}

fn keyword_named(child: View) ?Named {
    assert(child.token_start() <= child.token_end());

    const keyword = child.as_keyword() orelse return null;
    const value = keyword.value() orelse return null;
    const name = child.token_start();

    if (child.token_kind(name) != .identifier) return null;
    if (name + 1 >= value.token_start()) return null;
    if (child.token_kind(name + 1) != .equal) return null;

    assert(value.node > child.node);

    return .{ .name = name, .value = value };
}

pub fn build(source: []const u8, pairs: *const Brackets, root: View, outline: *Outline) void {
    assert(root.parent() == null);

    const tokens = root.tokens;

    assert(source.len <= std.math.maxInt(u32));
    assert(pairs.count() == tokens.len);

    outline.clear();

    var builder: Builder = .{
        .outline = outline,
        .pairs = pairs,
        .source = source,
        .tokens = tokens,
    };

    builder.build_definitions(root);
    builder.build_calls(root);
    builder.build_statements(root);
    builder.build_bases();

    assert(outline.arguments.count() <= outline.arguments.capacity());
    assert(outline.segments.count() <= outline.segments.capacity());
}

test "a scope stack follows the definitions that cover a token" {
    const definitions = [_]Definition{
        .{
            .header = 0,
            .kind = .@"struct",
            .name = 0,
            .parent = null,
            .token_end = 9,
            .token_start = 1,
        },
        .{
            .header = 2,
            .kind = .function,
            .name = 2,
            .parent = 0,
            .token_end = 6,
            .token_start = 3,
        },
    };

    var scopes: Scopes = .init(&definitions);

    scopes.advance(0);

    try std.testing.expectEqual(null, scopes.current());

    scopes.advance(4);

    try std.testing.expectEqual(1, scopes.current());

    scopes.advance(7);

    try std.testing.expectEqual(0, scopes.current());

    scopes.advance(10);

    try std.testing.expectEqual(null, scopes.current());
}

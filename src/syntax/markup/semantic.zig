const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Blocks = @import("blocks.zig").Blocks;
const FoldType = @import("fold.zig").FoldType;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("token.zig").Token;
const Tree = @import("tree.zig").Tree;
const View = @import("view.zig").View;
const name_hash = std.hash.Fnv1a_32.hash;
const scan = @import("../../text.zig").scan;
const tree_module = @import("tree.zig");
const Structure = @import("../tree.zig").Structure;

pub const Semantic = struct {
    definitions: ArrayType(Definition),
    heads: ArrayType(?u32),
    uses: ArrayType(Use),

    pub const Capacity = struct {
        definition_count_max: u32,
        use_count_max: u32,
    };

    pub const Input = struct {
        map: ?*const Blocks,
        source: []const u8,
        tokens: []const Token,
        tree: *const Tree,
    };

    pub fn init(
        semantic: *Semantic,
        gpa: std.mem.Allocator,
        capacity: Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.definition_count_max > 0);
        assert(capacity.use_count_max > 0);

        semantic.definitions = try .init(gpa, capacity.definition_count_max);
        errdefer semantic.definitions.deinit(gpa);

        semantic.heads = try .init(gpa, bucket_count_of(capacity.definition_count_max));
        errdefer semantic.heads.deinit(gpa);

        semantic.uses = try .init(gpa, capacity.use_count_max);

        const head_none: ?u32 = null;

        semantic.heads.fill(head_none);

        assert(semantic.heads.full());
        assert(semantic.count() == 0);
    }

    pub fn deinit(semantic: *Semantic, gpa: std.mem.Allocator) void {
        assert(semantic.heads.full());
        assert(std.math.isPowerOfTwo(semantic.heads.count()));

        semantic.uses.deinit(gpa);
        semantic.heads.deinit(gpa);
        semantic.definitions.deinit(gpa);
        semantic.* = undefined;
    }

    pub fn build(semantic: *Semantic, input: *const Input) Structure {
        const map = input.map;
        const source = input.source;
        const tokens = input.tokens;
        const tree = input.tree;

        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len <= std.math.maxInt(u32));
        assert(map == null or map.?.tag_slice().len <= tokens.len);

        semantic.clear();

        var builder: Builder = .{
            .map = map,
            .outcome = .complete,
            .semantic = semantic,
            .source = source,
            .tokens = tokens,
            .tree = tree,
        };

        builder.collect();
        semantic.resolve(source, tree, map);
        builder.count_beside();

        assert(semantic.count() <= semantic.definitions.capacity());
        assert(semantic.uses.count() <= semantic.uses.capacity());

        return builder.outcome;
    }

    pub fn clear(semantic: *Semantic) void {
        assert(semantic.heads.full());

        @memset(semantic.heads.slice(), null);
        semantic.definitions.clear();
        semantic.uses.clear();

        assert(semantic.count() == 0);
        assert(semantic.uses.empty());
    }

    pub fn count(semantic: *const Semantic) u32 {
        const definition_count = semantic.definitions.count();

        assert(definition_count <= semantic.definitions.capacity());

        return definition_count;
    }

    pub fn definition_slice(semantic: *const Semantic) []const Definition {
        const definitions = semantic.definitions.const_slice();

        assert(definitions.len == semantic.count());
        if (definitions.len > 0) assert(definitions[definitions.len - 1].name.length > 0);

        return definitions;
    }

    pub fn get(semantic: *const Semantic, index: u32) ?Definition {
        if (index >= semantic.count()) return null;

        const definition = semantic.definitions.get(index);

        assert(definition.name.length > 0);
        if (definition.name_previous) |previous| assert(previous < index);

        return definition;
    }

    pub fn use_slice(semantic: *const Semantic) []const Use {
        const uses = semantic.uses.const_slice();

        assert(uses.len <= semantic.uses.capacity());

        if (uses.len > 0) {
            const last = &uses[uses.len - 1];

            assert((last.definition == null) == (last.definition_count == 0));
        }

        return uses;
    }

    pub fn uses_of(semantic: *const Semantic, definition: u32) Uses {
        assert(definition < semantic.count());
        assert(semantic.uses.count() <= semantic.uses.capacity());

        return .{
            .definition = definition,
            .position = 0,
            .remaining = semantic.uses.count(),
            .semantic = semantic,
        };
    }

    fn bucket_of(semantic: *const Semantic, hash: u32) u32 {
        const bucket_count = semantic.heads.count();

        assert(std.math.isPowerOfTwo(bucket_count));

        const bucket = hash & (bucket_count - 1);

        assert(bucket < bucket_count);

        return bucket;
    }

    fn push_definition(semantic: *Semantic, definition: *const Definition) error{Truncated}!void {
        assert(definition.name_previous == null);
        assert(semantic.heads.full());

        if (definition.name.length == 0) return;
        if (semantic.definitions.full()) return error.Truncated;

        const index = semantic.count();
        const bucket = semantic.bucket_of(definition.name_hash);
        var held = definition.*;

        held.name_previous = semantic.heads.get(bucket);

        semantic.definitions.push(held);
        semantic.heads.slice()[bucket] = index;

        assert(semantic.count() == index + 1);
        assert(semantic.heads.get(bucket) == index);
    }

    fn resolve(
        semantic: *Semantic,
        source: []const u8,
        tree: *const Tree,
        map: ?*const Blocks,
    ) void {
        assert(semantic.heads.full());
        assert(semantic.uses.count() <= semantic.uses.capacity());
        assert(source.len <= std.math.maxInt(u32));
        assert(map == null or map.?.branch_slice().len <= map.?.tag_slice().len);

        for (semantic.uses.slice()) |*use| {
            const name = use.name.text(source);
            const hash = name_hash(name);
            var position = semantic.heads.get(semantic.bucket_of(hash));
            var found: ?u32 = null;
            var tag_last: ?u32 = null;
            var match_count: u32 = 0;

            for (0..semantic.count() + 1) |_| {
                const held = position orelse break;
                const definition = semantic.definitions.get(held);

                if (rendered_with(&definition, use, hash, source, map)) {
                    const tag = tree.parent_of(definition.node);
                    const distinct = if (tag) |opened| opened != tag_last else true;

                    if (distinct) {
                        match_count += 1;
                        tag_last = tag;
                    }

                    found = held;
                }

                position = definition.name_previous;
            }

            assert(position == null);
            assert((found == null) == (match_count == 0));

            use.definition = found;
            use.definition_count = match_count;
        }
    }
};

pub const Definition = struct {
    kind: DefinitionKind,
    name: Span,
    name_hash: u32,
    name_previous: ?u32,
    node: u32,
};

pub const DefinitionKind = enum {
    id,
    map_name,

    pub fn reads(kind: DefinitionKind, use: UseKind) bool {
        const result = switch (kind) {
            .id => true,
            .map_name => use == .map,
        };

        if (kind == .map_name) {
            if (use == .id) assert(!result);
        }
        if (use == .map) assert(result);

        return result;
    }
};

pub const Use = struct {
    definition: ?u32,
    definition_count: u32,
    kind: UseKind,
    name: Span,
    node: u32,
};

pub const UseKind = enum {
    id,
    map,
};

pub const Uses = struct {
    definition: u32,
    position: u32,
    remaining: u32,
    semantic: *const Semantic,

    pub fn next(uses: *Uses) ?u32 {
        const held = uses.semantic.use_slice();

        assert(uses.position <= held.len);
        assert(uses.definition < uses.semantic.count());
        assert(uses.remaining <= held.len);

        if (uses.remaining == 0) return null;

        for (uses.position..held.len) |index| {
            if (held[index].definition == uses.definition) {
                uses.position = @intCast(index + 1);
                uses.remaining -= 1;

                assert(index < held.len);

                return @intCast(index);
            }
        }

        uses.position = @intCast(held.len);

        assert(uses.position == held.len);

        return null;
    }
};

pub const Words = struct {
    end: u32,
    offset: u32,
    remaining: u32,
    source: []const u8,

    pub fn init(source: []const u8, span: Span) Words {
        assert(source.len <= std.math.maxInt(u32));
        assert(span.end() <= source.len);

        return .{
            .end = span.end(),
            .offset = span.offset,
            .remaining = span.length,
            .source = source,
        };
    }

    pub fn next(words: *Words) ?Span {
        assert(words.end <= words.source.len);
        assert(words.offset <= words.end);
        assert(words.remaining <= words.source.len);

        if (words.remaining == 0) return null;

        for (words.offset..words.end) |_| {
            if (!scan.is_ascii_whitespace(words.source[words.offset])) break;

            words.offset += 1;
        }

        if (words.offset >= words.end) return null;

        const from = words.offset;

        for (words.offset..words.end) |_| {
            if (scan.is_ascii_whitespace(words.source[words.offset])) break;

            words.offset += 1;
        }

        assert(words.offset > from);

        words.remaining -= 1;

        return .{ .length = words.offset - from, .offset = from };
    }
};

const Count = struct {
    tallies: std.enums.EnumArray(Blocks.Iteration, Tally),

    const Tally = struct {
        beside: ?u32,
        total: u32,
    };

    pub const none: Count = .{ .tallies = .initFill(.{ .beside = null, .total = 0 }) };

    pub fn add(count: *Count, other: *const Count) void {
        for (&count.tallies.values, &other.tallies.values) |*tally, *added| {
            assert(tally.beside == null or added.beside == null);

            tally.beside = if (added.beside) |beside|
                tally.total +| beside
            else if (tally.beside) |beside|
                beside +| added.total
            else
                null;

            tally.total +|= added.total;
        }
    }

    pub fn closed(count: *const Count, block: *const Blocks.Block) Count {
        assert(block.is_branching());

        return count.*;
    }

    pub fn join(count: *Count, part: *const Count, block: *const Blocks.Block, number: u32) void {
        assert(number <= block.intermediate_count);

        const body = number == 0 and block.repetition == .repeated;
        const held = if (body) part.repeated() else part.*;

        for (std.enums.values(Blocks.Iteration)) |iteration| {
            if (!block.is_possible(number, iteration)) continue;

            const tally = count.tallies.getPtr(iteration);
            const joined = held.tallies.get(iteration);

            tally.beside = tally.beside orelse joined.beside;
            tally.total = @max(tally.total, joined.total);
        }
    }

    fn repeated(count: *const Count) Count {
        const first = count.tallies.get(.first);
        const last = count.tallies.get(.last);
        const single = count.tallies.get(.single);
        const total = @max(single.total, first.total +| last.total);
        var most = single.beside;

        if (first.beside) |beside| most = @max(most orelse 0, beside +| last.total);
        if (last.beside) |beside| most = @max(most orelse 0, beside +| first.total);
        if (most) |beside| assert(beside <= total);

        return .{ .tallies = .initFill(.{ .beside = most, .total = total }) };
    }
};

const Counter = struct {
    fold: FoldType(Count),
    semantic: *const Semantic,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    fn init(counter: *Counter, builder: *const Builder, map: *const Blocks) void {
        assert(builder.semantic.count() <= builder.tree.count());
        assert(map.branch_slice().len > 0);

        counter.* = .{
            .fold = undefined,
            .semantic = builder.semantic,
            .source = builder.source,
            .tokens = builder.tokens,
            .tree = builder.tree,
        };

        counter.fold.init(map);
    }

    fn beside(counter: *Counter, use: *const Use) u32 {
        const name = use.name.text(counter.source);
        const hash = name_hash(name);
        const semantic = counter.semantic;
        const start_use = counter.tag_start(use.node);
        const used = counter.count_use(use, start_use);
        var count: Count = .none;
        var position = semantic.heads.get(semantic.bucket_of(hash));
        var start = counter.source_length();

        assert(start_use < start);

        counter.fold.clear();

        for (0..semantic.count() + 1) |_| {
            const definition = semantic.definitions.get(position orelse break);

            position = definition.name_previous;

            if (!resolves(&definition, use, hash, counter.source)) continue;

            const opened = counter.tag_start(definition.node);

            assert(opened <= start);

            if (opened < start) {
                counter.add(start, &count);

                const between = opened < start_use and start_use < start;

                if (between) counter.add(start_use, &used);

                count = if (opened == start_use) used else .none;
                start = opened;
            }

            counter.count_definition(&count, &definition, use, start);
        }

        counter.add(start, &count);

        if (start_use < start) counter.add(start_use, &used);

        const most = counter.fold.finish().tallies.get(.single).beside orelse 0;

        return @max(most, 1);
    }

    fn add(counter: *Counter, start: u32, count: *const Count) void {
        assert(start <= counter.source_length());

        if (start == counter.source_length()) return;

        const sum = counter.fold.enter(counter.fold.map.place_at(start)) orelse return;

        sum.add(count);
    }

    fn count_definition(
        counter: *const Counter,
        count: *Count,
        definition: *const Definition,
        use: *const Use,
        start: u32,
    ) void {
        const map = counter.fold.map;
        const offset = definition.name.offset;

        assert(start < offset);

        for (std.enums.values(Blocks.Iteration)) |iteration| {
            if (!is_possible(map, .{ .offset = offset, .start = start }, iteration)) continue;

            const tally = count.tallies.getPtr(iteration);

            tally.total = 1;

            if (tally.beside == null) continue;
            if (map.exclusive_from(start, .{
                .earlier = definition.name,
                .later = use.name,
            })) continue;

            tally.beside = 1;
        }
    }

    fn count_use(counter: *const Counter, use: *const Use, start: u32) Count {
        var count: Count = .none;

        assert(start < use.name.offset);

        for (std.enums.values(Blocks.Iteration)) |iteration| {
            if (!is_possible(
                counter.fold.map,
                .{ .offset = use.name.offset, .start = start },
                iteration,
            )) continue;

            count.tallies.getPtr(iteration).beside = 0;
        }

        return count;
    }

    fn source_length(counter: *const Counter) u32 {
        assert(counter.source.len <= std.math.maxInt(u32));

        return @intCast(counter.source.len);
    }

    fn tag_start(counter: *const Counter, node: u32) u32 {
        assert(counter.tree.kind_at(node) == .attribute);

        const tag = counter.tree.parent_of(node) orelse unreachable;

        assert(counter.tree.kind_at(tag) == .open_tag);

        return counter.tree.at(tag).span(Token, counter.tokens).offset;
    }
};

const Cover = struct {
    always: bool,
    part_count: u32,

    pub const none: Cover = .{ .always = false, .part_count = 0 };

    pub fn add(cover: *Cover, other: *const Cover) void {
        assert(other.part_count == 0);

        cover.always = cover.always or other.always;
    }

    pub fn closed(cover: *const Cover, block: *const Blocks.Block) Cover {
        assert(cover.part_count <= block.intermediate_count + 1);

        const complete = cover.part_count == block.intermediate_count + 1;

        return .{ .always = complete and !block.is_skippable(), .part_count = 0 };
    }

    pub fn join(cover: *Cover, part: *const Cover, block: *const Blocks.Block, number: u32) void {
        assert(cover.part_count <= number);
        assert(number <= block.intermediate_count);

        if (part.always) cover.part_count += 1;
    }
};

const Builder = struct {
    map: ?*const Blocks,
    outcome: Structure,
    semantic: *Semantic,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        var steps = tree_module.walk(builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| {
                    if (builder.tree.kind_at(node) == .attribute) builder.attribute(node);
                },
                .leave => {},
            }
        }

        assert(steps.node == null);
        assert(builder.semantic.count() <= builder.tree.count());
    }

    fn count_beside(builder: *Builder) void {
        const map = builder.map orelse return;

        assert(map.branch_slice().len <= map.tag_slice().len);

        if (map.branch_slice().len == 0) return;

        var counter: Counter = undefined;

        counter.init(builder, map);

        for (builder.semantic.uses.slice()) |*use| {
            if (use.definition == null) continue;

            assert(use.definition_count > 0);

            if (use.definition_count == 1) {
                const found = use.definition.?;
                const node = builder.semantic.definitions.get(found).node;

                if (map.loop_at(counter.tag_start(node)) == null) continue;
            }

            use.definition_count = counter.beside(use);
        }
    }

    fn attribute(builder: *Builder, node: u32) void {
        assert(node < std.math.maxInt(u32));

        const view: View = .init(builder.tree, builder.tokens, @fromBackingInt(node));
        const attribute_view = view.as_attribute() orelse return;
        const index = attribute_view.name_token() orelse return;
        const value = attribute_view.value() orelse return;

        assert(view.kind() == .attribute);

        const repeated = attribute_repeated(node, &.{
            .map = builder.map,
            .source = builder.source,
            .tokens = builder.tokens,
            .tree = builder.tree,
        });

        if (repeated) return;
        if (value_templated(value.view)) return;

        const name = view.token_at(index).text(builder.source);
        const span = value.inner_span();

        const element = element_name_of_attribute(
            builder.tree,
            builder.tokens,
            builder.source,
            node,
        );

        if (equals_ignore_case(&.{ .held = name, .wanted = "id" })) {
            return builder.definition(.id, span, node);
        }

        if (equals_ignore_case(&.{ .held = name, .wanted = "name" })) {
            if (element) |tag| {
                if (equals_ignore_case(&.{ .held = tag, .wanted = "map" })) {
                    return builder.definition(.map_name, span, node);
                }
            }

            return;
        }

        if (equals_ignore_case(&.{ .held = name, .wanted = "for" })) {
            if (element) |tag| {
                if (equals_ignore_case(&.{ .held = tag, .wanted = "output" })) {
                    return builder.uses_listed(span, node);
                }
            }
        }

        if (names_any(name, &listed)) return builder.uses_listed(span, node);
        if (names_any(name, &singular)) return builder.use_singular(span, node);
        if (!names_any(name, &fragment)) return;
        if (span.length <= 1) return;
        if (builder.source[span.offset] != '#') return;

        const kind: UseKind = if (equals_ignore_case(&.{ .held = name, .wanted = "usemap" }))
            .map
        else
            .id;

        builder.use_of(kind, .{ .length = span.length - 1, .offset = span.offset + 1 }, node);
    }

    fn uses_listed(builder: *Builder, span: Span, node: u32) void {
        assert(span.end() <= builder.source.len);
        assert(node < builder.tree.count());

        var words: Words = .init(builder.source, span);

        for (0..span.length + 1) |_| {
            const word = words.next() orelse break;

            builder.use_of(.id, word, node);
        }

        assert(words.offset == words.end);
    }

    fn use_singular(builder: *Builder, span: Span, node: u32) void {
        assert(span.end() <= builder.source.len);
        assert(node < builder.tree.count());

        if (span.length == 0) return;

        var words: Words = .init(builder.source, span);
        var word_count: u32 = 0;

        for (0..span.length) |_| {
            if (words.next() == null) break;

            word_count += 1;
        }

        if (word_count == 1) builder.use_of(.id, span, node);
    }

    fn definition(builder: *Builder, kind: DefinitionKind, name: Span, node: u32) void {
        assert(name.end() <= builder.source.len);
        assert(node < builder.tree.count());

        builder.semantic.push_definition(&.{
            .kind = kind,
            .name = name,
            .name_hash = name_hash(name.text(builder.source)),
            .name_previous = null,
            .node = node,
        }) catch |err| switch (err) {
            error.Truncated => builder.outcome = .{ .truncated = .bindings },
        };
    }

    fn use_of(builder: *Builder, kind: UseKind, name: Span, node: u32) void {
        assert(name.end() <= builder.source.len);
        assert(node < builder.tree.count());

        if (name.length == 0) return;

        if (builder.semantic.uses.full()) {
            builder.outcome = .{ .truncated = .references };

            return;
        }

        builder.semantic.uses.push(.{
            .definition = null,
            .definition_count = 0,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }
};

const NameComparison = struct {
    held: []const u8,
    wanted: []const u8,
};

const PossiblePosition = struct {
    offset: u32,
    start: u32,
};

const Earlier = struct {
    name: []const u8,
    node: u32,
    sibling: ?u32,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    fn next(earlier: *Earlier) ?u32 {
        assert(earlier.name.len > 0);

        for (0..earlier.tree.count()) |_| {
            const held = earlier.sibling orelse return null;

            if (held == earlier.node) return null;

            earlier.sibling = earlier.tree.sibling_next_of(held);

            if (earlier.tree.kind_at(held) != .attribute) continue;

            const name = attribute_name(earlier.tree, earlier.tokens, earlier.source, held);

            if (std.ascii.eqlIgnoreCase(name orelse continue, earlier.name)) return held;
        }

        unreachable;
    }

    fn always(earlier: *Earlier, first: u32, map: *const Blocks) bool {
        assert(first < earlier.node);
        assert(map.branch_slice().len > 0);

        var fold: FoldType(Cover) = undefined;
        var found: ?u32 = first;

        fold.init(map);

        for (0..earlier.tree.count()) |_| {
            const held = found orelse break;

            if (fold.enter(earlier.place_of(held, map))) |cover| cover.always = true;

            found = earlier.next();
        }

        assert(found == null);

        _ = fold.enter(earlier.place_of(earlier.node, map));

        if (fold.root.always) return true;

        for (fold.level_slice()) |*level| {
            if (level.sum.always) return true;
        }

        return false;
    }

    fn place_of(earlier: *const Earlier, node: u32, map: *const Blocks) Blocks.Place {
        assert(earlier.tree.kind_at(node) == .attribute);
        assert(node <= earlier.node);

        return map.place_at(earlier.tree.at(node).span(Token, earlier.tokens).offset);
    }
};

const bucket_count_min: u32 = 16;
const fragment = [_][]const u8{ "href", "usemap", "xlink:href" };

const listed = [_][]const u8{
    "aria-activedescendant",
    "aria-controls",
    "aria-describedby",
    "aria-details",
    "aria-errormessage",
    "aria-flowto",
    "aria-labelledby",
    "aria-owns",
    "headers",
    "itemref",
};

const singular = [_][]const u8{ "commandfor", "for", "form", "list", "popovertarget" };

comptime {
    assert(std.math.isPowerOfTwo(bucket_count_min));
}

fn bucket_count_of(definition_count_max: u32) u32 {
    assert(definition_count_max > 0);
    assert(definition_count_max <= 1 << 31);

    const power = std.math.ceilPowerOfTwoAssert(u32, definition_count_max);
    const bucket_count = @max(power, bucket_count_min);

    assert(std.math.isPowerOfTwo(bucket_count));
    assert(bucket_count >= definition_count_max);

    return bucket_count;
}

fn is_possible(
    map: *const Blocks,
    position: PossiblePosition,
    iteration: Blocks.Iteration,
) bool {
    assert(position.start < position.offset);

    const blocks = map.block_slice();
    var place = map.place_at(position.offset);

    for (0..blocks.len + 1) |_| {
        const index = place.block orelse return true;
        const block = &blocks[index];

        if (block.span.offset < position.start) return true;

        const inner = if (block.loop) |loop|
            blocks[loop].span.offset > position.start
        else
            false;

        if (!inner) {
            if (!block.is_possible(place.part, iteration)) return false;
        }

        place = map.place_around(index);
    }

    unreachable;
}

fn rendered_with(
    definition: *const Definition,
    use: *const Use,
    hash: u32,
    source: []const u8,
    map: ?*const Blocks,
) bool {
    assert(definition.name.length > 0);
    assert(use.name.length > 0);
    assert(map == null or map.?.branch_slice().len <= map.?.tag_slice().len);

    if (!resolves(definition, use, hash, source)) return false;

    const held = map orelse return true;

    return !held.exclusive(.{ .earlier = definition.name, .later = use.name });
}

fn resolves(definition: *const Definition, use: *const Use, hash: u32, source: []const u8) bool {
    assert(definition.name.length > 0);
    assert(use.name.length > 0);

    if (definition.name_hash != hash) return false;
    if (!definition.kind.reads(use.kind)) return false;
    assert(source.len <= std.math.maxInt(u32));

    return std.mem.eql(u8, definition.name.text(source), use.name.text(source));
}

fn value_templated(value: View) bool {
    assert(value.kind() == .attribute_value);

    var children = value.children();

    for (0..value.tree.count()) |_| {
        const child = children.next() orelse return false;
        if (child.kind() != .quote) return true;
    }

    return false;
}

fn names_any(name: []const u8, wanted: []const []const u8) bool {
    assert(wanted.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    for (wanted) |held| {
        if (equals_ignore_case(&.{ .held = name, .wanted = held })) return true;
    }

    return false;
}

pub fn attribute_repeated(node: u32, input: *const Semantic.Input) bool {
    const map = input.map;
    const source = input.source;
    const tokens = input.tokens;
    const tree = input.tree;

    assert(node < tree.count());
    assert(tree.kind_at(node) == .attribute);
    assert(tokens.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(map == null or map.?.tag_slice().len <= tokens.len);

    const name = attribute_name(tree, tokens, source, node) orelse return false;
    const parent = tree.parent_of(node) orelse return false;

    var earlier: Earlier = .{
        .name = name,
        .node = node,
        .sibling = tree.child_first_of(parent),
        .source = source,
        .tokens = tokens,
        .tree = tree,
    };

    const found = earlier.next() orelse return false;
    const held = map orelse return true;

    if (held.branch_slice().len == 0) return true;

    return earlier.always(found, held);
}

fn attribute_name(
    tree: *const Tree,
    tokens: []const Token,
    source: []const u8,
    node: u32,
) ?[]const u8 {
    assert(source.len <= std.math.maxInt(u32));
    assert(node < tree.count());

    const held = tree.at(node);

    if (held.token_end > tokens.len) return null;
    if (held.token_start >= held.token_end) return null;

    for (held.token_start..held.token_end) |index| {
        const token = tokens[index];
        if (token.kind != .attribute_name) continue;
        if (token.offset + token.length > source.len) return null;
        if (token.length == 0) return null;
        return source[token.offset..][0..token.length];
    }

    return null;
}

fn element_name_of_attribute(
    tree: *const Tree,
    tokens: []const Token,
    source: []const u8,
    node: u32,
) ?[]const u8 {
    assert(source.len <= std.math.maxInt(u32));
    assert(node < tree.count());

    const parent = tree.parent_of(node) orelse return null;
    if (tree.kind_at(parent) != .open_tag) return null;

    const held = tree.at(parent);

    if (held.token_end > tokens.len) return null;
    if (held.token_start >= held.token_end) return null;

    for (held.token_start..held.token_end) |index| {
        const token = tokens[index];
        if (token.kind != .element_name) continue;
        if (token.offset + token.length > source.len) return null;
        if (token.length == 0) return null;
        return source[token.offset..][0..token.length];
    }

    return null;
}

fn equals_ignore_case(comparison: *const NameComparison) bool {
    assert(comparison.wanted.len > 0);

    if (comparison.held.len != comparison.wanted.len) return false;

    for (comparison.held, comparison.wanted) |left, right| {
        assert(!std.ascii.isUpper(right));

        if (std.ascii.toLower(left) != right) return false;
    }

    return true;
}

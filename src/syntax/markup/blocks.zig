const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Bits = @import("bits.zig").Bits;
const Document = @import("document.zig").Document;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("token.zig").Token;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const arguments_module = @import("arguments.zig");
const bits_module = @import("bits.zig");
const sort = @import("../../stdx.zig").sort;
const TagSpecification = Vocabulary.TagSpecification;

pub const Blocks = struct {
    blocks: ArrayType(Block),
    branches: ArrayType(Branch),
    has_isolated: bool,
    intermediates: ArrayType(Tag),
    is_extending: bool,
    is_partial: bool,
    pending: ArrayType(Pending),
    stack: ArrayType(OpenBlock),
    tags: ArrayType(Tag),
    unmatched_closers: ArrayType(Tag),
    unmatched_intermediates: ArrayType(Tag),
    unmatched_openers: ArrayType(Tag),

    pub const Block = struct {
        close: ?Tag,
        exhaustive: bool,
        intermediate_count: u32,
        intermediate_first: u32,
        isolated: bool,
        item: ?Item,
        loop: ?u32,
        loop_height: u8,
        open: Tag,
        parent: ?u32,
        part: u32,
        recurring: bool,
        repetition: Vocabulary.Repetition,
        span: Span,
        subject: Span,

        pub const Item = struct {
            negated: bool,
            place: enum { first, last },
        };

        pub fn is_branching(block: *const Block) bool {
            assert(block.open.span.offset == block.span.offset);

            const branching = block.intermediate_count > 0 or block.repetition != .required;

            return branching and block.is_closed();
        }

        pub fn is_closed(block: *const Block) bool {
            const closed = block.close != null;

            if (closed) assert(block.close.?.span.end() == block.span.end());

            assert(block.open.span.offset == block.span.offset);

            return closed;
        }

        pub fn is_possible(block: *const Block, part: u32, iteration: Iteration) bool {
            assert(block.is_branching());
            assert(part <= block.intermediate_count + 1);

            const opening = part == 0;

            if (block.repetition == .changed) {
                return opening or (block.recurring and iteration == .last);
            }

            if (block.loop == null) return true;

            const item = block.item orelse return true;

            const reached = switch (item.place) {
                .first => iteration != .last,
                .last => iteration != .first,
            };

            return opening == (reached != item.negated);
        }

        pub fn is_skippable(block: *const Block) bool {
            assert(block.open.span.offset == block.span.offset);

            return switch (block.repetition) {
                .changed, .optional => !block.exhaustive,
                .repeated => block.intermediate_count == 0,
                .required => false,
            };
        }
    };

    pub const Branch = struct {
        block: u32,
        kind: Kind,
        offset: u32,
        part: u32,

        pub const Kind = enum {
            close,
            divide,
            open,
        };
    };

    pub const Iteration = enum {
        first,
        last,
        single,
    };

    pub const OpenBlock = struct {
        open: Tag,
    };

    pub const Pending = struct {
        depth: u32,
        kind: Kind,
        tag: Tag,

        pub const Kind = enum {
            intermediate,
            opener,
        };
    };

    pub const Place = struct {
        block: ?u32,
        part: u32,

        pub fn rank(place: Place) u32 {
            if (place.block == null) assert(place.part == 0);

            const index = place.block orelse return 0;

            assert(index < std.math.maxInt(u32));

            return index + 1;
        }
    };

    pub const Tag = struct {
        name_token: u32,
        span: Span,
        token_end: u32,
        token_start: u32,

        pub fn arguments(
            tag: Tag,
            tokens: []const Token,
            source: []const u8,
            mode: Bits.Mode,
        ) Bits {
            assert(tag.name_token < tag.token_end);
            assert(tag.token_end <= tokens.len);
            assert(source.len <= std.math.maxInt(u32));

            const held = bits_module.contents_of(
                tokens,
                source,
                .{ .start = tag.token_start, .end = tag.token_end },
            );

            return bits_module.arguments_of(source, held, mode);
        }

        pub fn condition(tag: Tag, tokens: []const Token, source: []const u8) Span {
            assert(tag.name_token < tag.token_end);
            assert(tag.token_end <= tokens.len);
            assert(tag.span.end() <= source.len);

            const held = bits_module.contents_of(
                tokens,
                source,
                .{ .start = tag.token_start, .end = tag.token_end },
            );
            const text = held.text(source);
            const named = tag.name(tokens, source);

            if (!std.mem.startsWith(u8, text, named)) return .empty;

            const rest = bits_module.trim_space(text[named.len..]);
            const length: u32 = @intCast(rest.len);

            return .{ .length = length, .offset = held.end() - length };
        }

        pub fn contents(tag: Tag, tokens: []const Token, source: []const u8) []const u8 {
            assert(tag.name_token < tag.token_end);
            assert(tag.token_end <= tokens.len);
            assert(source.len <= std.math.maxInt(u32));

            const held = bits_module.contents_of(
                tokens,
                source,
                .{ .start = tag.token_start, .end = tag.token_end },
            );

            assert(held.length > 0);

            return held.text(source);
        }

        pub fn commented(tag: Tag, tokens: []const Token) bool {
            assert(tag.token_start < tag.token_end);
            assert(tag.token_end <= tokens.len);

            return tokens[tag.token_start].kind == .comment_open;
        }

        pub fn name(tag: Tag, tokens: []const Token, source: []const u8) []const u8 {
            assert(tag.name_token < tokens.len);
            assert(source.len <= std.math.maxInt(u32));

            const token = tokens[tag.name_token];
            const text = token.text(source);
            const held = if (token.kind == .comment_text) bits_module.trim_space(text) else text;

            assert(held.len > 0);

            return held;
        }
    };

    pub fn init(gpa: std.mem.Allocator, tag_count_max: u32) std.mem.Allocator.Error!Blocks {
        assert(tag_count_max > 0);

        var blocks: ArrayType(Block) = try .init(gpa, tag_count_max);
        errdefer blocks.deinit(gpa);

        var branches: ArrayType(Branch) = try .init(gpa, tag_count_max);
        errdefer branches.deinit(gpa);

        var intermediates: ArrayType(Tag) = try .init(gpa, tag_count_max);
        errdefer intermediates.deinit(gpa);

        var pending: ArrayType(Pending) = try .init(gpa, tag_count_max);
        errdefer pending.deinit(gpa);

        var stack: ArrayType(OpenBlock) = try .init(gpa, block_depth_max);
        errdefer stack.deinit(gpa);

        var tags: ArrayType(Tag) = try .init(gpa, tag_count_max);
        errdefer tags.deinit(gpa);

        var unmatched_closers: ArrayType(Tag) = try .init(gpa, tag_count_max);
        errdefer unmatched_closers.deinit(gpa);

        var unmatched_intermediates: ArrayType(Tag) = try .init(gpa, tag_count_max);
        errdefer unmatched_intermediates.deinit(gpa);

        const unmatched_openers: ArrayType(Tag) = try .init(gpa, tag_count_max);

        assert(stack.capacity() == block_depth_max);
        assert(tags.capacity() == tag_count_max);

        return .{
            .blocks = blocks,
            .branches = branches,
            .has_isolated = false,
            .intermediates = intermediates,
            .is_extending = false,
            .is_partial = false,
            .pending = pending,
            .stack = stack,
            .tags = tags,
            .unmatched_closers = unmatched_closers,
            .unmatched_intermediates = unmatched_intermediates,
            .unmatched_openers = unmatched_openers,
        };
    }

    pub fn deinit(map: *Blocks, gpa: std.mem.Allocator) void {
        assert(map.stack.capacity() == block_depth_max);
        assert(map.pending.capacity() == map.tags.capacity());

        map.unmatched_openers.deinit(gpa);
        map.unmatched_intermediates.deinit(gpa);
        map.unmatched_closers.deinit(gpa);
        map.tags.deinit(gpa);
        map.stack.deinit(gpa);
        map.pending.deinit(gpa);
        map.intermediates.deinit(gpa);
        map.branches.deinit(gpa);
        map.blocks.deinit(gpa);
        map.* = undefined;
    }

    pub fn block_slice(map: *const Blocks) []const Block {
        const held = map.blocks.const_slice();

        assert(held.len <= map.blocks.capacity());
        assert(map.intermediates.count() <= map.intermediates.capacity());

        return held;
    }

    pub fn branch_slice(map: *const Blocks) []const Branch {
        const held = map.branches.const_slice();

        assert(held.len <= map.branches.capacity());
        assert(held.len <= map.tags.count());

        return held;
    }

    pub fn clear(map: *Blocks) void {
        map.blocks.clear();
        map.branches.clear();
        map.has_isolated = false;
        map.intermediates.clear();
        map.is_extending = false;
        map.is_partial = false;
        map.pending.clear();
        map.stack.clear();
        map.tags.clear();
        map.unmatched_closers.clear();
        map.unmatched_intermediates.clear();
        map.unmatched_openers.clear();

        assert(map.blocks.empty());
        assert(map.pending.empty());
    }

    pub fn exclusive(map: *const Blocks, pair: struct { earlier: Span, later: Span }) bool {
        assert(pair.earlier.end() <= pair.later.offset or pair.later.end() <= pair.earlier.offset);

        return map.exclusive_from(0, .{ .earlier = pair.earlier, .later = pair.later });
    }

    pub fn exclusive_from(map: *const Blocks, start: u32, pair: SpanPair) bool {
        assert(start <= pair.earlier.offset);
        assert(start <= pair.later.offset);

        const left = map.place_at(pair.earlier.offset);
        const right = map.place_at(pair.later.offset);
        const index = map.dividing(&.{ .left = left, .right = right }) orelse return false;

        assert(index < map.blocks.count());

        const loop = map.blocks.const_slice()[index].loop orelse return true;

        return map.blocks.const_slice()[loop].span.offset < start;
    }

    fn dividing(map: *const Blocks, places: *const PlacePair) ?u32 {
        if (places.left.block) |index| assert(index < map.blocks.count());
        if (places.right.block) |index| assert(index < map.blocks.count());

        var left_held = places.left;
        var right_held = places.right;

        for (0..2 * @as(usize, map.blocks.count()) + 1) |_| {
            if (left_held.block == right_held.block) {
                if (left_held.part == right_held.part) return null;
                return left_held.block;
            }

            if (left_held.rank() > right_held.rank()) {
                left_held = map.place_around(left_held.block.?);
            } else {
                right_held = map.place_around(right_held.block.?);
            }
        }

        unreachable;
    }

    fn innermost_at(map: *const Blocks, offset: u32) ?Block {
        assert(offset < std.math.maxInt(u32));

        var found: ?Block = null;

        for (map.blocks.const_slice()) |block| {
            if (!block.span.contains(offset)) continue;

            const shorter = if (found) |held| block.span.length < held.span.length else true;

            if (shorter) found = block;
        }

        if (found) |held| assert(held.span.offset <= offset);
        if (found) |held| assert(offset < held.span.end());

        return found;
    }

    pub fn intermediates_of(map: *const Blocks, block: *const Block) []const Tag {
        const first = block.intermediate_first;
        const end = first + block.intermediate_count;

        assert(block.intermediate_count <= map.intermediates.capacity());
        assert(end <= map.intermediates.count());

        return map.intermediates.const_slice()[first..end];
    }

    pub fn place_around(map: *const Blocks, index: u32) Place {
        assert(index < map.blocks.count());

        const block = &map.blocks.const_slice()[index];

        if (block.parent) |parent| {
            assert(parent < index);
        } else {
            assert(block.part == 0);
        }

        return .{ .block = block.parent, .part = block.part };
    }

    pub fn place_at(map: *const Blocks, offset: u32) Place {
        assert(offset < std.math.maxInt(u32));

        const events = map.branch_slice();
        const after = std.sort.partitionPoint(Branch, events, offset, branch_started);

        if (after == 0) return .{ .block = null, .part = 0 };

        const event = events[after - 1];

        assert(event.offset <= offset);

        if (event.kind == .close) return map.place_around(event.block);
        return .{ .block = event.block, .part = event.part };
    }

    pub fn loop_at(map: *const Blocks, offset: u32) ?u32 {
        assert(offset < std.math.maxInt(u32));

        const place = map.place_at(offset);

        assert(place.rank() <= map.blocks.count());

        return loop_around(map.blocks.const_slice(), place);
    }

    pub fn tag_slice(map: *const Blocks) []const Tag {
        const held = map.tags.const_slice();

        assert(held.len <= map.tags.capacity());
        assert(map.blocks.count() <= map.blocks.capacity());

        return held;
    }

    pub fn unmatched_closer_slice(map: *const Blocks) []const Tag {
        const held = map.unmatched_closers.const_slice();

        assert(held.len <= map.unmatched_closers.capacity());
        assert(held.len <= map.tags.count());

        return held;
    }

    pub fn unmatched_intermediate_slice(map: *const Blocks) []const Tag {
        const held = map.unmatched_intermediates.const_slice();

        assert(held.len <= map.unmatched_intermediates.capacity());
        assert(held.len <= map.tags.count());

        return held;
    }

    pub fn unmatched_opener_slice(map: *const Blocks) []const Tag {
        const held = map.unmatched_openers.const_slice();

        assert(held.len <= map.unmatched_openers.capacity());
        assert(held.len <= map.tags.count());

        return held;
    }
};

const Harvest = struct {
    count: u32,
    first: u32,
};

const Pairer = struct {
    map: *Blocks,
    source: []const u8,
    tokens: []const Token,
    too_deep: bool,
    truncated: ?Structure.Resource,
    vocabulary: *const Vocabulary,

    fn run(pairer: *Pairer) void {
        assert(pairer.map.stack.empty());
        assert(pairer.map.pending.empty());

        for (pairer.map.tags.const_slice()) |tag| {
            pairer.step(tag);
        }
    }

    fn step(pairer: *Pairer, tag: Blocks.Tag) void {
        assert(tag.span.length > 0);

        const name = tag.name(pairer.tokens, pairer.source);

        assert(name.len > 0);

        if (tag.commented(pairer.tokens)) {
            if (!pairer.text_open()) return;
        }

        if (pairer.text_inert(name)) return;

        if (pairer.vocabulary.end_prefix) |prefix| {
            assert(prefix.len > 0);

            if (std.mem.startsWith(u8, name, prefix)) {
                return pairer.close_named(tag, name[prefix.len..]);
            }
        }

        if (pairer.vocabulary.specification_of(name)) |specification| {
            if (specification.opens()) pairer.open_known(tag);

            return;
        }

        if (pairer.vocabulary.intermediate_named(name)) return pairer.intermediate(tag, name);

        pairer.pending_push(.opener, tag);
    }

    fn finish(pairer: *Pairer) void {
        assert(pairer.map.stack.count() <= block_depth_max);

        for (0..block_depth_max) |_| {
            if (pairer.map.stack.empty()) break;

            pairer.pop_unclosed();
        }

        assert(pairer.map.stack.empty());

        for (pairer.map.pending.const_slice()) |entry| {
            assert(entry.depth == 0);

            if (entry.kind == .intermediate) {
                pairer.push_tag(&pairer.map.unmatched_intermediates, entry.tag);
            }
        }

        pairer.map.pending.clear();

        sort.unstable(Blocks.Block, pairer.map.blocks.slice(), void, {}, block_less);
        sort.unstable(Blocks.Tag, pairer.map.unmatched_intermediates.slice(), void, {}, tag_less);
        sort.unstable(Blocks.Tag, pairer.map.unmatched_openers.slice(), void, {}, tag_less);

        pairer.isolation_build();
        pairer.branches_build();
    }

    fn isolation_build(pairer: *Pairer) void {
        const map = pairer.map;
        const blocks = map.blocks.slice();

        assert(blocks.len <= map.tags.count());
        assert(pairer.tokens.len <= std.math.maxInt(u32));

        map.is_extending = pairer.is_extending_template();
        map.has_isolated = map.is_extending;

        var ends: [block_depth_max]u32 = undefined;
        var depth: u32 = 0;

        for (blocks) |*block| {
            for (0..depth) |_| {
                if (depth == 0) break;
                if (block.span.offset < ends[depth - 1]) break;

                depth -= 1;
            }

            if (!block.is_closed()) continue;

            const name = block.open.name(pairer.tokens, pairer.source);
            const specification = pairer.vocabulary.specification_of(name) orelse continue;
            const enclosed = depth > 0;

            const isolated = switch (specification.render) {
                .in_place => false,
                .isolated_unless_inline => !pairer.is_inline_partial(block.open) or
                    (map.is_extending and !enclosed),
                .slot => map.is_extending and !enclosed,
            };

            if (!isolated) continue;

            block.isolated = true;
            map.has_isolated = true;

            if (depth < block_depth_max) {
                ends[depth] = block.span.end();
                depth += 1;
            }
        }
    }

    fn is_extending_template(pairer: *const Pairer) bool {
        assert(pairer.tokens.len <= std.math.maxInt(u32));
        assert(pairer.source.len <= std.math.maxInt(u32));

        if (pairer.vocabulary.extends_tags.len == 0) return false;

        const first = for (pairer.tokens, 0..) |token, index| {
            const opens = token.kind == .tag_open or token.kind == .variable_open;

            if (opens) break @as(u32, @intCast(index));
        } else return false;

        for (pairer.map.tags.const_slice()) |tag| {
            if (tag.token_start > first) return false;
            if (tag.token_start != first) continue;

            const name = tag.name(pairer.tokens, pairer.source);

            for (pairer.vocabulary.extends_tags) |held| {
                if (std.mem.eql(u8, held, name)) return true;
            }

            return false;
        }

        return false;
    }

    fn is_inline_partial(pairer: *const Pairer, open: Blocks.Tag) bool {
        assert(open.span.length > 0);
        assert(open.token_end <= pairer.tokens.len);

        var arguments = open.arguments(pairer.tokens, pairer.source, .smart);
        _ = arguments.next() orelse return false;
        const second = arguments.next() orelse return false;

        if (!std.mem.eql(u8, second.text(pairer.source), "inline")) return false;
        return arguments.next() == null;
    }

    fn branches_build(pairer: *Pairer) void {
        const map = pairer.map;

        assert(map.branches.empty());

        for (map.blocks.const_slice(), 0..) |*block, index| {
            if (!block.is_branching()) continue;

            const close = block.close orelse unreachable;
            const position: u32 = @intCast(index);

            map.branches.push(.{
                .block = position,
                .kind = .open,
                .offset = block.span.offset,
                .part = 0,
            });

            for (map.intermediates_of(block), 1..) |held, part| {
                map.branches.push(.{
                    .block = position,
                    .kind = .divide,
                    .offset = held.span.offset,
                    .part = @intCast(part),
                });
            }

            map.branches.push(.{
                .block = position,
                .kind = .close,
                .offset = close.span.offset,
                .part = block.intermediate_count,
            });
        }

        sort.unstable(Blocks.Branch, map.branches.slice(), void, {}, branch_less);

        const branches = map.branches.const_slice();

        for (0..branches.len -| 1) |index| {
            assert(branches[index].offset < branches[index + 1].offset);
        }

        assert(map.branches.count() <= map.tags.count());

        pairer.nesting_build();
    }

    fn nesting_build(pairer: *Pairer) void {
        const blocks = pairer.map.blocks.slice();

        assert(pairer.map.branches.count() <= pairer.map.tags.count());
        assert(blocks.len <= pairer.map.tags.count());

        var place: Blocks.Place = .{ .block = null, .part = 0 };

        for (pairer.map.branches.const_slice()) |event| {
            const block = &blocks[event.block];

            switch (event.kind) {
                .close => {
                    assert(place.block.? == event.block);

                    place = .{ .block = block.parent, .part = block.part };
                },
                .divide => {
                    assert(place.block.? == event.block);
                    assert(event.part == place.part + 1);

                    place.part = event.part;
                },
                .open => {
                    const same_region = if (!pairer.map.has_isolated)
                        true
                    else if (place.block) |parent|
                        enclosing_region(blocks, parent) == enclosing_region(blocks, event.block)
                    else
                        true;

                    block.loop = if (same_region) loop_around(blocks, place) else null;

                    if (block.item == null) {
                        if (block.loop) |loop_index| {
                            block.item = pairer.item_of_loop(block, loop_index);
                        }
                    }

                    block.parent = place.block;
                    block.part = place.part;
                    block.recurring = if (same_region) is_recurring(blocks, place) else false;
                    place = .{ .block = event.block, .part = event.part };
                },
            }
        }

        assert(place.block == null);
        assert(place.part == 0);

        loop_heights_build(blocks);
    }

    fn close_named(pairer: *Pairer, tag: Blocks.Tag, target: []const u8) void {
        assert(tag.span.length > 0);
        assert(target.len <= std.math.maxInt(u32));

        if (target.len == 0) return pairer.push_tag(&pairer.map.unmatched_closers, tag);

        const specification = pairer.vocabulary.specification_of(target) orelse {
            return pairer.close_unknown(tag, target);
        };

        if (!specification.opens()) return pairer.push_tag(&pairer.map.unmatched_closers, tag);

        const depth = pairer.frame_named(target) orelse {
            return pairer.push_tag(&pairer.map.unmatched_closers, tag);
        };

        const frame = pairer.map.stack.get(depth);

        if (!pairer.closer_matches(specification, &.{ .open = frame.open, .tag = tag })) {
            return pairer.push_tag(&pairer.map.unmatched_closers, tag);
        }

        pairer.close_frame(depth, tag);
    }

    fn close_frame(pairer: *Pairer, depth: u32, tag: Blocks.Tag) void {
        assert(depth < pairer.map.stack.count());
        assert(tag.span.offset >= pairer.map.stack.get(depth).open.span.end());

        for (0..block_depth_max) |_| {
            if (pairer.map.stack.count() <= depth + 1) break;

            pairer.pop_unclosed();
        }

        assert(pairer.map.stack.count() == depth + 1);

        const frame = pairer.map.stack.pop() orelse unreachable;
        const harvest = pairer.harvest_known(depth, frame.open);
        const span = Span.between(.{ .start = frame.open.span.offset, .stop = tag.span.end() });

        pairer.push_block(&pairer.block_of(frame.open, tag, harvest, span));
    }

    fn close_unknown(pairer: *Pairer, tag: Blocks.Tag, target: []const u8) void {
        assert(target.len > 0);
        assert(tag.span.length > 0);

        const found = pairer.pending_named(target) orelse {
            return pairer.push_tag(&pairer.map.unmatched_closers, tag);
        };

        const entry = pairer.map.pending.get(found);

        for (0..block_depth_max) |_| {
            if (pairer.map.stack.count() <= entry.depth) break;

            pairer.pop_unclosed();
        }

        assert(pairer.map.stack.count() == entry.depth);

        const first = pairer.map.intermediates.count();
        var moved: u32 = 0;

        for (pairer.map.pending.const_slice()[found + 1 ..]) |held| {
            assert(held.depth == entry.depth);

            if (held.kind == .opener) continue;

            pairer.map.intermediates.push(held.tag);
            moved += 1;
        }

        pairer.map.pending.truncate(found);

        const harvest: Harvest = .{ .count = moved, .first = first };
        const span = Span.between(.{ .start = entry.tag.span.offset, .stop = tag.span.end() });

        pairer.push_block(&pairer.block_of(entry.tag, tag, harvest, span));
    }

    fn closer_matches(
        pairer: *const Pairer,
        specification: *const TagSpecification,
        tags: *const TagPair,
    ) bool {
        assert(specification.closer != .none);
        assert(tags.tag.span.offset >= tags.open.span.end());

        const name = tags.tag.name(pairer.tokens, pairer.source);
        const contents = tags.tag.contents(pairer.tokens, pairer.source);

        if (specification.closer == .any) return true;
        if (!std.mem.startsWith(u8, contents, name)) return false;

        const rest = contents[name.len..];

        switch (specification.closer) {
            .any => unreachable,
            .bare => return rest.len == 0,
            .named => {
                if (rest.len == 0) return true;
                if (rest[0] != ' ') return false;

                const mode = arguments_module.mode_of(specification.arguments);
                var arguments = tags.open.arguments(pairer.tokens, pairer.source, mode);
                const first = arguments.next() orelse return false;

                return std.mem.eql(u8, rest[1..], first.text(pairer.source));
            },
            .none => unreachable,
        }
    }

    fn frame_named(pairer: *const Pairer, target: []const u8) ?u32 {
        assert(target.len > 0);

        const stack = pairer.map.stack.const_slice();

        assert(stack.len <= block_depth_max);

        for (0..stack.len) |step_index| {
            const index = stack.len - 1 - step_index;
            const name = stack[index].open.name(pairer.tokens, pairer.source);

            if (std.mem.eql(u8, name, target)) {
                assert(index < stack.len);

                return @intCast(index);
            }
        }

        return null;
    }

    fn harvest_known(pairer: *Pairer, depth: u32, open: Blocks.Tag) Harvest {
        assert(depth == pairer.map.stack.count());
        assert(open.span.length > 0);

        const name = open.name(pairer.tokens, pairer.source);
        const specification = pairer.vocabulary.specification_of(name) orelse unreachable;
        const boundary = pairer.pending_boundary(depth);
        const first = pairer.map.intermediates.count();
        var last: ?u32 = null;
        var moved: u32 = 0;

        for (pairer.map.pending.const_slice()[boundary..]) |entry| {
            assert(entry.depth == depth + 1);

            if (entry.kind == .opener) continue;

            if (pairer.intermediate_accepted(
                specification,
                &.{ .open = open, .tag = entry.tag },
                &last,
            )) {
                pairer.map.intermediates.push(entry.tag);
                moved += 1;
            } else {
                pairer.push_tag(&pairer.map.unmatched_intermediates, entry.tag);
            }
        }

        pairer.map.pending.truncate(boundary);

        assert(pairer.map.intermediates.count() == first + moved);

        return .{ .count = moved, .first = first };
    }

    fn intermediate(pairer: *Pairer, tag: Blocks.Tag, name: []const u8) void {
        assert(name.len > 0);
        assert(tag.span.length > 0);

        if (pairer.intermediate_closes(tag, name)) {
            const depth = pairer.map.stack.count() - 1;

            return pairer.close_frame(depth, tag);
        }

        pairer.pending_push(.intermediate, tag);
    }

    fn intermediate_accepted(
        pairer: *const Pairer,
        specification: *const TagSpecification,
        tags: *const TagPair,
        last: *?u32,
    ) bool {
        assert(tags.tag.span.offset >= tags.open.span.end());

        const name = tags.tag.name(pairer.tokens, pairer.source);
        const index = specification.intermediate_of(name) orelse return false;
        const held = specification.intermediates[index];

        if (held.arguments == .none) {
            const arguments = tags.tag.arguments(pairer.tokens, pairer.source, .smart);
            if (arguments.count() > 0) return false;
        }

        if (held.keyword) |keyword| {
            const contents = tags.open.contents(pairer.tokens, pairer.source);

            if (!arguments_module.keyword_present(
                specification.arguments,
                &.{
                    .contents = contents,
                    .grammar = .{ .python_version = pairer.vocabulary.python_version },
                    .keyword = keyword,
                },
            )) {
                return false;
            }
        }

        if (last.*) |previous| {
            if (index < previous) return false;

            if (index == previous) {
                if (!held.repeats) return false;
            }
        }

        last.* = index;

        return true;
    }

    fn intermediate_closes(pairer: *const Pairer, tag: Blocks.Tag, name: []const u8) bool {
        assert(name.len > 0);
        assert(tag.span.length > 0);

        if (pairer.map.stack.count() == 0) return false;

        const frame = pairer.map.stack.get(pairer.map.stack.count() - 1);
        const opened = frame.open.name(pairer.tokens, pairer.source);
        const specification = pairer.vocabulary.specification_of(opened) orelse unreachable;
        const index = specification.intermediate_of(name) orelse return false;
        const held = specification.intermediates[index];

        if (!held.arguments_close) return false;

        const arguments = tag.arguments(pairer.tokens, pairer.source, .smart);
        const argued = arguments.count() > 0;

        if (argued) assert(held.arguments == .none);

        return argued;
    }

    fn open_known(pairer: *Pairer, tag: Blocks.Tag) void {
        assert(tag.span.end() <= pairer.source.len);
        assert(pairer.map.stack.count() <= block_depth_max);

        if (pairer.map.stack.count() >= block_depth_max) {
            pairer.push_tag(&pairer.map.unmatched_openers, tag);
            pairer.too_deep = true;

            return;
        }

        pairer.map.stack.push(.{ .open = tag });

        assert(pairer.map.stack.count() > 0);
    }

    fn pending_boundary(pairer: *const Pairer, depth: u32) u32 {
        const pending = pairer.map.pending.const_slice();
        var boundary: u32 = @intCast(pending.len);

        for (0..pending.len) |_| {
            if (boundary == 0) break;
            if (pending[boundary - 1].depth <= depth) break;

            boundary -= 1;
        }

        assert(boundary <= pending.len);

        return boundary;
    }

    fn pending_named(pairer: *const Pairer, target: []const u8) ?u32 {
        assert(target.len > 0);

        const pending = pairer.map.pending.const_slice();

        for (0..pending.len) |step_index| {
            const index = pending.len - 1 - step_index;
            const entry = pending[index];

            if (entry.kind != .opener) continue;

            const name = entry.tag.name(pairer.tokens, pairer.source);

            if (std.mem.eql(u8, name, target)) {
                assert(index < pending.len);

                return @intCast(index);
            }
        }

        return null;
    }

    fn pending_push(pairer: *Pairer, kind: Blocks.Pending.Kind, tag: Blocks.Tag) void {
        assert(tag.span.length > 0);
        assert(pairer.map.pending.count() < pairer.map.pending.capacity());

        pairer.map.pending.push(.{ .depth = pairer.map.stack.count(), .kind = kind, .tag = tag });
    }

    fn pop_unclosed(pairer: *Pairer) void {
        assert(pairer.map.stack.count() > 0);

        const frame = pairer.map.stack.pop() orelse unreachable;
        const depth = pairer.map.stack.count();
        const harvest = pairer.harvest_known(depth, frame.open);

        pairer.push_tag(&pairer.map.unmatched_openers, frame.open);

        const tail: ?Blocks.Tag = if (harvest.count == 0)
            null
        else
            pairer.map.intermediates.get(harvest.first + harvest.count - 1);

        if (tail) |held| assert(held.span.offset > frame.open.span.offset);

        const opened = frame.open.span;
        const span = if (tail) |held| Span.between(.{
            .start = opened.offset,
            .stop = held.span.end(),
        }) else opened;
        const no_closer: ?Blocks.Tag = null;

        pairer.push_block(&pairer.block_of(frame.open, no_closer, harvest, span));
    }

    fn block_of(
        pairer: *const Pairer,
        open: Blocks.Tag,
        close: ?Blocks.Tag,
        harvest: Harvest,
        span: Span,
    ) Blocks.Block {
        assert(open.span.offset == span.offset);
        assert(harvest.first + harvest.count == pairer.map.intermediates.count());
        if (close) |held| assert(held.span.end() == span.end());

        const name = open.name(pairer.tokens, pairer.source);
        const specification = pairer.vocabulary.specification_of(name);
        const repetition = if (specification) |held| held.repetition else .required;
        const branching = harvest.count > 0 or repetition != .required;
        const condition: Span = if (branching)
            open.condition(pairer.tokens, pairer.source)
        else
            .empty;

        return .{
            .close = close,
            .exhaustive = if (specification) |held| pairer.is_exhaustive(held, harvest) else true,
            .intermediate_count = harvest.count,
            .intermediate_first = harvest.first,
            .isolated = false,
            .item = if (specification) |held| pairer.item_of(held, condition) else null,
            .loop = null,
            .loop_height = 0,
            .open = open,
            .parent = null,
            .part = 0,
            .recurring = false,
            .repetition = repetition,
            .span = span,
            .subject = pairer.subject_of(condition, repetition),
        };
    }

    fn is_exhaustive(
        pairer: *const Pairer,
        specification: *const TagSpecification,
        harvest: Harvest,
    ) bool {
        assert(specification.opens());
        assert(harvest.first + harvest.count == pairer.map.intermediates.count());

        if (harvest.count == 0) return false;

        const last = pairer.map.intermediates.get(harvest.first + harvest.count - 1);
        const name = last.name(pairer.tokens, pairer.source);
        const index = specification.intermediate_of(name) orelse unreachable;

        return !specification.intermediates[index].repeats;
    }

    fn item_of(
        pairer: *const Pairer,
        specification: *const TagSpecification,
        condition: Span,
    ) ?Blocks.Block.Item {
        assert(specification.opens());
        assert(condition.end() <= pairer.source.len);

        const text = condition.text(pairer.source);
        const negated = std.mem.startsWith(u8, text, negation);
        const held = if (negated) bits_module.trim_space(text[negation.len..]) else text;

        if (specification.item_first) |first| {
            if (std.mem.eql(u8, held, first)) return .{ .negated = negated, .place = .first };
        }

        if (specification.item_last) |last| {
            if (std.mem.eql(u8, held, last)) return .{ .negated = negated, .place = .last };
        }

        const django_position = pairer.vocabulary.dialect == .django and
            (specification.item_first != null or specification.item_last != null);

        if (!django_position) return null;

        return django_item_of(&.{ .iterable = null, .text = text });
    }

    fn item_of_loop(
        pairer: *const Pairer,
        block: *const Blocks.Block,
        loop_index: u32,
    ) ?Blocks.Block.Item {
        assert(block.span.length > 0);
        assert(loop_index < pairer.map.blocks.count());

        const loop_block = &pairer.map.blocks.const_slice()[loop_index];

        assert(loop_block.repetition == .repeated);

        if (pairer.vocabulary.dialect != .django) return null;
        if (block.subject.length == 0) return null;
        if (loop_block.subject.length == 0) return null;

        const name = block.open.name(pairer.tokens, pairer.source);
        const specification = pairer.vocabulary.specification_of(name) orelse return null;
        const position_tag = specification.item_first != null or specification.item_last != null;

        if (!position_tag) return null;

        const iterable = loop_block.subject.text(pairer.source);
        if (pairer.loop_shadows_iterable(loop_block, iterable)) return null;

        return django_item_of(&.{
            .iterable = iterable,
            .text = block.subject.text(pairer.source),
        });
    }

    fn loop_shadows_iterable(
        pairer: *const Pairer,
        loop_block: *const Blocks.Block,
        iterable: []const u8,
    ) bool {
        assert(loop_block.repetition == .repeated);
        assert(iterable.len > 0);

        const root = iterable_root(iterable);
        if (root.len == 0) return false;

        const condition = loop_block.open.condition(pairer.tokens, pairer.source);
        var arguments: bits_module.Bits = .init(pairer.source, condition, .smart);

        for (0..condition.length + 1) |_| {
            const bit = arguments.next() orelse break;
            const text = bit.text(pairer.source);

            if (std.mem.eql(u8, text, membership)) break;

            var names = std.mem.splitScalar(u8, text, ',');
            var count: usize = 0;

            while (names.next()) |held| {
                count += 1;

                assert(count <= text.len + 1);

                if (std.mem.eql(u8, held, root)) return true;
            }
        }

        return false;
    }

    fn subject_of(
        pairer: *const Pairer,
        condition: Span,
        repetition: Vocabulary.Repetition,
    ) Span {
        assert(condition.end() <= pairer.source.len);

        return switch (repetition) {
            .changed => .empty,
            .optional, .required => condition,
            .repeated => pairer.iterable_of(condition),
        };
    }

    fn iterable_of(pairer: *const Pairer, condition: Span) Span {
        assert(condition.end() <= pairer.source.len);

        var arguments: bits_module.Bits = .init(pairer.source, condition, .smart);
        var held = arguments.next() orelse return .empty;

        for (arguments.position..arguments.end) |_| {
            const next = arguments.next() orelse return .empty;

            if (std.mem.eql(u8, held.text(pairer.source), membership)) return next;

            held = next;
        }

        return .empty;
    }

    fn push_block(pairer: *Pairer, block: *const Blocks.Block) void {
        assert(block.span.offset == block.open.span.offset);
        assert(block.span.length > 0);

        if (pairer.map.blocks.full()) {
            pairer.truncated = pairer.truncated orelse .tags;

            return;
        }

        pairer.map.blocks.push(block.*);
    }

    fn push_tag(pairer: *Pairer, list: *ArrayType(Blocks.Tag), tag: Blocks.Tag) void {
        assert(tag.span.length > 0);
        assert(tag.name_token < pairer.tokens.len);

        if (list.full()) {
            pairer.truncated = pairer.truncated orelse .tags;

            return;
        }

        list.push(tag);
    }

    fn text_inert(pairer: *const Pairer, name: []const u8) bool {
        assert(name.len > 0);

        if (!pairer.text_open()) return false;

        const frame = pairer.map.stack.get(pairer.map.stack.count() - 1);
        const opened = frame.open.name(pairer.tokens, pairer.source);
        const specification = pairer.vocabulary.specification_of(opened) orelse unreachable;

        assert(specification.body == .text);

        if (specification.intermediate_of(name) != null) return false;

        if (pairer.vocabulary.end_prefix) |prefix| {
            if (std.mem.startsWith(u8, name, prefix)) {
                if (std.mem.eql(u8, name[prefix.len..], opened)) return false;
            }
        }

        return true;
    }

    fn text_open(pairer: *const Pairer) bool {
        const depth = pairer.map.stack.count();
        if (depth == 0) return false;

        const frame = pairer.map.stack.get(depth - 1);
        const opened = frame.open.name(pairer.tokens, pairer.source);
        const specification = pairer.vocabulary.specification_of(opened) orelse unreachable;

        assert(depth <= block_depth_max);

        return specification.body == .text;
    }
};

pub const SpanPair = struct {
    earlier: Span,
    later: Span,
};

const ComparisonQuery = struct {
    iterable: ?[]const u8,
    left: []const u8,
    negated: bool,
    right: []const u8,
};

const ItemQuery = struct {
    iterable: ?[]const u8,
    text: []const u8,
};

const LengthQuery = struct {
    iterable: []const u8,
    value: []const u8,
};

const OrderQuery = struct {
    inclusive: bool,
    iterable: ?[]const u8,
    left: []const u8,
    negated: bool,
    right: []const u8,
};

const PlacePair = struct {
    left: Blocks.Place,
    right: Blocks.Place,
};

const TagPair = struct {
    open: Blocks.Tag,
    tag: Blocks.Tag,
};

pub const block_depth_max: u32 = 128;
const item_token_count_max: u32 = 8;
const membership = "in";
const negation = "not ";

const specifications_test = [_]TagSpecification{
    .{
        .intermediates = &.{
            .{ .name = "elif", .repeats = true },
            .{ .name = "else" },
        },
        .name = "if",
    },
    .{ .closer = .none, .name = "csrf_token" },
};

const capacity_test: Document.Capacity = .{
    .diagnostic_count_max = 1 << 4,
    .node_count_max = 1 << 10,
    .tag_count_max = 1 << 9,
    .token_count_max = 1 << 12,
};

pub fn build(
    map: *Blocks,
    source: []const u8,
    tokens: []const Token,
    vocabulary: *const Vocabulary,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    map.clear();

    var truncated: ?Structure.Resource = null;

    collect(map, source, tokens, vocabulary) catch |err| switch (err) {
        error.Overflow => truncated = .tags,
    };

    var pairer: Pairer = .{
        .map = map,
        .source = source,
        .tokens = tokens,
        .too_deep = false,
        .truncated = truncated,
        .vocabulary = vocabulary,
    };

    pairer.run();
    pairer.finish();

    map.is_partial = pairer.too_deep or pairer.truncated != null;

    assert(map.stack.empty());
    assert(map.pending.empty());

    if (pairer.truncated) |resource| return .{ .truncated = resource };
    if (pairer.too_deep) return .too_deep;
    return .complete;
}

fn collect(
    map: *Blocks,
    source: []const u8,
    tokens: []const Token,
    vocabulary: *const Vocabulary,
) error{Overflow}!void {
    assert(map.tags.empty());
    assert(tokens.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    const count: u32 = @intCast(tokens.len);
    var index: u32 = 0;

    for (0..tokens.len) |_| {
        if (index >= count) break;

        const kind = tokens[index].kind;
        const construct = kind == .tag_open or kind == .comment_open;

        if (!construct) {
            index += 1;

            continue;
        }

        const start = index;
        const end = construct_end(tokens, start);
        const name_token = name_in(tokens, .{ .start = start, .end = end });

        index = end;

        const name = name_token orelse continue;

        if (kind == .comment_open) {
            if (!comment_terminates(source, tokens[name], vocabulary)) continue;
        }

        if (map.tags.full()) return error.Overflow;

        map.tags.push(.{
            .name_token = name,
            .span = .between(.{ .start = tokens[start].offset, .stop = tokens[end - 1].end() }),
            .token_end = end,
            .token_start = start,
        });
    }

    assert(index >= count);
}

fn comment_terminates(source: []const u8, token: Token, vocabulary: *const Vocabulary) bool {
    assert(token.kind == .comment_text);
    assert(token.end() <= source.len);

    const text = bits_module.trim_space(token.text(source));
    if (text.len == 0) return false;

    return vocabulary.text_terminates(text);
}

fn loop_heights_build(blocks: []Blocks.Block) void {
    assert(blocks.len <= std.math.maxInt(u32));

    for (0..blocks.len) |distance| {
        const index = blocks.len - 1 - distance;
        const block = &blocks[index];
        const parent = block.parent orelse continue;

        assert(parent < index);

        const height = block.loop_height +| @intFromBool(block.repetition == .repeated);

        blocks[parent].loop_height = @max(blocks[parent].loop_height, height);
    }
}

fn construct_end(tokens: []const Token, start: u32) u32 {
    assert(start < tokens.len);

    const open = tokens[start].kind;
    const close: @TypeOf(open) = if (open == .comment_open) .comment_close else .tag_close;

    assert(open == .tag_open or open == .comment_open);

    var end = start + 1;

    for (start + 1..tokens.len) |position| {
        end = @intCast(position + 1);

        if (tokens[position].kind == close) break;
    }

    assert(end > start);
    assert(end <= tokens.len);

    return end;
}

fn name_in(tokens: []const Token, range: bits_module.Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= tokens.len);

    for (range.start..range.end) |position| {
        const named = switch (tokens[position].kind) {
            .comment_text, .tag_name => true,
            else => false,
        };

        if (named) {
            assert(position < range.end);

            return @intCast(position);
        }
    }

    return null;
}

fn block_less(context: void, left: *const Blocks.Block, right: *const Blocks.Block) bool {
    assert(@TypeOf(context) == void);
    assert(left.span.length > 0);
    assert(right.span.length > 0);

    if (left.span.offset != right.span.offset) return left.span.offset < right.span.offset;
    return left.span.end() < right.span.end();
}

fn branch_less(context: void, left: Blocks.Branch, right: Blocks.Branch) bool {
    assert(@TypeOf(context) == void);
    assert(left.offset < std.math.maxInt(u32));
    assert(right.offset < std.math.maxInt(u32));

    return left.offset < right.offset;
}

fn enclosing_region(blocks: []const Blocks.Block, index: u32) ?u32 {
    assert(index < blocks.len);

    const offset = blocks[index].span.offset;
    var cursor = index;

    assert(offset < std.math.maxInt(u32));

    for (0..index) |_| {
        cursor -= 1;

        const held = &blocks[cursor];

        if (!held.isolated) continue;

        if (held.span.contains(offset)) {
            assert(cursor < index);

            return cursor;
        }
    }

    return null;
}

fn loop_around(blocks: []const Blocks.Block, place: Blocks.Place) ?u32 {
    if (place.block) |block| assert(block < blocks.len);

    const index = place.block orelse return null;
    const around = &blocks[index];

    if (around.loop) |loop| assert(loop < index);

    if (around.repetition == .repeated) {
        if (place.part == 0) return index;
    }

    return around.loop;
}

fn is_recurring(blocks: []const Blocks.Block, place: Blocks.Place) bool {
    if (place.block) |block| assert(block < blocks.len);

    const index = place.block orelse return false;
    const around = &blocks[index];
    const opening = place.part == 0;

    if (around.recurring) assert(around.loop != null);

    if (around.repetition == .repeated) {
        if (opening) return true;
    }

    if (around.item) |item| {
        if (opening != item.negated) return false;
    }

    return around.recurring;
}

fn branch_started(offset: u32, branch: Blocks.Branch) bool {
    assert(offset < std.math.maxInt(u32));
    assert(branch.offset < std.math.maxInt(u32));

    return branch.offset <= offset;
}

fn tag_less(context: void, left: Blocks.Tag, right: Blocks.Tag) bool {
    assert(@TypeOf(context) == void);
    assert(left.span.length > 0);
    assert(right.span.length > 0);

    return left.span.offset < right.span.offset;
}

fn iterable_root(iterable: []const u8) []const u8 {
    assert(iterable.len > 0);

    const before_filter = if (std.mem.cutScalar(u8, iterable, '|')) |pair| pair[0] else iterable;
    const root = if (std.mem.cutScalar(u8, before_filter, '.')) |pair| pair[0] else before_filter;

    assert(root.len <= iterable.len);

    return root;
}

fn django_item_of(query: *const ItemQuery) ?Blocks.Block.Item {
    assert(query.text.len <= std.math.maxInt(u32));
    if (query.iterable) |held| assert(held.len > 0);

    if (query.text.len == 0) return null;

    var tokens: [item_token_count_max][]const u8 = undefined;
    var count: u32 = 0;
    const whole: Span = .{ .length = @intCast(query.text.len), .offset = 0 };
    var bits: bits_module.Bits = .init(query.text, whole, .smart);

    for (0..query.text.len + 1) |_| {
        const bit = bits.next() orelse break;
        if (count >= item_token_count_max) return null;

        tokens[count] = bit.text(query.text);
        count += 1;
    }

    var start: u32 = 0;
    var negated = false;

    for (0..count) |_| {
        if (!std.mem.eql(u8, tokens[start], "not")) break;

        negated = !negated;
        start += 1;
    }

    const rest = tokens[start..count];
    if (rest.len == 1) return django_item_unary(rest[0], negated);

    if (rest.len == 3) {
        return django_item_binary(rest, query.iterable, negated);
    }

    if (rest.len == 4) {
        const is_not = std.mem.eql(u8, rest[1], "is") and std.mem.eql(u8, rest[2], "not");
        if (!is_not) return null;

        return django_item_identity(&.{
            .iterable = query.iterable,
            .left = rest[0],
            .negated = !negated,
            .right = rest[3],
        });
    }

    return null;
}

fn django_item_unary(token: []const u8, negated: bool) ?Blocks.Block.Item {
    assert(token.len > 0);

    if (std.mem.eql(u8, token, "forloop.first")) return .{ .negated = negated, .place = .first };
    if (std.mem.eql(u8, token, "forloop.last")) return .{ .negated = negated, .place = .last };
    if (std.mem.eql(u8, token, "forloop.counter0")) {
        return .{ .negated = !negated, .place = .first };
    }

    if (std.mem.eql(u8, token, "forloop.revcounter0")) {
        return .{ .negated = !negated, .place = .last };
    }

    return null;
}

fn django_item_binary(
    tokens: []const []const u8,
    iterable: ?[]const u8,
    negated: bool,
) ?Blocks.Block.Item {
    assert(tokens.len == 3);
    if (iterable) |held| assert(held.len > 0);

    const left = tokens[0];
    const operator = tokens[1];
    const right = tokens[2];

    if (std.mem.eql(u8, operator, "==")) {
        return django_item_equal_pair(&.{
            .iterable = iterable,
            .left = left,
            .negated = negated,
            .right = right,
        });
    }

    if (std.mem.eql(u8, operator, "!=")) {
        return django_item_equal_pair(&.{
            .iterable = iterable,
            .left = left,
            .negated = !negated,
            .right = right,
        });
    }

    if (std.mem.eql(u8, operator, "is")) {
        return django_item_identity(&.{
            .iterable = iterable,
            .left = left,
            .negated = negated,
            .right = right,
        });
    }

    return django_item_ordered(tokens, iterable, negated);
}

fn django_item_equal_pair(query: *const ComparisonQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    return django_item_equality(query) orelse django_item_equality(&.{
        .iterable = query.iterable,
        .left = query.right,
        .negated = query.negated,
        .right = query.left,
    });
}

fn django_item_ordered(
    tokens: []const []const u8,
    iterable: ?[]const u8,
    negated: bool,
) ?Blocks.Block.Item {
    assert(tokens.len == 3);
    if (iterable) |held| assert(held.len > 0);

    const left = tokens[0];
    const operator = tokens[1];
    const right = tokens[2];

    if (std.mem.eql(u8, operator, "<")) {
        return django_item_order(&.{
            .inclusive = false,
            .iterable = iterable,
            .left = left,
            .negated = negated,
            .right = right,
        });
    }

    if (std.mem.eql(u8, operator, "<=")) {
        return django_item_order(&.{
            .inclusive = true,
            .iterable = iterable,
            .left = left,
            .negated = negated,
            .right = right,
        });
    }

    if (std.mem.eql(u8, operator, ">")) {
        return django_item_order(&.{
            .inclusive = false,
            .iterable = iterable,
            .left = right,
            .negated = negated,
            .right = left,
        });
    }

    if (std.mem.eql(u8, operator, ">=")) {
        return django_item_order(&.{
            .inclusive = true,
            .iterable = iterable,
            .left = right,
            .negated = negated,
            .right = left,
        });
    }

    return null;
}

fn django_item_equality(query: *const ComparisonQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    if (std.mem.eql(u8, query.left, "forloop.counter")) {
        if (integer_equals(query.right, 1)) {
            return .{ .negated = query.negated, .place = .first };
        }

        if (is_length_of(query.iterable, query.right)) {
            return .{ .negated = query.negated, .place = .last };
        }

        return null;
    }

    if (std.mem.eql(u8, query.left, "forloop.counter0")) {
        if (integer_equals(query.right, 0)) {
            return .{ .negated = query.negated, .place = .first };
        }

        return null;
    }

    if (std.mem.eql(u8, query.left, "forloop.revcounter")) {
        if (integer_equals(query.right, 1)) {
            return .{ .negated = query.negated, .place = .last };
        }

        if (is_length_of(query.iterable, query.right)) {
            return .{ .negated = query.negated, .place = .first };
        }

        return null;
    }

    if (std.mem.eql(u8, query.left, "forloop.revcounter0")) {
        if (integer_equals(query.right, 0)) {
            return .{ .negated = query.negated, .place = .last };
        }

        return null;
    }

    return django_item_boolean(query);
}

fn django_item_identity(query: *const ComparisonQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    return django_item_boolean(query) orelse django_item_boolean(&.{
        .iterable = query.iterable,
        .left = query.right,
        .negated = query.negated,
        .right = query.left,
    });
}

fn django_item_boolean(query: *const ComparisonQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    const place: @FieldType(Blocks.Block.Item, "place") = if (std.mem.eql(
        u8,
        query.left,
        "forloop.first",
    ))
        .first
    else if (std.mem.eql(u8, query.left, "forloop.last"))
        .last
    else
        return null;

    if (std.mem.eql(u8, query.right, "True")) {
        return .{ .negated = query.negated, .place = place };
    }

    if (std.mem.eql(u8, query.right, "False")) {
        return .{ .negated = !query.negated, .place = place };
    }

    return null;
}

fn django_item_order(query: *const OrderQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    if (django_item_order_upper(query)) |item| return item;

    return django_item_order_lower(query);
}

fn django_item_order_upper(query: *const OrderQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    const bound_one: i64 = if (query.inclusive) 1 else 2;
    const bound_zero: i64 = if (query.inclusive) 0 else 1;

    if (std.mem.eql(u8, query.left, "forloop.counter")) {
        if (integer_equals(query.right, bound_one)) {
            return .{ .negated = query.negated, .place = .first };
        }

        if (!query.inclusive) {
            if (is_length_of(query.iterable, query.right)) {
                return .{ .negated = !query.negated, .place = .last };
            }
        }

        return null;
    }

    if (std.mem.eql(u8, query.left, "forloop.counter0")) {
        if (integer_equals(query.right, bound_zero)) {
            return .{ .negated = query.negated, .place = .first };
        }

        return null;
    }

    if (std.mem.eql(u8, query.left, "forloop.revcounter")) {
        if (integer_equals(query.right, bound_one)) {
            return .{ .negated = query.negated, .place = .last };
        }

        if (!query.inclusive) {
            if (is_length_of(query.iterable, query.right)) {
                return .{ .negated = !query.negated, .place = .first };
            }
        }

        return null;
    }

    if (std.mem.eql(u8, query.left, "forloop.revcounter0")) {
        if (integer_equals(query.right, bound_zero)) {
            return .{ .negated = query.negated, .place = .last };
        }
    }

    return null;
}

fn django_item_order_lower(query: *const OrderQuery) ?Blocks.Block.Item {
    assert(query.left.len > 0);
    assert(query.right.len > 0);

    const bound_one: i64 = if (query.inclusive) 2 else 1;
    const bound_zero: i64 = if (query.inclusive) 1 else 0;

    if (std.mem.eql(u8, query.right, "forloop.counter")) {
        if (integer_equals(query.left, bound_one)) {
            return .{ .negated = !query.negated, .place = .first };
        }

        if (query.inclusive) {
            if (is_length_of(query.iterable, query.left)) {
                return .{ .negated = query.negated, .place = .last };
            }
        }

        return null;
    }

    if (std.mem.eql(u8, query.right, "forloop.counter0")) {
        if (integer_equals(query.left, bound_zero)) {
            return .{ .negated = !query.negated, .place = .first };
        }

        return null;
    }

    if (std.mem.eql(u8, query.right, "forloop.revcounter")) {
        if (integer_equals(query.left, bound_one)) {
            return .{ .negated = !query.negated, .place = .last };
        }

        if (query.inclusive) {
            if (is_length_of(query.iterable, query.left)) {
                return .{ .negated = query.negated, .place = .first };
            }
        }

        return null;
    }

    if (std.mem.eql(u8, query.right, "forloop.revcounter0")) {
        if (integer_equals(query.left, bound_zero)) {
            return .{ .negated = !query.negated, .place = .last };
        }
    }

    return null;
}

fn integer_equals(text: []const u8, wanted: i64) bool {
    assert(text.len > 0);
    assert(wanted >= 0);

    const digits = if (text[0] == '+') text[1..] else text;
    if (digits.len == 0) return false;

    var value: i64 = 0;

    for (digits) |byte| {
        if (!std.ascii.isDigit(byte)) return false;
        if (value > wanted) return false;

        value = (value * 10) + @as(i64, byte - '0');
    }

    return value == wanted;
}

fn is_length_of(iterable: ?[]const u8, value: []const u8) bool {
    assert(value.len > 0);

    const held = iterable orelse return false;

    return matches_iterable_length(&.{ .iterable = held, .value = value });
}

fn matches_iterable_length(query: *const LengthQuery) bool {
    assert(query.iterable.len > 0);
    assert(query.value.len > 0);

    const suffix = "|length";

    if (query.value.len != query.iterable.len + suffix.len) return false;
    if (!std.mem.endsWith(u8, query.value, suffix)) return false;

    return std.mem.eql(u8, query.value[0..query.iterable.len], query.iterable);
}

fn vocabulary_of(prefix: ?[]const u8) Vocabulary {
    if (prefix) |held| assert(held.len > 0);

    var vocabulary: Vocabulary = .empty;

    vocabulary.end_prefix = prefix;
    vocabulary.specifications = &specifications_test;

    assert(vocabulary.dialect == .html);

    return vocabulary;
}

fn repeated_test(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    parts: []const []const u8,
    middle_count: u32,
) !void {
    assert(parts.len == 3);
    assert(middle_count <= 1 << 8);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, parts[0]);

    for (0..middle_count) |_| try source.appendSlice(gpa, parts[1]);

    try source.appendSlice(gpa, parts[2]);
}

fn paired_test(document: *Document, source: []const u8, prefix: ?[]const u8) !void {
    assert(source.len <= std.math.maxInt(u32));
    if (prefix) |held| assert(held.len > 0);

    const vocabulary = vocabulary_of(prefix);

    document.* = try .init(std.testing.allocator, capacity_test);
    errdefer document.deinit(std.testing.allocator);

    try document.parse(source, &vocabulary);
}

test "the end prefix names the closer" {
    var document: Document = undefined;

    try paired_test(&document, "{% if a %}x{% endif %}", "end");
    defer document.deinit(std.testing.allocator);

    const map = document.blocks();

    try std.testing.expectEqual(1, map.block_slice().len);
    try std.testing.expect(map.block_slice()[0].is_closed());
    try std.testing.expectEqual(0, map.unmatched_closer_slice().len);
}

test "another prefix names another closer" {
    var closed: Document = undefined;

    try paired_test(&closed, "{% if a %}x{% /if %}", "/");
    defer closed.deinit(std.testing.allocator);

    var open: Document = undefined;

    try paired_test(&open, "{% if a %}x{% endif %}", "/");
    defer open.deinit(std.testing.allocator);

    try std.testing.expectEqual(1, closed.blocks().block_slice().len);
    try std.testing.expect(closed.blocks().block_slice()[0].is_closed());
    try std.testing.expectEqual(1, open.blocks().unmatched_opener_slice().len);
    try std.testing.expectEqual(0, open.blocks().unmatched_closer_slice().len);
}

test "a vocabulary without an end prefix closes nothing" {
    var document: Document = undefined;
    const no_prefix: ?[]const u8 = null;

    try paired_test(&document, "{% if a %}x{% endif %}", no_prefix);
    defer document.deinit(std.testing.allocator);

    const map = document.blocks();

    try std.testing.expectEqual(1, map.unmatched_opener_slice().len);
    try std.testing.expectEqual(0, map.unmatched_closer_slice().len);

    for (map.block_slice()) |*block| {
        try std.testing.expect(!block.is_closed());
    }
}

test "the innermost block at an offset is the shortest that covers it" {
    const source = "{% if a %}{% for b in c %}X{% endfor %}{% endif %}";
    var document: Document = undefined;

    try paired_test(&document, source, "end");
    defer document.deinit(std.testing.allocator);

    const offset: u32 = @intCast(std.mem.findScalar(u8, source, 'X') orelse unreachable);
    const found = document.blocks().innermost_at(offset);
    const innermost = found orelse return error.TestUnexpectedResult;

    try std.testing.expectEqualStrings("for", innermost.open.name(document.tokens(), source));
}

test "an if keeps every elif branch however many it holds" {
    const gpa = std.testing.allocator;
    const vocabulary = vocabulary_of("end");
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var document: Document = try .init(gpa, capacity_test);
    defer document.deinit(gpa);

    const parts = [_][]const u8{ "{% if a %}", "{% elif b %}", "{% else %}{% endif %}" };

    try repeated_test(gpa, &source, &parts, 40);
    try document.parse(source.items, &vocabulary);

    const kept = document.blocks().block_slice()[0];

    try std.testing.expect(kept.is_closed());
    try std.testing.expectEqual(41, kept.intermediate_count);
    try std.testing.expectEqual(0, document.blocks().unmatched_intermediate_slice().len);
}

test "tags that open no block never count against the pairing" {
    const gpa = std.testing.allocator;
    const vocabulary = vocabulary_of("end");
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var document: Document = try .init(gpa, capacity_test);
    defer document.deinit(gpa);

    const cases = [_][3][]const u8{
        .{ "{% if a %}", "{% csrf_token %}", "{% endif %}" },
        .{ "{% if a %}", "{% translate 'x' %}", "{% endif %}" },
        .{ "", "{% static 'a.png' %}", "" },
    };

    for (cases) |parts| {
        try repeated_test(gpa, &source, &parts, block_depth_max + 1);
        try document.parse(source.items, &vocabulary);

        const map = document.blocks();

        try std.testing.expectEqual(0, map.unmatched_closer_slice().len);
        try std.testing.expectEqual(0, map.unmatched_opener_slice().len);

        for (map.block_slice()) |*block| try std.testing.expect(block.is_closed());
    }
}

test "an opener past the block depth reports the depth exceeded" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var document: Document = try .init(gpa, capacity_test);
    defer document.deinit(gpa);

    const vocabulary = vocabulary_of("end");
    const parts = [_][]const u8{ "", "{% if a %}", "" };
    const map = document.blocks();

    try repeated_test(gpa, &source, &parts, block_depth_max);
    try document.parse(source.items, &vocabulary);
    try std.testing.expectEqual(block_depth_max, map.unmatched_opener_slice().len);
    try repeated_test(gpa, &source, &parts, block_depth_max + 1);

    const refused = document.parse(source.items, &vocabulary);

    try std.testing.expectError(error.BlockDepthExceeded, refused);
    try std.testing.expectEqual(block_depth_max + 1, map.unmatched_opener_slice().len);
}

test "a vocabulary that pairs nothing leaves tags past the block depth unpaired without an error" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var document: Document = try .init(gpa, capacity_test);
    defer document.deinit(gpa);

    const parts = [_][]const u8{ "", "{% csrf_token %}", "" };

    try repeated_test(gpa, &source, &parts, block_depth_max + 1);
    try document.parse(source.items, &.empty);
    try std.testing.expectEqual(0, document.blocks().tag_slice().len);
    try std.testing.expectEqual(0, document.blocks().block_slice().len);
    try std.testing.expect(document.node_count() > block_depth_max);
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Category = @import("category.zig").Category;
const Span = @import("../stdx.zig").bounded.Span;
const StaticAllocator = @import("../stdx.zig").StaticAllocator;
const dump = @import("testing/dump.zig").dump;

pub const Structure = union(enum) {
    complete,
    too_deep,
    truncated: Resource,

    pub const Resource = enum {
        bindings,
        checks,
        diagnostics,
        events,
        facts,
        lines,
        nodes,
        references,
        scopes,
        tags,
        tokens,
    };
};

pub const Step = union(enum) {
    enter: u32,
    leave: u32,
};

pub const ChildLink = struct {
    child: u32,
    node: u32,
};

pub const Limits = struct {
    diagnostic_count_max: u32,
    node_count_max: u32,
};

pub const SiblingLink = struct {
    node: u32,
    sibling: u32,
};

pub const TokenEnd = struct {
    node: u32,
    token_end: u32,
};

pub const Checkpoint = struct {
    index: u32,
};

pub fn TreeType(comptime Kind: type) type {
    comptime kind_check(Kind);

    return struct {
        diagnostics: ArrayType(Kind.Diagnostic),
        is_spliced: bool = false,
        nodes: ArrayType(Node),
        rises: if (has_rises) ArrayType(Rise) else void,

        const Tree = @This();
        pub const CapacityError = error{Truncated};
        pub const Diagnostic = Kind.Diagnostic;

        const Climb = struct {
            at: u32,
            root: u32,
            stage: enum { above, below },

            fn seek(climb: *Climb, tree: *const Tree) void {
                assert(climb.stage == .above);
                assert(climb.at < tree.count());

                if (tree.sibling_next_of(climb.at)) |sibling| {
                    climb.at = sibling - 1;
                    climb.stage = .below;
                } else if (tree.parent_of(climb.at)) |above| {
                    climb.at = above;
                } else {
                    climb.at = tree.count() - 1;
                    climb.stage = .below;
                }
            }

            fn step(climb: *Climb, tree: *const Tree) ?u32 {
                assert(climb.at < tree.count());
                assert(climb.root < tree.count());

                switch (climb.stage) {
                    .above => climb.seek(tree),
                    .below => {
                        const above = tree.parent_of(climb.at).?;
                        if (above == climb.root) return climb.at;

                        climb.at = above;
                    },
                }

                return null;
            }
        };

        const Rise = struct {
            call: if (has_calls) u32 else void,
            top: u32,
        };

        pub const Node = struct {
            child_first: u32,
            kind: Kind,
            parent: u32,
            sibling_next: u32,
            token_end: u32,
            token_start: u32,

            pub fn span(node: *const Node, comptime T: type, tokens: []const T) Span {
                comptime positioned_check(T);

                assert(node.token_start <= node.token_end);
                assert(node.token_end <= tokens.len);

                const offset = if (node.token_start < tokens.len)
                    tokens[node.token_start].offset
                else
                    end_of(T, tokens);

                assert(offset <= end_of(T, tokens));

                if (node.token_end <= node.token_start) return .{ .offset = offset, .length = 0 };

                const end = tokens[node.token_end - 1].end();

                assert(end >= offset);

                return .{ .offset = offset, .length = end - offset };
            }
        };

        const call_none = if (has_calls) sentinel else {};
        const has_calls = @hasDecl(Kind, "is_call");
        const has_rises = @hasDecl(Kind, "is_boundary");

        pub fn init(
            gpa: std.mem.Allocator,
            limits: Limits,
        ) std.mem.Allocator.Error!Tree {
            assert(limits.node_count_max > 0);
            assert(limits.diagnostic_count_max > 0);

            var diagnostics: ArrayType(Diagnostic) = try .init(gpa, limits.diagnostic_count_max);
            errdefer diagnostics.deinit(gpa);

            var nodes: ArrayType(Node) = try .init(gpa, limits.node_count_max);
            errdefer nodes.deinit(gpa);

            const rises = if (has_rises)
                try ArrayType(Rise).init(gpa, limits.node_count_max)
            else {};

            assert(diagnostics.capacity() == limits.diagnostic_count_max);
            assert(nodes.capacity() == limits.node_count_max);

            return .{ .diagnostics = diagnostics, .nodes = nodes, .rises = rises };
        }

        pub fn deinit(tree: *Tree, gpa: std.mem.Allocator) void {
            assert(tree.nodes.capacity() > 0);
            assert(tree.diagnostics.capacity() > 0);

            if (has_rises) tree.rises.deinit(gpa);

            tree.nodes.deinit(gpa);
            tree.diagnostics.deinit(gpa);
            tree.* = undefined;
        }

        fn ancestor_of(tree: *const Tree, node: u32, kind: Kind) ?u32 {
            assert(node < tree.count());
            assert(kind.is_node());

            var at_node = node;

            for (0..tree.count()) |_| {
                at_node = tree.parent_of(at_node) orelse return null;

                assert(at_node < node);

                if (tree.kind_at(at_node) == kind) return at_node;
            }

            return null;
        }

        pub fn append(tree: *Tree, node: *const Node) void {
            assert(node.kind.is_node());

            const parent = link_of(node.parent);
            if (parent) |held| assert(held < tree.count());

            if (has_rises) tree.rises.push(tree.rise_under(parent));

            tree.nodes.push(node.*);
        }

        pub fn append_all(tree: *Tree, copied: *const Tree) void {
            assert(tree.count() == 0);
            assert(copied.count() <= tree.nodes.capacity());

            if (has_rises) tree.rises.push_slice(copied.rises.const_slice());

            tree.nodes.push_slice(copied.nodes.const_slice());
        }

        pub fn at(tree: *const Tree, index: u32) Node {
            assert(index < tree.count());

            const node = tree.nodes.get(index);

            assert(node.kind.is_node());
            assert(node.token_start <= node.token_end);
            if (node.parent != sentinel) assert(node.parent < index);

            return node;
        }

        pub fn clear(tree: *Tree) void {
            tree.diagnostics.clear();
            tree.nodes.clear();

            if (has_rises) tree.rises.clear();

            assert(tree.count() == 0);
            assert(tree.nodes.capacity() > 0);
            assert(tree.diagnostics.empty());
        }

        pub fn count(tree: *const Tree) u32 {
            assert(tree.nodes.count() <= tree.nodes.capacity());

            return tree.nodes.count();
        }

        pub fn kind_at(tree: *const Tree, index: u32) Kind {
            assert(index < tree.count());

            const kind = tree.nodes.get(index).kind;

            assert(kind.is_node());

            return kind;
        }

        pub fn diagnostic_slice(tree: *const Tree) []const Diagnostic {
            assert(tree.diagnostics.count() <= tree.diagnostics.capacity());

            return tree.diagnostics.const_slice();
        }

        pub fn child_first_of(tree: *const Tree, node: u32) ?u32 {
            assert(node < tree.count());

            const child = link_of(tree.at(node).child_first);

            if (child) |held| assert(held > node);
            if (child) |held| assert(held < tree.count());

            return child;
        }

        pub fn child_last_of(tree: *const Tree, node: u32) ?u32 {
            assert(node < tree.count());

            const first = tree.child_first_of(node) orelse return null;
            if (tree.is_spliced) return tree.child_last_linked(node);

            var climb: Climb = .{ .at = node, .root = node, .stage = .above };
            var held = first;

            for (node..tree.count()) |_| {
                held = tree.sibling_next_of(held) orelse return held;

                if (climb.step(tree)) |last| {
                    assert(tree.sibling_next_of(last) == null);

                    return last;
                }
            }

            unreachable;
        }

        fn child_last_linked(tree: *const Tree, node: u32) u32 {
            assert(tree.is_spliced);
            assert(node < tree.count());

            var held = tree.child_first_of(node).?;

            for (0..tree.count()) |_| {
                held = tree.sibling_next_of(held) orelse break;
            }

            assert(tree.parent_of(held).? == node);

            return held;
        }

        pub fn descendant_last_of(tree: *const Tree, node: u32) u32 {
            assert(node < tree.count());

            var current = node;

            for (0..node + 1) |_| {
                if (tree.sibling_next_of(current)) |sibling| {
                    const last = sibling - 1;

                    assert(last >= node);

                    return last;
                }

                current = tree.parent_of(current) orelse break;
            }

            const last = tree.count() - 1;

            assert(last >= node);

            return last;
        }

        pub fn innermost_at(
            tree: *const Tree,
            comptime T: type,
            tokens: []const T,
            offset: u32,
        ) ?u32 {
            assert(tokens.len <= std.math.maxInt(u32));

            var found: ?u32 = null;
            var narrowest: u32 = std.math.maxInt(u32);

            for (tree.nodes.const_slice(), 0..) |node, index| {
                const span = node.span(T, tokens);
                if (span.offset > offset) continue;
                if (offset > span.end()) continue;

                if (span.length < narrowest) {
                    found = @intCast(index);
                    narrowest = span.length;
                }
            }

            if (found == null) assert(narrowest == std.math.maxInt(u32));

            const innermost = found orelse return null;

            assert(innermost < tree.count());
            assert(tree.at(innermost).span(T, tokens).length == narrowest);

            return innermost;
        }

        pub fn sibling_next_of(tree: *const Tree, node: u32) ?u32 {
            assert(node < tree.count());

            const sibling = link_of(tree.at(node).sibling_next);

            if (sibling) |held| assert(held > node);
            if (sibling) |held| assert(held < tree.count());

            return sibling;
        }

        pub fn sibling_previous_of(tree: *const Tree, node: u32) ?u32 {
            assert(node < tree.count());

            const parent = tree.parent_of(node) orelse return null;
            if (tree.child_first_of(parent) == node) return null;

            var held = node - 1;

            for (0..node) |_| {
                const above = tree.parent_of(held) orelse return null;

                if (above == parent) {
                    assert(tree.sibling_next_of(held) == node);

                    return held;
                }

                held = above;
            }

            return null;
        }

        pub fn parent_of(tree: *const Tree, node: u32) ?u32 {
            assert(node < tree.count());

            const parent = link_of(tree.at(node).parent);

            if (parent) |held| assert(tree.at(held).child_first <= node);

            return parent;
        }

        pub fn push(tree: *Tree, kind: Kind, parent: ?u32, token_start: u32) CapacityError!void {
            assert(kind.is_node());
            assert(token_start != sentinel);
            if (parent) |held| assert(held < tree.count());

            if (tree.nodes.full()) return error.Truncated;

            tree.append(&.{
                .child_first = sentinel,
                .kind = kind,
                .parent = parent orelse sentinel,
                .sibling_next = sentinel,
                .token_end = sentinel,
                .token_start = token_start,
            });
        }

        pub fn rise_of(tree: *const Tree, node: u32) Rise {
            comptime assert(has_rises);

            assert(node < tree.count());
            assert(tree.rises.count() == tree.count());

            const rise = tree.rises.get(node);

            assert(rise.top <= node);
            if (has_calls) assert(rise.call == sentinel or rise.call < node);

            return rise;
        }

        fn rise_under(tree: *const Tree, parent: ?u32) Rise {
            if (parent) |held| assert(held < tree.count());

            assert(tree.rises.count() == tree.count());

            const alone: Rise = .{ .call = call_none, .top = tree.count() };
            const held = parent orelse return alone;
            const kind = tree.kind_at(held);
            if (kind.is_boundary()) return alone;

            const above = tree.rises.get(held);

            assert(above.top <= held);

            if (!has_calls) return above;
            if (above.call != sentinel) return above;

            return .{ .call = if (kind.is_call()) held else sentinel, .top = above.top };
        }

        pub fn push_diagnostic(tree: *Tree, held: Diagnostic) CapacityError!void {
            const spanned = comptime @typeInfo(Diagnostic) == .@"struct";

            if (spanned) assert(held.span.length <= std.math.maxInt(u32) - held.span.offset);
            assert(tree.diagnostics.count() <= tree.diagnostics.capacity());
            assert(tree.diagnostics.capacity() > 0);

            if (tree.diagnostics.full()) return error.Truncated;

            tree.diagnostics.push(held);
        }

        pub fn set_child_first(tree: *Tree, link: ChildLink) void {
            assert(link.node < tree.count());
            assert(link.child != link.node);
            assert(link.child > link.node);
            assert(link.child < tree.count());
            assert(tree.at(link.node).child_first == sentinel);

            tree.nodes.slice()[link.node].child_first = link.child;
        }

        pub fn set_sibling_next(tree: *Tree, link: SiblingLink) void {
            assert(link.node < tree.count());
            assert(link.sibling != link.node);
            assert(link.sibling > link.node);
            assert(link.sibling < tree.count());
            assert(tree.at(link.node).sibling_next == sentinel);

            tree.nodes.slice()[link.node].sibling_next = link.sibling;
        }

        pub fn set_token_end(tree: *Tree, end: TokenEnd) void {
            assert(end.node < tree.count());
            assert(end.token_end >= tree.at(end.node).token_start);
            assert(end.token_end != sentinel);
            assert(tree.at(end.node).token_end == sentinel);

            tree.nodes.slice()[end.node].token_end = end.token_end;
        }

        pub fn slice(tree: *const Tree) []const Node {
            assert(tree.nodes.count() <= tree.nodes.capacity());

            return tree.nodes.const_slice();
        }

        pub fn verify(
            tree: *const Tree,
            comptime T: type,
            tokens: []const T,
            source: []const u8,
        ) void {
            assert(tokens.len <= std.math.maxInt(u32));
            assert(source.len <= std.math.maxInt(u32));

            const node_count = tree.count();

            for (tree.slice(), 0..) |node, index| {
                const held: u32 = @intCast(index);

                assert(node.token_start <= node.token_end);
                assert(node.token_end <= tokens.len);
                assert(node.span(T, tokens).end() <= source.len);

                if (tree.child_first_of(held)) |child| assert(child < node_count);
                if (tree.parent_of(held)) |parent| assert(parent < node_count);
                if (tree.sibling_next_of(held)) |sibling| assert(sibling < node_count);

                if (tree.parent_of(held)) |parent| {
                    const outer = tree.nodes.get(parent);

                    assert(outer.token_start <= node.token_start);
                    assert(node.token_end <= outer.token_end);
                }

                if (tree.sibling_next_of(held)) |sibling| {
                    assert(tree.parent_of(sibling) == tree.parent_of(held));
                    assert(node.token_end <= tree.nodes.get(sibling).token_start);
                }
            }

            var steps = walk(Tree, tree);
            var step_count: u32 = 0;

            for (0..steps.step_max) |_| {
                const step = steps.next() orelse break;

                switch (step) {
                    .enter, .leave => |entered| assert(entered < node_count),
                }

                step_count += 1;
            }

            assert(step_count == 2 * node_count);
        }
    };
}

pub fn EventsType(comptime Kind: type) type {
    comptime kind_check(Kind);

    return struct {
        chain: []?Kind,
        depth: u32,
        frames: []Frame,
        items: ArrayType(Event),
        open: []u32,
        outcome: Structure,

        const Events = @This();
        const Tree = TreeType(Kind);

        pub const Event = union(enum) {
            anchor: Anchor,
            finish,
            layout: u32,
            start: Start,
            token: u32,
            tombstone,
        };

        pub const Anchor = struct {
            forward_parent: u32,
        };

        pub const Start = struct {
            forward_parent: u32,
            kind: Kind,
        };

        const Frame = struct {
            child_last: u32,
            node: u32,
            token_start: u32,
        };

        const Replay = struct {
            attributed: u32,
            depth: u32,
            events: *Events,
            outcome: Structure,
            position: u32,
            tree: *Tree,

            const ChainStart = struct {
                forward_parent: u32,
                kind: ?Kind,
            };

            fn run(replay_state: *Replay) Structure {
                assert(replay_state.tree.count() == 0);

                const event_count = replay_state.events.count();

                for (0..event_count) |index| {
                    switch (replay_state.events.items.get(@intCast(index))) {
                        .anchor => |anchor| replay_state.open_chain(.{
                            .forward_parent = anchor.forward_parent,
                            .kind = null,
                        }),
                        .finish => replay_state.close(),
                        .layout => |position| replay_state.skip(position),
                        .start => |held| replay_state.open_chain(.{
                            .forward_parent = held.forward_parent,
                            .kind = held.kind,
                        }),
                        .token => |position| replay_state.advance(position),
                        .tombstone => {},
                    }
                }

                while (replay_state.depth > 0) {
                    replay_state.close();
                }

                assert(replay_state.depth == 0);
                assert(replay_state.tree.count() <= event_count);

                return replay_state.outcome;
            }

            fn advance(replay_state: *Replay, position: u32) void {
                assert(position != sentinel);
                assert(position >= replay_state.position);
                assert(replay_state.attributed <= replay_state.position);

                replay_state.position = position + 1;
                replay_state.attributed = replay_state.position;
            }

            fn close(replay_state: *Replay) void {
                if (replay_state.depth == 0) return;

                replay_state.depth -= 1;

                const frame = replay_state.events.frames[replay_state.depth];
                if (frame.node == sentinel) return;

                const child_end = if (frame.child_last == sentinel)
                    frame.token_start
                else
                    replay_state.tree.at(frame.child_last).token_end;

                const token_end = @max(replay_state.attributed, frame.token_start, child_end);

                assert(token_end <= replay_state.position);
                assert(frame.node < replay_state.tree.count());

                replay_state.tree.set_token_end(.{
                    .node = frame.node,
                    .token_end = token_end,
                });
            }

            fn link(replay_state: *Replay, index: u32) void {
                assert(replay_state.depth > 0);
                assert(index < replay_state.tree.count());

                const parent = &replay_state.events.frames[replay_state.depth - 1];

                assert(replay_state.tree.at(index).parent == parent.node);
                if (parent.child_last != sentinel) assert(parent.child_last < index);

                if (parent.child_last == sentinel) {
                    if (parent.node != sentinel) {
                        replay_state.tree.set_child_first(.{
                            .child = index,
                            .node = parent.node,
                        });
                    }
                } else {
                    replay_state.tree.set_sibling_next(.{
                        .node = parent.child_last,
                        .sibling = index,
                    });
                }

                parent.child_last = index;
            }

            fn open(replay_state: *Replay, kind: Kind) void {
                assert(kind.is_node());

                if (replay_state.depth >= replay_state.events.frames.len) {
                    replay_state.outcome = .too_deep;

                    return;
                }

                const depth = replay_state.depth;
                const frames = replay_state.events.frames;
                const parent = if (depth == 0) null else link_of(frames[depth - 1].node);
                const index = replay_state.tree.count();

                if (parent) |held| assert(held < index);

                const pushed = replay_state.tree.push(kind, parent, replay_state.position);

                pushed catch |err| switch (err) {
                    error.Truncated => {
                        if (replay_state.outcome == .complete) {
                            replay_state.outcome = .{ .truncated = .nodes };
                        }

                        replay_state.frame_push(sentinel);

                        return;
                    },
                };

                if (depth > 0) replay_state.link(index);

                replay_state.frame_push(index);

                assert(replay_state.tree.count() == index + 1);
            }

            fn frame_push(replay_state: *Replay, node: u32) void {
                assert(replay_state.depth < replay_state.events.frames.len);
                if (node != sentinel) assert(node < replay_state.tree.count());

                replay_state.events.frames[replay_state.depth] = .{
                    .child_last = sentinel,
                    .node = node,
                    .token_start = replay_state.position,
                };

                replay_state.depth += 1;
            }

            fn open_chain(replay_state: *Replay, entry: ChainStart) void {
                if (entry.kind) |first| assert(first.is_node());
                const event_count = replay_state.events.count();

                if (entry.forward_parent != sentinel) assert(entry.forward_parent < event_count);

                const events = replay_state.events;
                var chained: u32 = 0;
                var next = entry.forward_parent;

                for (0..events.count()) |_| {
                    if (next == sentinel) break;
                    if (chained >= events.chain.len) break;

                    assert(next < events.count());

                    const event = events.items.get(next);

                    events.items.slice()[next] = .tombstone;

                    switch (event) {
                        .anchor => |anchor| next = anchor.forward_parent,
                        .start => |held| {
                            events.chain[chained] = held.kind;
                            chained += 1;
                            next = held.forward_parent;
                        },
                        .finish, .layout, .token, .tombstone => break,
                    }
                }

                assert(chained <= events.chain.len);

                if (next != sentinel) replay_state.outcome = .too_deep;

                for (events.chain[0..chained]) |wrapper| {
                    replay_state.open(wrapper.?);
                }

                if (entry.kind) |first| replay_state.open(first);
            }

            fn skip(replay_state: *Replay, position: u32) void {
                assert(position != sentinel);
                assert(position >= replay_state.position);
                assert(replay_state.attributed <= replay_state.position);

                replay_state.position = position + 1;
            }
        };

        pub const Mark = struct {
            count: u32,
            depth: u32,
            outcome: Structure,
        };

        const ChainLink = struct {
            from: u32,
            to: u32,
        };

        const ForwardParent = struct {
            index: u32,
            value: u32,
        };

        const depth_max: u32 = if (@hasDecl(Kind, "depth_max")) Kind.depth_max else frame_depth_max;

        pub fn init(events: *Events, gpa: std.mem.Allocator, event_count_max: u32) !void {
            assert(event_count_max > 0);

            const limit = @min(event_count_max, depth_max);
            const chain = try StaticAllocator.reserve(?Kind, gpa, limit);
            errdefer StaticAllocator.release(?Kind, gpa, chain);

            const frames = try StaticAllocator.reserve(Frame, gpa, limit);
            errdefer StaticAllocator.release(Frame, gpa, frames);

            const open = try StaticAllocator.reserve(u32, gpa, limit);
            errdefer StaticAllocator.release(u32, gpa, open);

            const items: ArrayType(Event) = try .init(gpa, event_count_max);

            events.* = .{
                .chain = chain,
                .depth = 0,
                .frames = frames,
                .items = items,
                .open = open,
                .outcome = .complete,
            };

            assert(events.count() == 0);
            assert(events.open.len == limit);
        }

        pub fn deinit(events: *Events, gpa: std.mem.Allocator) void {
            assert(events.depth <= events.open.len);
            assert(events.items.capacity() > 0);

            events.items.deinit(gpa);
            StaticAllocator.release(u32, gpa, events.open);
            StaticAllocator.release(Frame, gpa, events.frames);
            StaticAllocator.release(?Kind, gpa, events.chain);
            events.* = undefined;
        }

        fn abandon(events: *Events) void {
            assert(events.depth <= events.open.len);

            if (events.depth == 0) return;

            events.depth -= 1;

            const index = events.open[events.depth];
            if (index == sentinel) return;

            assert(index < events.count());
            assert(events.items.get(index) == .start);

            events.items.slice()[index] = .tombstone;
        }

        pub fn checkpoint(events: *Events) Checkpoint {
            const index = events.count();
            const recorded = events.record(.{ .anchor = .{ .forward_parent = sentinel } });

            if (recorded) |held| assert(held == index);

            assert(index <= events.count());

            return .{ .index = index };
        }

        pub fn clear(events: *Events) void {
            events.depth = 0;

            events.items.clear();
            events.outcome = .complete;

            assert(events.count() == 0);
            assert(events.items.capacity() > 0);
        }

        pub fn consume(events: *Events) []align(@alignOf(Event)) u8 {
            assert(events.outcome == .complete);
            assert(events.items.capacity() > 0);

            events.items.clear();

            return std.mem.sliceAsBytes(events.items.buffer);
        }

        pub fn count(events: *const Events) u32 {
            assert(events.items.count() <= events.items.capacity());

            return events.items.count();
        }

        pub fn finish(events: *Events) void {
            assert(events.depth <= events.open.len);

            if (events.depth == 0) return;

            events.depth -= 1;

            if (events.open[events.depth] == sentinel) return;

            assert(events.open[events.depth] < events.count());

            _ = events.record(.finish);
        }

        pub fn layout(events: *Events, position: u32) void {
            assert(position != sentinel);
            assert(events.depth <= events.open.len);

            _ = events.record(.{ .layout = position });
        }

        pub fn mark(events: *const Events) Mark {
            assert(events.depth <= events.open.len);
            assert(events.items.count() <= events.items.capacity());

            return .{
                .count = events.count(),
                .depth = events.depth,
                .outcome = events.outcome,
            };
        }

        pub fn rewind(events: *Events, held: *const Mark) void {
            assert(held.count <= events.count());
            assert(held.depth <= events.open.len);

            events.items.truncate(held.count);
            events.depth = held.depth;
            events.outcome = held.outcome;

            assert(events.count() == held.count);
        }

        pub fn replay(events: *Events, tree: *Tree) Structure {
            assert(tree.count() == 0);

            var machine: Replay = .{
                .attributed = 0,
                .depth = 0,
                .events = events,
                .outcome = events.outcome,
                .position = 0,
                .tree = tree,
            };

            const outcome = machine.run();

            assert(tree.count() <= events.count());
            if (outcome == .complete) assert(events.outcome == .complete);

            return outcome;
        }

        pub fn slice(events: *const Events) []const Event {
            assert(events.items.count() <= events.items.capacity());

            return events.items.const_slice();
        }

        pub fn start(events: *Events, kind: Kind) void {
            assert(kind.is_node());
            assert(events.depth <= events.open.len);

            const recorded = events.record(.{
                .start = .{ .forward_parent = sentinel, .kind = kind },
            });

            if (recorded) |index| assert(index < events.count());

            events.frame_open(recorded);
        }

        pub fn start_at(events: *Events, held: Checkpoint, kind: Kind) void {
            assert(kind.is_node());
            assert(held.index <= events.count());

            const recorded = events.record(.{
                .start = .{ .forward_parent = sentinel, .kind = kind },
            });

            if (recorded) |index| events.chain_link(.{ .from = held.index, .to = index });

            events.frame_open(recorded);
        }

        pub fn retag(
            events: *Events,
            held: Checkpoint,
            change: struct { from: Kind, to: Kind },
        ) bool {
            assert(held.index <= events.count());
            assert(change.from.is_node());
            assert(change.to.is_node());

            const items = events.items.slice();
            if (held.index == items.len) return false;

            var next = switch (items[held.index]) {
                .anchor => |anchor| anchor.forward_parent,
                else => return false,
            };

            for (0..events.open.len) |_| {
                if (next == sentinel) return false;

                assert(next < events.count());
                assert(next > held.index);

                switch (items[next]) {
                    .start => |*opened| {
                        if (opened.kind == change.from) {
                            opened.kind = change.to;

                            return true;
                        }

                        next = opened.forward_parent;
                    },
                    else => return false,
                }
            }

            return false;
        }

        pub fn rename(events: *Events, held: Checkpoint, kind: Kind) void {
            assert(held.index <= events.count());
            assert(kind.is_node());

            const items = events.items.slice();
            if (held.index == items.len) return;

            switch (items[held.index]) {
                .start => |*opened| opened.kind = kind,
                .anchor, .finish, .layout, .token, .tombstone => unreachable,
            }
        }

        pub fn start_move(
            events: *Events,
            move: struct { from: Checkpoint, to: Checkpoint },
        ) void {
            assert(move.from.index <= events.count());
            assert(move.to.index < move.from.index);

            const items = events.items.slice();
            if (move.from.index == items.len) return;

            assert(items[move.from.index] == .start);
            assert(items[move.to.index].anchor.forward_parent == sentinel);

            items[move.to.index] = items[move.from.index];
            items[move.from.index] = .tombstone;
        }

        pub fn unwrap(events: *Events, held: Checkpoint) ?Checkpoint {
            assert(held.index <= events.count());

            const items = events.items.slice();
            if (held.index == items.len) return null;

            const wrapper = items[held.index].start.forward_parent;
            if (wrapper == sentinel) return null;

            assert(wrapper > held.index);

            items[held.index].start.forward_parent = items[wrapper].start.forward_parent;
            items[wrapper] = .tombstone;

            if (wrapper + 1 == items.len) return null;

            assert(items[wrapper + 1] == .finish);

            items[wrapper + 1] = .tombstone;

            return .{ .index = wrapper + 1 };
        }

        pub fn wrappers_release(events: *Events, held: Checkpoint) ?Checkpoint {
            assert(held.index <= events.count());

            const items = events.items.slice();
            if (held.index == items.len) return null;

            const outermost_index = items[held.index].start.forward_parent;
            if (outermost_index == sentinel) return null;

            var before = held.index;
            var innermost = outermost_index;

            for (0..items.len) |_| {
                const onward = items[innermost].start.forward_parent;
                if (onward == sentinel) break;

                before = innermost;
                innermost = onward;
            }

            items[held.index].start.forward_parent = sentinel;

            if (before != held.index) {
                items[before].start.forward_parent = sentinel;
                items[innermost].start.forward_parent = outermost_index;
            }

            assert(innermost > held.index);

            return .{ .index = innermost };
        }

        pub fn outermost(events: *const Events, held: Checkpoint) ?Kind {
            assert(held.index <= events.count());

            const items = events.items.const_slice();
            if (held.index == items.len) return null;

            const next = switch (items[held.index]) {
                .anchor => |anchor| anchor.forward_parent,
                else => return null,
            };

            if (next == sentinel) return null;

            assert(next < events.count());
            assert(next > held.index);

            return switch (items[next]) {
                .start => |opened| opened.kind,
                else => null,
            };
        }

        pub fn started(events: *const Events, held: Checkpoint) ?Kind {
            assert(held.index <= events.count());

            const items = events.items.const_slice();
            const next = held.index + 1;
            if (next >= items.len) return null;

            const parented = switch (items[held.index]) {
                .anchor => |anchor| anchor.forward_parent != sentinel,
                else => true,
            };

            if (parented) return null;

            return switch (items[next]) {
                .start => |opened| opened.kind,
                else => null,
            };
        }

        pub fn token(events: *Events, position: u32) void {
            assert(position != sentinel);
            assert(events.depth <= events.open.len);

            _ = events.record(.{ .token = position });
        }

        fn chain_link(events: *Events, link: ChainLink) void {
            assert(link.from < link.to);
            assert(link.to < events.count());
            assert(events.items.get(link.to) == .start);

            const items = events.items.slice();

            const onward = switch (items[link.from]) {
                .anchor => |anchor| anchor.forward_parent,
                .start => |held| held.forward_parent,
                .finish, .layout, .token, .tombstone => return,
            };

            if (onward != sentinel) assert(onward < link.to);

            forward_parent_set(events, .{ .index = link.to, .value = onward });
            forward_parent_set(events, .{ .index = link.from, .value = link.to });
        }

        fn forward_parent_set(events: *Events, target: ForwardParent) void {
            if (target.value != sentinel) assert(target.value < events.count());
            assert(target.index < events.count());

            const event = &events.items.slice()[target.index];

            switch (event.*) {
                .anchor => |*anchor| anchor.forward_parent = target.value,
                .start => |*held| held.forward_parent = target.value,
                .finish, .layout, .token, .tombstone => unreachable,
            }
        }

        fn frame_open(events: *Events, index: ?u32) void {
            if (index) |held| assert(held < events.count());
            if (index) |held| assert(events.items.get(held) == .start);

            if (events.depth >= events.open.len) {
                if (events.outcome == .complete) events.outcome = .too_deep;

                return;
            }

            events.open[events.depth] = index orelse sentinel;
            events.depth += 1;

            assert(events.depth <= events.open.len);
        }

        fn record(events: *Events, event: Event) ?u32 {
            assert(events.count() <= events.items.capacity());
            assert(event != .tombstone);

            if (events.items.full()) {
                if (events.outcome == .complete) events.outcome = .{ .truncated = .events };

                return null;
            }

            const index = events.count();

            events.items.push(event);

            assert(events.count() == index + 1);
            assert(index < events.items.capacity());

            return index;
        }
    };
}

pub fn WalkType(comptime Links: type) type {
    comptime links_check(Links);

    return struct {
        entering: bool,
        links: *const Links,
        node: ?u32,
        root: ?u32,
        scan: u32,
        step_max: u32,
        steps: u32,

        const Walk = @This();

        pub fn next(walk_state: *Walk) ?Step {
            const node = walk_state.node orelse return null;

            assert(node < walk_state.links.count());
            if (walk_state.root) |root| assert(node >= root);

            walk_state.steps += 1;

            assert(walk_state.steps <= walk_state.step_max);

            if (walk_state.entering) {
                if (walk_state.links.child_first_of(node)) |child| {
                    walk_state.node = child;
                } else {
                    walk_state.entering = false;
                }

                return .{ .enter = node };
            }

            walk_state.advance(node);

            return .{ .leave = node };
        }

        fn advance(walk_state: *Walk, node: u32) void {
            assert(node < walk_state.links.count());
            assert(!walk_state.entering);

            if (walk_state.root) |root| {
                if (node == root) {
                    walk_state.node = null;

                    return;
                }
            }

            if (walk_state.links.parent_of(node) == null) {
                walk_state.node = walk_state.root_next();
                walk_state.entering = walk_state.node != null;

                return;
            }

            if (walk_state.links.sibling_next_of(node)) |sibling| {
                walk_state.entering = true;
                walk_state.node = sibling;
            } else {
                walk_state.entering = false;
                walk_state.node = walk_state.links.parent_of(node).?;
            }
        }

        fn root_next(walk_state: *Walk) ?u32 {
            const node_count = walk_state.links.count();

            assert(walk_state.root == null);

            for (0..node_count) |_| {
                if (walk_state.scan >= node_count) return null;

                const candidate = walk_state.scan;

                walk_state.scan += 1;

                if (walk_state.links.parent_of(candidate) == null) return candidate;
            }

            return null;
        }
    };
}

pub fn IndexType(comptime Kind: type) type {
    comptime kind_check(Kind);

    return struct {
        positions: ArrayType(u32),
        starts: [Category.count + 1]u32,

        const Index = @This();
        const Tree = TreeType(Kind);

        pub fn init(gpa: std.mem.Allocator, node_count_max: u32) std.mem.Allocator.Error!Index {
            assert(node_count_max > 0);

            const positions: ArrayType(u32) = try .init(gpa, node_count_max);

            assert(positions.capacity() == node_count_max);

            return .{ .positions = positions, .starts = @splat(0) };
        }

        pub fn deinit(index: *Index, gpa: std.mem.Allocator) void {
            assert(index.positions.capacity() > 0);
            assert(index.count() <= index.positions.capacity());

            index.positions.deinit(gpa);
            index.* = undefined;
        }

        pub fn build(index: *Index, tree: *const Tree) void {
            assert(tree.count() <= index.positions.capacity());

            index.clear();

            var counts: [Category.count]u32 = @splat(0);

            for (tree.slice()) |node| {
                counts[node.kind.category().index()] += 1;
            }

            var running: u32 = 0;

            for (counts, 0..) |category_count, slot| {
                index.starts[slot] = running;
                running += category_count;
            }

            index.starts[Category.count] = running;

            assert(running == tree.count());
            assert(index.starts[0] == 0);

            for (0..tree.count()) |_| {
                index.positions.push(sentinel);
            }

            var cursors = index.starts;
            const positions = index.positions.slice();

            for (tree.slice(), 0..) |node, position| {
                const slot = node.kind.category().index();
                const target = cursors[slot];

                assert(target < index.starts[slot + 1]);
                assert(positions[target] == sentinel);

                positions[target] = @intCast(position);
                cursors[slot] = target + 1;
            }

            assert(index.count() == tree.count());
        }

        pub fn clear(index: *Index) void {
            index.positions.clear();
            index.starts = @splat(0);

            assert(index.count() == 0);
            assert(index.positions.capacity() > 0);
        }

        pub fn count(index: *const Index) u32 {
            assert(index.positions.count() <= index.positions.capacity());

            return index.positions.count();
        }

        pub fn of(index: *const Index, category: Category) []const u32 {
            const slot = category.index();
            const start = index.starts[slot];
            const end = index.starts[slot + 1];

            assert(slot < Category.count);
            assert(start <= end);
            assert(end <= index.positions.count());

            return index.positions.const_slice()[start..end];
        }
    };
}

const TestKind = enum {
    attribute,
    bin_op,
    @"error",
    name_node,
    word,

    pub const Diagnostic = u32;

    pub fn category(kind: TestKind) Category {
        assert(kind.is_node() != kind.is_token());

        return switch (kind) {
            .attribute => .attribute,
            .bin_op => .expression,
            .@"error" => .other,
            .name_node => .name,
            .word => .value,
        };
    }

    pub fn is_boundary(kind: TestKind) bool {
        assert(kind.is_node());

        return kind != .bin_op;
    }

    pub fn is_node(kind: TestKind) bool {
        return kind != .word;
    }

    pub fn is_token(kind: TestKind) bool {
        return kind == .word;
    }

    pub fn name(kind: TestKind) []const u8 {
        return switch (kind) {
            .attribute => "Attribute",
            .bin_op => "BinOp",
            .@"error" => "Error",
            .name_node => "Name",
            .word => "Word",
        };
    }
};

const Spot = struct {
    length: u32,
    offset: u32,

    pub fn end(spot: Spot) u32 {
        assert(spot.length <= std.math.maxInt(u32) - spot.offset);

        return spot.offset + spot.length;
    }
};

const TestTree = TreeType(TestKind);
const TestEvents = EventsType(TestKind);

const Fixture = struct {
    events: TestEvents,
    tree: TestTree,

    const FixtureLimits = struct {
        event_count_max: u32,
        node_count_max: u32,
    };

    fn init(fixture: *Fixture, limits: FixtureLimits) !void {
        assert(limits.event_count_max > 0);
        assert(limits.node_count_max > 0);

        try fixture.events.init(std.testing.allocator, limits.event_count_max);
        errdefer fixture.events.deinit(std.testing.allocator);

        fixture.tree = try .init(std.testing.allocator, .{
            .diagnostic_count_max = 4,
            .node_count_max = limits.node_count_max,
        });
    }

    fn deinit(fixture: *Fixture) void {
        assert(fixture.tree.nodes.capacity() > 0);

        fixture.tree.deinit(std.testing.allocator);
        fixture.events.deinit(std.testing.allocator);
    }

    fn replay(fixture: *Fixture) Structure {
        return fixture.events.replay(&fixture.tree);
    }
};

pub const frame_depth_max: u32 = 16_384;
const sentinel: u32 = std.math.maxInt(u32);

pub fn walk(comptime Links: type, links: *const Links) WalkType(Links) {
    const node_count = links.count();

    return .{
        .entering = node_count > 0,
        .links = links,
        .node = if (node_count > 0) 0 else null,
        .root = null,
        .scan = 1,
        .step_max = step_max_of(node_count),
        .steps = 0,
    };
}

pub fn walk_from(comptime Links: type, links: *const Links, node: u32) WalkType(Links) {
    const node_count = links.count();

    assert(node < node_count);

    return .{
        .entering = true,
        .links = links,
        .node = node,
        .root = node,
        .scan = node_count,
        .step_max = step_max_of(node_count),
        .steps = 0,
    };
}

fn end_of(comptime T: type, tokens: []const T) u32 {
    assert(tokens.len <= std.math.maxInt(u32));

    if (tokens.len == 0) return 0;
    const end = tokens[tokens.len - 1].end();

    assert(end >= tokens[0].offset);

    return end;
}

fn link_of(raw: u32) ?u32 {
    if (raw == sentinel) return null;
    return raw;
}

fn step_max_of(node_count: u32) u32 {
    assert(node_count <= (sentinel - 1) / 2);

    return 2 * node_count + 1;
}

fn kind_check(comptime Kind: type) void {
    assert(@hasDecl(Kind, "Diagnostic"));
    assert(@hasDecl(Kind, "category"));
    assert(@hasDecl(Kind, "is_node"));
    assert(@hasDecl(Kind, "is_token"));
    assert(@hasDecl(Kind, "name"));
}

fn links_check(comptime Links: type) void {
    assert(@hasDecl(Links, "count"));
    assert(@hasDecl(Links, "child_first_of"));
    assert(@hasDecl(Links, "sibling_next_of"));
    assert(@hasDecl(Links, "parent_of"));
}

pub fn positioned_check(comptime T: type) void {
    assert(@hasField(T, "offset"));
    assert(@hasDecl(T, "end"));
}

fn spots(comptime spot_count: u32) [spot_count]Spot {
    assert(spot_count < std.math.maxInt(u32));

    var held: [spot_count]Spot = undefined;

    for (&held, 0..) |*spot, index| {
        spot.* = .{ .length = 1, .offset = @intCast(index) };
    }

    if (spot_count > 0) assert(held[spot_count - 1].end() == spot_count);

    return held;
}

fn word_name(_: Spot) []const u8 {
    return "Word";
}

fn expect_dump(fixture: *Fixture, expected: []const u8) !void {
    assert(expected.len > 0);
    assert(fixture.events.depth == 0);

    const tokens = spots(3);
    var buffer: [1 << 10]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try std.testing.expectEqual(Structure.complete, fixture.replay());
    try dump(TestKind, Spot, &out, &fixture.tree, &tokens, "abc", word_name);
    try std.testing.expectEqualStrings(expected, out.buffered());
}

fn nested(fixture: *Fixture) !void {
    try fixture.init(.{ .event_count_max = 64, .node_count_max = 64 });

    const events = &fixture.events;

    events.start(.bin_op);
    events.token(0);
    events.start(.name_node);
    events.token(1);
    events.finish();
    events.start(.attribute);
    events.start(.name_node);
    events.token(2);
    events.finish();
    events.finish();
    events.finish();

    assert(events.depth == 0);
    assert(events.count() == 11);

    try std.testing.expectEqual(Structure.complete, fixture.replay());
}

fn forest(fixture: *Fixture) !void {
    try fixture.init(.{ .event_count_max = 64, .node_count_max = 64 });

    for (0..3) |position| {
        fixture.events.start(.bin_op);
        fixture.events.start(.name_node);
        fixture.events.token(@intCast(position));
        fixture.events.finish();
        fixture.events.finish();
    }

    assert(fixture.events.depth == 0);
    assert(fixture.events.count() == 15);

    try std.testing.expectEqual(Structure.complete, fixture.replay());
}

fn steps_collect(steps: *WalkType(TestTree), collected: []Step) []const Step {
    assert(collected.len <= std.math.maxInt(u32));

    var step_count: u32 = 0;

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        collected[step_count] = step;
        step_count += 1;
    }

    assert(steps.node == null);
    assert(step_count % 2 == 0);
    assert(step_count <= steps.step_max);

    return collected[0..step_count];
}

fn entered_collect(tree: *const TestTree, entered: []u32) u32 {
    assert(entered.len <= std.math.maxInt(u32));

    var buffer: [64]Step = undefined;
    var steps = walk(TestTree, tree);
    var entered_count: u32 = 0;

    for (steps_collect(&steps, &buffer)) |step| {
        switch (step) {
            .enter => |node| {
                entered[entered_count] = node;
                entered_count += 1;
            },
            .leave => {},
        }
    }

    assert(entered_count <= tree.count());

    return entered_count;
}

test "a flat start and finish replays in preorder" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    fixture.events.start(.bin_op);
    fixture.events.token(0);
    fixture.events.start(.name_node);
    fixture.events.token(1);
    fixture.events.finish();
    fixture.events.finish();

    try std.testing.expect(TestKind.word.is_token());
    try std.testing.expect(!TestKind.word.is_node());
    try std.testing.expectEqual(Structure.complete, fixture.replay());
    try std.testing.expectEqual(2, fixture.tree.count());

    const tree = &fixture.tree;
    const outer = tree.at(0);

    try std.testing.expectEqual(TestKind.bin_op, outer.kind);
    try std.testing.expectEqual(null, tree.parent_of(0));
    try std.testing.expectEqual(1, tree.child_first_of(0));
    try std.testing.expectEqual(0, outer.token_start);
    try std.testing.expectEqual(2, outer.token_end);

    const inner = tree.at(1);

    try std.testing.expectEqual(TestKind.name_node, inner.kind);
    try std.testing.expectEqual(0, tree.parent_of(1));
    try std.testing.expectEqual(null, tree.child_first_of(1));
    try std.testing.expectEqual(null, tree.sibling_next_of(1));
    try std.testing.expectEqual(1, inner.token_start);
    try std.testing.expectEqual(2, inner.token_end);

    const two = spots(2);

    try std.testing.expectEqual(Span{ .offset = 0, .length = 2 }, outer.span(Spot, &two));
}

test "a chain of checkpoints wraps outermost last" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held = events.checkpoint();

    events.start(.name_node);
    events.token(0);
    events.finish();

    events.start_at(held, .attribute);
    events.token(1);
    events.token(2);
    events.finish();

    events.start_at(held, .attribute);
    events.token(3);
    events.token(4);
    events.finish();

    try std.testing.expectEqual(Structure.complete, fixture.replay());
    try std.testing.expectEqual(3, fixture.tree.count());

    const tree = &fixture.tree;

    try std.testing.expectEqual(TestKind.attribute, tree.kind_at(0));
    try std.testing.expectEqual(null, tree.parent_of(0));
    try std.testing.expectEqual(1, tree.child_first_of(0));
    try std.testing.expectEqual(0, tree.at(0).token_start);
    try std.testing.expectEqual(5, tree.at(0).token_end);
    try std.testing.expectEqual(TestKind.attribute, tree.kind_at(1));
    try std.testing.expectEqual(0, tree.parent_of(1));
    try std.testing.expectEqual(2, tree.child_first_of(1));
    try std.testing.expectEqual(0, tree.at(1).token_start);
    try std.testing.expectEqual(3, tree.at(1).token_end);
    try std.testing.expectEqual(TestKind.name_node, tree.kind_at(2));
    try std.testing.expectEqual(1, tree.parent_of(2));
    try std.testing.expectEqual(1, tree.at(2).token_end);
}

test "an abandoned start leaves its tokens to the parent" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    fixture.events.start(.bin_op);
    fixture.events.token(0);
    fixture.events.start(.name_node);
    fixture.events.token(1);
    fixture.events.abandon();
    fixture.events.token(2);
    fixture.events.finish();

    try std.testing.expectEqual(Structure.complete, fixture.replay());
    try std.testing.expectEqual(1, fixture.tree.count());

    const only = fixture.tree.at(0);

    try std.testing.expectEqual(TestKind.bin_op, only.kind);
    try std.testing.expectEqual(null, fixture.tree.child_first_of(0));
    try std.testing.expectEqual(0, only.token_start);
    try std.testing.expectEqual(3, only.token_end);
}

test "siblings link in order and stay disjoint" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    fixture.events.start(.bin_op);

    for (0..3) |position| {
        fixture.events.start(.name_node);
        fixture.events.token(@intCast(position));
        fixture.events.finish();
    }

    fixture.events.finish();

    try std.testing.expectEqual(Structure.complete, fixture.replay());

    const tree = &fixture.tree;

    try std.testing.expectEqual(4, tree.count());
    try std.testing.expectEqual(1, tree.child_first_of(0));
    try std.testing.expectEqual(2, tree.sibling_next_of(1));
    try std.testing.expectEqual(3, tree.sibling_next_of(2));
    try std.testing.expectEqual(null, tree.sibling_next_of(3));

    for (1..4) |index| {
        const node = tree.at(@intCast(index));

        try std.testing.expectEqual(0, tree.parent_of(@intCast(index)));
        try std.testing.expectEqual(index - 1, node.token_start);
        try std.testing.expectEqual(index, node.token_end);
    }
}

test "a starved tree truncates" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 1 });
    defer fixture.deinit();

    fixture.events.start(.bin_op);
    fixture.events.start(.name_node);
    fixture.events.token(0);
    fixture.events.finish();
    fixture.events.finish();

    try std.testing.expectEqual(Structure{ .truncated = .nodes }, fixture.replay());
    try std.testing.expectEqual(1, fixture.tree.count());
}

test "a starved event buffer truncates" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 2, .node_count_max = 32 });
    defer fixture.deinit();

    fixture.events.start(.bin_op);
    fixture.events.token(0);
    fixture.events.token(1);
    fixture.events.finish();

    try std.testing.expectEqual(Structure{ .truncated = .events }, fixture.events.outcome);
    try std.testing.expectEqual(Structure{ .truncated = .events }, fixture.replay());
}

test "a starved event buffer carries a checkpoint without panicking" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 1, .node_count_max = 32 });
    defer fixture.deinit();

    fixture.events.token(0);

    const held = fixture.events.checkpoint();

    try std.testing.expectEqual(fixture.events.count(), held.index);

    fixture.events.start_at(held, .bin_op);
    fixture.events.finish();

    try std.testing.expectEqual(Structure{ .truncated = .events }, fixture.events.outcome);
    try std.testing.expectEqual(Structure{ .truncated = .events }, fixture.replay());
}

test "a renamed start replays under its new kind" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held: Checkpoint = .{ .index = events.count() };

    events.start(.name_node);
    events.token(0);
    events.finish();
    events.start_at(held, .bin_op);
    events.token(1);
    events.finish();
    events.rename(held, .attribute);

    try expect_dump(
        &fixture,
        "BinOp@0..2\n  Attribute@0..1\n    Word@0..1 \"a\"\n  Word@1..2 \"b\"\n",
    );
}

test "a moved start opens at the checkpoint before it" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held = events.checkpoint();

    events.start(.name_node);
    events.token(0);
    events.finish();

    const opened: Checkpoint = .{ .index = events.count() };

    events.start(.bin_op);
    events.token(1);
    events.finish();
    events.start_move(.{ .from = opened, .to = held });

    try expect_dump(
        &fixture,
        "BinOp@0..2\n  Name@0..1\n    Word@0..1 \"a\"\n  Word@1..2 \"b\"\n",
    );
}

test "an unwrap takes the outermost wrapper and leaves the inner one" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held: Checkpoint = .{ .index = events.count() };

    events.start(.name_node);
    events.token(0);
    events.finish();
    events.start_at(held, .attribute);
    events.finish();
    events.start_at(held, .bin_op);
    events.finish();

    const closed = events.unwrap(held).?;

    try std.testing.expectEqual(events.count() - 1, closed.index);
    try expect_dump(&fixture, "Attribute@0..1\n  Name@0..1\n    Word@0..1 \"a\"\n");
}

test "an unwrap of a bare start finds no wrapper" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held: Checkpoint = .{ .index = events.count() };

    events.start(.name_node);
    events.token(0);
    events.finish();
    events.start_at(held, .attribute);
    events.finish();

    const closed = events.unwrap(held).?;

    try std.testing.expectEqual(events.count() - 1, closed.index);
    try std.testing.expectEqual(null, events.unwrap(held));
    try std.testing.expectEqual(null, events.wrappers_release(held));
    try expect_dump(&fixture, "Name@0..1\n  Word@0..1 \"a\"\n");
}

test "released wrappers open behind the start they covered" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held: Checkpoint = .{ .index = events.count() };

    events.start(.name_node);
    events.token(0);
    events.finish();
    events.start_at(held, .attribute);
    events.token(1);
    events.finish();
    events.start_at(held, .bin_op);
    events.token(2);
    events.finish();

    const innermost = events.wrappers_release(held).?;

    try std.testing.expectEqual(3, innermost.index);

    try expect_dump(
        &fixture,
        "Name@0..1\n  Word@0..1 \"a\"\n" ++
            "BinOp@1..3\n  Attribute@1..2\n    Word@1..2 \"b\"\n  Word@2..3 \"c\"\n",
    );
}

test "a released wrapper takes a wrapper of its own" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const held: Checkpoint = .{ .index = events.count() };

    events.start(.name_node);
    events.token(0);
    events.finish();
    events.start_at(held, .attribute);
    events.token(1);
    events.finish();

    const innermost = events.wrappers_release(held).?;

    events.start_at(innermost, .bin_op);
    events.token(2);
    events.finish();

    try expect_dump(
        &fixture,
        "Name@0..1\n  Word@0..1 \"a\"\n" ++
            "BinOp@1..3\n  Attribute@1..2\n    Word@1..2 \"b\"\n  Word@2..3 \"c\"\n",
    );
}

test "a start that a full buffer dropped can be edited without panicking" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 2, .node_count_max = 32 });
    defer fixture.deinit();

    const events = &fixture.events;
    const anchor = events.checkpoint();

    events.token(0);

    const held: Checkpoint = .{ .index = events.count() };

    events.start(.name_node);
    events.finish();
    events.rename(held, .attribute);
    events.start_move(.{ .from = held, .to = anchor });

    try std.testing.expectEqual(null, events.unwrap(held));
    try std.testing.expectEqual(null, events.wrappers_release(held));
    try std.testing.expectEqual(Structure{ .truncated = .events }, fixture.replay());
}

test "a replay repeats itself after a clear" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 32, .node_count_max = 32 });
    defer fixture.deinit();

    fixture.events.start(.bin_op);
    fixture.events.token(0);
    fixture.events.finish();

    _ = fixture.replay();

    var first: [1]TestTree.Node = undefined;

    @memcpy(&first, fixture.tree.slice());
    fixture.tree.clear();
    fixture.events.clear();
    fixture.events.start(.bin_op);
    fixture.events.token(0);
    fixture.events.finish();

    _ = fixture.replay();

    try std.testing.expectEqualSlices(TestTree.Node, &first, fixture.tree.slice());
    try std.testing.expectEqual(0, fixture.events.depth);
}

test "every node enters once and leaves once" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    var entered: [4]u32 = @splat(0);
    var left: [4]u32 = @splat(0);
    var buffer: [16]Step = undefined;
    var steps = walk(TestTree, &fixture.tree);

    for (steps_collect(&steps, &buffer)) |step| {
        switch (step) {
            .enter => |node| entered[node] += 1,
            .leave => |node| left[node] += 1,
        }
    }

    try std.testing.expectEqual(4, fixture.tree.count());
    try std.testing.expectEqualSlices(u32, &.{ 1, 1, 1, 1 }, &entered);
    try std.testing.expectEqualSlices(u32, &.{ 1, 1, 1, 1 }, &left);
}

test "the enter order is index order" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    var entered: [4]u32 = undefined;
    const entered_count = entered_collect(&fixture.tree, &entered);

    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 3 }, entered[0..entered_count]);
}

test "a parent leaves after its last child" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    const tree = &fixture.tree;
    var positions: [4]u32 = @splat(sentinel);
    var buffer: [16]Step = undefined;
    var steps = walk(TestTree, tree);

    for (steps_collect(&steps, &buffer), 0..) |step, position| {
        switch (step) {
            .enter => {},
            .leave => |node| positions[node] = @intCast(position),
        }
    }

    for (0..tree.count()) |node| {
        var child = tree.child_first_of(@intCast(node));

        while (child) |held| {
            try std.testing.expect(positions[held] < positions[node]);

            child = tree.sibling_next_of(held);
        }
    }
}

test "a subtree walk stays inside the subtree" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    var buffer: [16]Step = undefined;
    var steps = walk_from(TestTree, &fixture.tree, 2);
    const visited = steps_collect(&steps, &buffer);

    try std.testing.expectEqualSlices(
        Step,
        &.{ .{ .enter = 2 }, .{ .enter = 3 }, .{ .leave = 3 }, .{ .leave = 2 } },
        visited,
    );
}

test "an empty tree walks to nothing" {
    var tree: TestTree = try .init(std.testing.allocator, .{
        .diagnostic_count_max = 2,
        .node_count_max = 4,
    });

    defer tree.deinit(std.testing.allocator);

    var steps = walk(TestTree, &tree);
    const step = steps.next();

    try std.testing.expectEqual(0, tree.count());
    try std.testing.expectEqual(null, step);
}

test "a lone node enters and leaves" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 8, .node_count_max = 8 });
    defer fixture.deinit();

    fixture.events.start(.name_node);
    fixture.events.token(0);
    fixture.events.finish();

    try std.testing.expectEqual(Structure.complete, fixture.replay());

    var buffer: [4]Step = undefined;
    var steps = walk(TestTree, &fixture.tree);
    const visited = steps_collect(&steps, &buffer);

    try std.testing.expectEqualSlices(Step, &.{ .{ .enter = 0 }, .{ .leave = 0 } }, visited);
}

test "a forest walks every root" {
    var fixture: Fixture = undefined;

    try forest(&fixture);
    defer fixture.deinit();

    var entered: [6]u32 = undefined;
    const entered_count = entered_collect(&fixture.tree, &entered);

    try std.testing.expectEqual(6, fixture.tree.count());
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 3, 4, 5 }, entered[0..entered_count]);

    var buffer: [16]Step = undefined;
    var steps = walk(TestTree, &fixture.tree);

    try std.testing.expectEqual(12, steps_collect(&steps, &buffer).len);
}

test "an ancestor search climbs to the kind it names" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(2, fixture.tree.ancestor_of(3, .attribute));
    try std.testing.expectEqual(0, fixture.tree.ancestor_of(3, .bin_op));
    try std.testing.expectEqual(null, fixture.tree.ancestor_of(3, .name_node));
    try std.testing.expectEqual(null, fixture.tree.ancestor_of(0, .bin_op));
}

fn rises_expect(tree: *const TestTree) !void {
    assert(tree.count() > 0);
    assert(tree.rises.count() == tree.count());

    for (0..tree.count()) |index| {
        var top: u32 = @intCast(index);

        for (0..tree.count()) |_| {
            const parent = link_of(tree.at(top).parent) orelse break;
            if (tree.kind_at(parent).is_boundary()) break;

            top = parent;
        }

        try std.testing.expectEqual(top, tree.rise_of(@intCast(index)).top);
    }
}

test "a rise ends below the nearest boundary in a grown tree and in a copied one" {
    const count = 1 << 9;
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 1, .node_count_max = count });
    defer fixture.deinit();

    var copied: TestTree = try .init(std.testing.allocator, .{
        .diagnostic_count_max = 1,
        .node_count_max = count,
    });

    defer copied.deinit(std.testing.allocator);

    var source: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = source.random();

    for (0..count) |index| {
        const position: u32 = @intCast(index);
        const parent = position -| 1 -| random.uintLessThan(u32, 4);
        const kind: TestKind = if (random.uintLessThan(u32, 16) == 0) .name_node else .bin_op;

        if (position == count / 2) copied.append_all(&fixture.tree);
        if (position >= count / 2) {
            copied.append(&.{
                .child_first = sentinel,
                .kind = kind,
                .parent = parent,
                .sibling_next = sentinel,
                .token_end = 0,
                .token_start = 0,
            });
        }

        try fixture.tree.push(kind, if (position == 0) null else parent, 0);
    }

    try rises_expect(&fixture.tree);
    try rises_expect(&copied);
}

test "the last child is the end of the sibling links" {
    const count = 1 << 10;
    var source: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = source.random();

    for ([_]u32{ 1, 3, count }) |reach| {
        var fixture: Fixture = undefined;

        try fixture.init(.{ .event_count_max = 1, .node_count_max = count });
        defer fixture.deinit();

        var path: [count]u32 = undefined;
        var depth: u32 = 0;

        for (0..count) |index| {
            const parent: ?u32 = if (index == 0) null else path[depth - 1];

            try fixture.tree.push(.bin_op, parent, 0);

            path[depth] = @intCast(index);
            depth += 1;
            depth -= @min(random.uintLessThan(u32, reach), depth - 1);
        }

        for (0..count) |index| {
            const node: u32 = @intCast(index);
            var last = fixture.tree.child_first_of(node);

            for (0..count) |_| {
                last = fixture.tree.sibling_next_of(last orelse break) orelse break;
            }

            try std.testing.expectEqual(last, fixture.tree.child_last_of(node));
        }
    }
}

test "the innermost node at an offset is the narrowest cover" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    const tokens = spots(3);

    try std.testing.expectEqual(1, fixture.tree.innermost_at(Spot, &tokens, 1));
    try std.testing.expectEqual(2, fixture.tree.innermost_at(Spot, &tokens, 3));
    try std.testing.expectEqual(null, fixture.tree.innermost_at(Spot, &tokens, 5));
}

test "a dump writes nodes and tokens in walk order" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    const tokens = spots(3);
    var buffer: [1 << 10]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try dump(TestKind, Spot, &out, &fixture.tree, &tokens, "a'c", word_name);

    try std.testing.expectEqualStrings(
        "BinOp@0..3\n  Word@0..1 \"a\"\n  Name@1..2\n    Word@1..2 \"'\"\n" ++
            "  Attribute@2..3\n    Name@2..3\n      Word@2..3 \"c\"\n",
        out.buffered(),
    );
}

test "a dump escapes bytes that are not text" {
    var fixture: Fixture = undefined;

    try fixture.init(.{ .event_count_max = 8, .node_count_max = 8 });
    defer fixture.deinit();

    fixture.events.start(.name_node);
    fixture.events.token(0);
    fixture.events.finish();

    try std.testing.expectEqual(Structure.complete, fixture.replay());

    const tokens = spots(1);
    var buffer: [1 << 8]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);
    var starved_buffer: [4]u8 = undefined;
    var starved: std.Io.Writer = .fixed(&starved_buffer);

    try dump(TestKind, Spot, &out, &fixture.tree, &tokens, &.{0xff}, word_name);

    try std.testing.expectEqualStrings("Name@0..1\n  Word@0..1 \"\\xff\"\n", out.buffered());

    try std.testing.expectError(
        error.WriteFailed,
        dump(TestKind, Spot, &starved, &fixture.tree, &tokens, "\n", word_name),
    );
}

test "an error row records and reads back" {
    var tree: TestTree = try .init(std.testing.allocator, .{
        .diagnostic_count_max = 2,
        .node_count_max = 4,
    });

    defer tree.deinit(std.testing.allocator);

    try tree.push_diagnostic(7);
    try tree.push_diagnostic(9);

    try std.testing.expectError(error.Truncated, tree.push_diagnostic(11));
    try std.testing.expectEqualSlices(u32, &.{ 7, 9 }, tree.diagnostic_slice());

    tree.clear();

    try std.testing.expectEqual(0, tree.diagnostic_slice().len);
}

test "an index groups node positions by category in tree order" {
    var fixture: Fixture = undefined;

    try nested(&fixture);
    defer fixture.deinit();

    var index: IndexType(TestKind) = try .init(std.testing.allocator, 8);
    defer index.deinit(std.testing.allocator);

    index.build(&fixture.tree);

    try std.testing.expectEqual(4, index.count());
    try std.testing.expectEqualSlices(u32, &.{ 1, 3 }, index.of(.name));
    try std.testing.expectEqualSlices(u32, &.{2}, index.of(.attribute));
    try std.testing.expectEqualSlices(u32, &.{0}, index.of(.expression));
    try std.testing.expectEqual(0, index.of(.value).len);
}

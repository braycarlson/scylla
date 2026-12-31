const std = @import("std");
const assert = std.debug.assert;
const CheckKind = @import("check.zig").CheckKind;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const anchor_none = @import("check.zig").anchor_none;
const Unwind = @import("unwind.zig").Unwind;
const opens_comprehension = @import("check_support.zig").opens_comprehension;
const Tree = TreeType(Kind);

pub const VisitOrder = struct {
    raw: []const Kind,
    separators: *Separators,
    source: []const u8,
    stage: Stage,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,

    pub fn precedes(
        order: *const VisitOrder,
        pair: *const struct { current: Entry, previous: Entry },
    ) bool {
        assert(pair.current.node < order.tree.count());
        assert(pair.previous.node < order.tree.count());
        assert(order.tokens.len == order.raw.len);

        if (order.stage == .analysis) return order.is_analyzed_ahead(.{
            .current = pair.current.node,
            .previous = pair.previous.node,
        });

        if (pair.current.node == pair.previous.node) {
            return pair.current.kind == .walrus_comprehension_in_class and
                pair.previous.kind == .walrus_rebinds_comprehension_variable;
        }

        if (order.is_deferred_behind(.{
            .annotated = pair.previous.node,
            .other = pair.current.node,
        })) return true;

        if (order.is_deferred_behind(.{
            .annotated = pair.current.node,
            .other = pair.previous.node,
        })) return false;

        if (order.is_unwound_ahead(&.{ .body = pair.previous, .final = pair.current })) return true;

        if (order.is_unwound_ahead(&.{ .body = pair.current, .final = pair.previous })) {
            return false;
        }

        return order.is_ranked_ahead(&.{ .current = pair.current, .previous = pair.previous });
    }

    pub fn entry_of(
        order: *const VisitOrder,
        kind: CheckKind,
        bounds: struct { anchor: u32, offset: u32 },
    ) Entry {
        assert(bounds.offset <= order.source.len);
        assert(bounds.anchor == anchor_none or bounds.anchor < order.tree.count());

        const node = if (bounds.anchor == anchor_none)
            order.anchor_of(bounds.offset)
        else
            bounds.anchor;

        assert(node < order.tree.count());

        return .{ .kind = kind, .node = node };
    }

    pub fn opens_before(
        order: *const VisitOrder,
        pair: struct { current: u32, previous: u32 },
    ) bool {
        assert(order.stage == .symtable);
        assert(pair.current != pair.previous);

        const current: Entry = .{ .kind = .class_cell_in_comprehension, .node = pair.current };
        const previous: Entry = .{ .kind = .class_cell_in_comprehension, .node = pair.previous };
        const split = order.split_of(&.{ .current = current, .previous = previous });

        if (split.previous.child == null) return true;
        if (split.current.child == null) return false;
        return order.is_ranked_ahead(&.{ .current = current, .previous = previous });
    }

    fn is_analyzed_ahead(
        order: *const VisitOrder,
        pair: struct { current: u32, previous: u32 },
    ) bool {
        assert(pair.current < order.tree.count());
        assert(pair.previous < order.tree.count());

        const scope_current = order.scope_of(pair.current);
        var held = pair.previous;

        if (order.scope_of(pair.previous) == scope_current) return false;

        for (0..order.tree.count()) |_| {
            if (held <= scope_current) break;

            held = order.tree.parent_of(held) orelse break;
        }

        return held == scope_current;
    }

    fn is_deferred_behind(
        order: *const VisitOrder,
        options: struct { annotated: u32, other: u32 },
    ) bool {
        assert(options.annotated < order.tree.count());
        assert(options.other < order.tree.count());

        const scope = order.deferral_of(options.annotated) orelse return false;
        if (order.deferral_of(options.other) == scope) return false;

        var held = options.other;

        for (0..order.tree.count()) |_| {
            if (held <= scope) break;

            held = order.tree.parent_of(held) orelse break;
        }

        return held == scope;
    }

    fn deferral_of(order: *const VisitOrder, node: u32) ?u32 {
        assert(node < order.tree.count());
        assert(order.tree.count() > 0);

        if (!order.is_compile()) return null;
        if (!order.version.at_least(.py314)) return null;

        var held = order.tree.rise_of(node).top;
        var is_annotation = false;

        for (0..order.tree.count()) |_| {
            const parent = order.tree.parent_of(held) orelse break;

            switch (order.tree.kind_at(parent)) {
                .ann_assign => if (order.ordinal_of(held) == 1) {
                    is_annotation = true;
                },
                .async_function_def, .function_def => {
                    if (order.tree.kind_at(held) == .block) return null;
                },
                .class_def => if (order.tree.kind_at(held) == .block) {
                    return if (is_annotation) held else null;
                },
                else => {},
            }

            held = order.tree.rise_of(parent).top;
        }

        return if (is_annotation) held else null;
    }

    fn is_ranked_ahead(
        order: *const VisitOrder,
        pair: *const struct { current: Entry, previous: Entry },
    ) bool {
        assert(pair.current.node != pair.previous.node);
        assert(order.tree.count() > 0);

        const split = order.split_of(&.{ .current = pair.current, .previous = pair.previous });
        const rank_current = order.rank_of(split.owner, &split.current, pair.current.kind) orelse
            return false;
        const rank_previous = order.rank_of(split.owner, &split.previous, pair.previous.kind) orelse
            return false;

        if (rank_current.major != rank_previous.major) {
            return rank_current.major < rank_previous.major;
        }

        return rank_current.minor < rank_previous.minor;
    }

    fn is_unwound_ahead(
        order: *const VisitOrder,
        options: *const struct { body: Entry, final: Entry },
    ) bool {
        assert(options.final.node != options.body.node);
        assert(order.tree.count() > 0);

        if (!order.is_compile()) return false;
        if (!order.version.at_least(.py39)) return false;
        if (options.final.kind == .blocks_nested_too_deep) return false;

        const split = order.split_of(&.{ .current = options.final, .previous = options.body });
        const owner_kind = order.tree.kind_at(split.owner);
        const is_try = owner_kind == .@"try" or owner_kind == .try_star;
        if (!is_try) return false;

        const child_final = split.current.child orelse return false;
        const child_body = split.previous.child orelse return false;
        if (order.tree.kind_at(child_final) != .finally_clause) return false;

        assert(child_final != child_body);

        const unwind: Unwind = .{
            .source = order.source,
            .tokens = order.tokens,
            .tree = order.tree,
            .version = order.version,
        };

        const jump = unwind.jump_first(split.owner) orelse return false;
        if (jump == options.body.node) return order.tree.kind_at(jump) != .@"return";

        const held: Entry = .{ .kind = options.body.kind, .node = jump };
        const inner = order.split_of(&.{ .current = held, .previous = options.body });

        if (inner.previous.child) |child| {
            const is_inner_first = order.tree.kind_at(child) == .finally_clause and
                order.tree.parent_of(child) == inner.owner;
            if (is_inner_first) return false;
        }

        return order.is_ranked_ahead(&.{ .current = held, .previous = options.body });
    }

    fn split_of(
        order: *const VisitOrder,
        pair: *const struct { current: Entry, previous: Entry },
    ) Split {
        assert(pair.current.node != pair.previous.node);
        assert(order.tokens.len <= std.math.maxInt(u32));

        var left: Path = .{ .node = pair.current.node };
        var right: Path = .{ .node = pair.previous.node };

        for (0..@as(usize, order.tree.count()) * 2) |_| {
            if (left.node == right.node) break;

            if (left.node > right.node) {
                left.climb(order.tree);
            } else {
                right.climb(order.tree);
            }
        }

        assert(left.node == right.node);

        return .{ .current = left, .owner = left.node, .previous = right };
    }

    fn scope_of(order: *const VisitOrder, node: u32) u32 {
        assert(node < order.tree.count());
        assert(order.stage == .analysis);

        var held = node;

        for (0..order.tree.count()) |_| {
            held = order.tree.parent_of(order.tree.rise_of(held).top) orelse break;

            switch (order.tree.kind_at(held)) {
                .async_function_def, .class_def, .function_def => break,
                else => {},
            }
        }

        assert(held <= node);

        return held;
    }

    fn anchor_of(order: *const VisitOrder, offset: u32) u32 {
        const nodes = order.tree.slice();

        assert(nodes.len > 0);
        assert(order.tokens.len <= std.math.maxInt(u32));

        var low: u32 = 0;
        var high: u32 = @intCast(nodes.len);

        for (0..32) |_| {
            if (low >= high) break;

            const middle = low + (high - low) / 2;

            if (order.start_of(middle) <= offset) {
                low = middle + 1;
            } else {
                high = middle;
            }
        }

        assert(low == high);

        var node = if (low == 0) 0 else low - 1;

        for (0..nodes.len) |_| {
            if (offset < nodes[node].span(Token, order.tokens).end()) break;

            node = order.tree.parent_of(node) orelse break;
        }

        assert(node < nodes.len);

        return node;
    }

    fn start_of(order: *const VisitOrder, node: u32) u32 {
        assert(node < order.tree.count());

        const start = order.tree.at(node).span(Token, order.tokens).offset;

        assert(start <= order.source.len);

        return start;
    }

    fn rank_of(order: *const VisitOrder, owner: u32, path: *const Path, kind: CheckKind) ?Rank {
        assert(owner < order.tree.count());
        assert(path.node == owner);

        const child = path.child orelse return order.rank_own(owner, kind);

        return switch (order.tree.kind_at(owner)) {
            .ann_assign => .of(order.rank_annotated(.{ .child = child, .owner = owner }), 0),
            .arguments => order.rank_argument(owner, path),
            .assign => .of(@intFromBool(order.is_compile() != order.is_last(child)), child),
            .async_for, .@"for" => .of(order.rank_for(child), child),
            .async_function_def, .function_def => order.rank_function(owner, path),
            .call => order.rank_call(path, kind),
            .class_def => order.rank_class(path, kind),
            .comprehension => order.rank_clause(.{ .child = child, .clause = owner }),
            .dict => .of(
                @intFromBool(!order.is_compile() and order.is_dictionary_value(child)),
                child,
            ),
            .dict_comp,
            .generator_exp,
            .list_comp,
            .set_comp,
            => order.rank_comprehension(owner, path),
            .if_exp => .of(if (order.ordinal_of(child) == 1) 0 else 1, child),
            .lambda => order.rank_lambda(.{ .child = child, .owner = owner }),
            .named_expr => .of(order.rank_named(child, kind), child),
            .@"try", .try_star => .of(order.rank_try(.{ .child = child, .owner = owner }), child),
            else => order.rank_statement(path, kind),
        };
    }

    fn rank_own(order: *const VisitOrder, owner: u32, kind: CheckKind) ?Rank {
        assert(owner < order.tree.count());
        assert(order.tree.kind_at(owner).is_node());

        switch (kind) {
            .blocks_nested_too_deep => return order.rank_nested(owner),
            .pattern_alternatives_differ, .pattern_name_repeated => return .of(rank_last, 0),
            .pattern_attribute_repeated,
            .pattern_key_repeated,
            .pattern_star_multiple,
            .pattern_star_too_many,
            .starred_multiple,
            .starred_too_many,
            => return .of(0, 0),
            else => {},
        }

        return switch (order.tree.kind_at(owner)) {
            .arg => switch (kind) {
                .debug_assigned => .of(if (order.is_compile()) 0 else rank_last, 0),
                .duplicate_parameter => .of(rank_last, 0),
                else => null,
            },
            .async_function_def, .function_def => switch (kind) {
                .debug_assigned => .of(if (order.is_compile()) rank_last else 0, 0),
                .duplicate_parameter => .of(@backingInt(Part.parameter), 0),
                else => null,
            },
            .class_def => switch (kind) {
                .debug_assigned => .of(if (order.is_compile()) rank_last else 0, 0),
                else => null,
            },
            .dict_comp, .generator_exp, .list_comp, .set_comp => switch (kind) {
                .async_comprehension_outside_async => if (order.is_compile())
                    .of(comprehension_own, 0)
                else
                    .of(rank_last, 1),
                .await_outside_function => .of(rank_last, 2),
                .yield_in_comprehension => .of(rank_last, 0),
                else => null,
            },
            .except_handler => switch (kind) {
                .debug_assigned => order.rank_handler(owner),
                else => null,
            },
            .lambda => switch (kind) {
                .duplicate_parameter => .of(1, 0),
                else => null,
            },
            .starred => switch (kind) {
                .starred_target_alone => .of(0, 0),
                else => null,
            },
            else => null,
        };
    }

    fn rank_nested(order: *const VisitOrder, owner: u32) ?Rank {
        assert(owner < order.tree.count());
        assert(order.is_compile());

        return switch (order.tree.kind_at(owner)) {
            .async_for => .of(0, rank_last),
            .dict_comp, .generator_exp, .list_comp, .set_comp => .of(comprehension_own, 1),
            .except_handler => order.rank_handler(owner),
            .finally_clause => .of(rank_last, 0),
            .with_item => .of(order.tree.child_first_of(owner) orelse return null, rank_last),
            else => .of(0, 0),
        };
    }

    fn rank_handler(order: *const VisitOrder, owner: u32) ?Rank {
        assert(owner < order.tree.count());
        assert(order.tree.kind_at(owner) == .except_handler);

        var child = order.tree.child_first_of(owner);

        for (0..ordinal_max) |_| {
            const held = child orelse break;
            if (order.tree.kind_at(held) == .block) return .of(held, 1);

            child = order.tree.sibling_next_of(held);
        }

        return null;
    }

    fn rank_annotated(order: *const VisitOrder, options: struct { child: u32, owner: u32 }) u32 {
        assert(order.tree.kind_at(options.owner) == .ann_assign);
        assert(order.tree.parent_of(options.child) == options.owner);

        const ordinal = order.ordinal_of(options.child);
        if (!order.is_compile()) return ordinal;

        return switch (ordinal) {
            0 => 1,
            1 => 2,
            else => 0,
        };
    }

    fn rank_argument(order: *const VisitOrder, owner: u32, path: *const Path) ?Rank {
        assert(order.tree.kind_at(owner) == .arguments);
        assert(path.child != null);

        const parent = order.tree.parent_of(owner) orelse return null;
        const held: Path = .{
            .child = owner,
            .grandchild = path.child,
            .great_grandchild = path.grandchild,
            .node = parent,
        };

        return order.rank_function(parent, &held);
    }

    fn rank_call(order: *const VisitOrder, path: *const Path, kind: CheckKind) Rank {
        const child = path.child.?;
        const parent = order.tree.parent_of(child).?;

        assert(order.tree.kind_at(parent) == .call or order.tree.kind_at(parent) == .class_def);
        assert(child > parent);

        const is_keyword = order.tree.kind_at(child) == .keyword;
        const is_checked = is_keyword and path.grandchild == null and
            (kind == .debug_assigned or kind == .keyword_repeated);

        if (is_checked) {
            if (!order.is_compile()) return .of(2, child);

            const is_first = order.version.at_least(.py311) and
                order.tree.kind_at(parent) == .call;

            return .of(if (is_first) 0 else 2, child);
        }

        if (is_keyword) return .of(4, child);

        const is_callee = order.tree.kind_at(parent) == .call and order.ordinal_of(child) == 0;
        if (is_callee) return .of(1, child);

        return .of(if (order.is_compile()) 3 else 1, child);
    }

    fn rank_class(order: *const VisitOrder, path: *const Path, kind: CheckKind) Rank {
        const child = path.child.?;

        assert(order.tree.kind_at(path.node) == .class_def);
        assert(order.tree.parent_of(child) == path.node);

        return switch (order.tree.kind_at(child)) {
            .block => .of(if (order.is_compile()) 3 else 10, child),
            .type_params => .of(2, child),
            else => base: {
                const held = order.rank_call(path, kind);

                break :base .of(4 + held.major, held.minor);
            },
        };
    }

    fn rank_clause(order: *const VisitOrder, options: struct { child: u32, clause: u32 }) ?Rank {
        assert(order.tree.kind_at(options.clause) == .comprehension);
        assert(order.tree.parent_of(options.child) == options.clause);

        const owner = order.tree.parent_of(options.clause) orelse return null;
        if (!opens_comprehension(order.tree.kind_at(owner))) return null;

        const path: Path = .{ .child = options.clause, .grandchild = options.child, .node = owner };

        return order.rank_comprehension(owner, &path);
    }

    fn rank_comprehension(order: *const VisitOrder, owner: u32, path: *const Path) ?Rank {
        assert(opens_comprehension(order.tree.kind_at(owner)));
        assert(path.node == owner);

        const child = path.child.?;

        if (order.tree.kind_at(child) != .comprehension) {
            const is_value = order.tree.kind_at(owner) == .dict_comp and
                order.ordinal_of(child) == 1;
            const is_early = is_value and !order.is_compile();

            return .of(comprehension_element, @intFromBool(!is_early));
        }

        const inner = path.grandchild orelse return null;
        const ordinal = order.ordinal_of(inner);

        if (ordinal == 1) {
            const is_outermost = order.is_clause_first(child);
            if (is_outermost) return .of(order.rank_iterable(owner), 0);

            return .of(comprehension_clauses, if (order.is_compile()) child else inner);
        }

        return .of(comprehension_clauses, inner);
    }

    fn rank_iterable(order: *const VisitOrder, owner: u32) u32 {
        assert(opens_comprehension(order.tree.kind_at(owner)));
        assert(owner < order.tree.count());

        if (!order.is_compile()) return 0;

        const is_inlined = order.version.at_least(.py312) and
            order.tree.kind_at(owner) != .generator_exp and
            !order.is_class_body(owner);

        return if (is_inlined) 0 else rank_last;
    }

    fn rank_for(order: *const VisitOrder, child: u32) u32 {
        assert(child > 0);
        assert(order.tree.parent_of(child) != null);

        const ordinal = order.ordinal_of(child);
        const is_swapped = order.is_compile() and ordinal < 2;
        const rank = if (is_swapped) 1 - ordinal else ordinal;

        assert(rank <= ordinal_max);

        return rank;
    }

    fn rank_function(order: *const VisitOrder, owner: u32, path: *const Path) ?Rank {
        assert(path.node == owner);

        const child = path.child.?;
        const kind = order.tree.kind_at(owner);
        const is_function = kind == .function_def or kind == .async_function_def;
        if (!is_function) return null;

        assert(order.tree.parent_of(child) == owner);

        const part: Part = switch (order.tree.kind_at(child)) {
            .arguments => return order.rank_parameter(child, path),
            .block => .body,
            .decorator => .decorator,
            .type_params => .type_parameters,
            else => return .of(order.rank_part(.annotation), rank_last),
        };

        return .of(order.rank_part(part), child);
    }

    fn rank_parameter(order: *const VisitOrder, arguments: u32, path: *const Path) ?Rank {
        assert(order.tree.kind_at(arguments) == .arguments);
        assert(path.child == arguments);

        const inner = path.grandchild orelse return null;
        if (order.tree.kind_at(inner) != .arg) return .of(order.rank_part(.default), inner);

        if (path.great_grandchild == null) {
            if (order.is_compile()) return .of(order.rank_part(.parameter_debug), inner);

            return .of(
                order.rank_part(.parameter),
                order.minor_bound(.{ .list = arguments, .parameter = inner }),
            );
        }

        const class = order.class_of(.{ .owner = arguments, .parameter = inner });
        const position: u32 = if (order.is_compile()) switch (class) {
            .plain => 0,
            .positional => 1,
            .variadic => 2,
            .keyword_only => 3,
            .keywords => 4,
        } else switch (class) {
            .positional => 0,
            .plain => 1,
            .variadic => 2,
            .keywords => 3,
            .keyword_only => 4,
        };
        const node_count = order.tree.count();
        const minor = @as(u64, position) * node_count + inner;

        return .of(order.rank_part(.annotation), minor);
    }

    fn rank_lambda(order: *const VisitOrder, options: struct { child: u32, owner: u32 }) Rank {
        assert(order.tree.kind_at(options.owner) == .lambda);
        assert(order.tree.parent_of(options.child) == options.owner);

        if (order.is_last(options.child)) return .of(2, options.child);

        if (order.tree.kind_at(options.child) == .arg) {
            if (order.is_compile()) return .of(0, options.child);

            return .of(
                1,
                order.minor_bound(.{ .list = options.owner, .parameter = options.child }),
            );
        }

        return .of(@intFromBool(order.is_compile()), options.child);
    }

    fn minor_bound(order: *const VisitOrder, options: struct { list: u32, parameter: u32 }) u64 {
        assert(order.tree.parent_of(options.parameter) == options.list);
        assert(options.parameter < order.tree.count());

        const position: u64 = switch (order.class_of(.{
            .owner = options.list,
            .parameter = options.parameter,
        })) {
            .plain, .positional => 0,
            .keyword_only => 1,
            .variadic => 2,
            .keywords => 3,
        };

        const minor = position * order.tree.count() + options.parameter;

        assert(minor >= options.parameter);

        return minor;
    }

    fn rank_named(order: *const VisitOrder, child: u32, kind: CheckKind) u32 {
        assert(child > 0);
        assert(order.tree.kind_at(order.tree.parent_of(child).?) == .named_expr);

        if (!order.is_last(child)) {
            const is_late = order.is_compile() or kind == .debug_assigned;

            return if (is_late) 2 else 0;
        }

        return 1;
    }

    fn rank_part(order: *const VisitOrder, part: Part) u32 {
        assert(@backingInt(part) <= @backingInt(Part.body));
        assert(@backingInt(Part.parameter) < @backingInt(Part.body));

        if (order.is_compile()) return @backingInt(part);

        if (order.version.at_least(.py312)) {
            return switch (part) {
                .default => @backingInt(Part.decorator),
                .decorator => @backingInt(Part.default),
                else => @backingInt(part),
            };
        }

        return switch (part) {
            .annotation => 1,
            .decorator => 2,
            .default => 0,
            else => @backingInt(part),
        };
    }

    fn rank_statement(order: *const VisitOrder, path: *const Path, kind: CheckKind) Rank {
        const child = path.child.?;

        assert(order.tree.parent_of(child) == path.node);
        assert(child > path.node);

        if (order.tree.kind_at(child) == .decorator) {
            return .{ .major = order.decorated_by(child), .minor = 1 };
        }

        const is_early = order.is_before_decorators(path, kind);

        return .{ .major = child, .minor = if (is_early) 0 else 2 };
    }

    fn is_before_decorators(
        order: *const VisitOrder,
        path: *const Path,
        kind: CheckKind,
    ) bool {
        assert(path.child != null);

        const child = path.child.?;

        assert(order.tree.parent_of(child) == path.node);

        if (order.is_compile()) return false;

        const inner = path.grandchild orelse return kind == .debug_assigned;
        const is_late = order.version.at_least(.py312);

        return switch (order.tree.kind_at(child)) {
            .async_function_def, .function_def => switch (order.tree.kind_at(inner)) {
                .arguments => part: {
                    const held = path.great_grandchild orelse break :part false;
                    if (order.tree.kind_at(held) != .arg) break :part true;

                    break :part !is_late and path.is_deep;
                },
                .block, .type_params => false,
                else => !is_late,
            },
            .class_def => !is_late and order.tree.kind_at(inner) != .block,
            else => false,
        };
    }

    fn rank_try(order: *const VisitOrder, options: struct { child: u32, owner: u32 }) u32 {
        assert(order.tree.parent_of(options.child) == options.owner);
        assert(options.child > options.owner);

        const is_else_early = if (order.is_compile())
            order.version.at_least(.py311) and order.tree.kind_at(options.owner) == .@"try"
        else
            !order.version.at_least(.py313);
        const is_finally_first = order.is_compile() and order.version == .py38;

        return switch (order.tree.kind_at(options.child)) {
            .else_clause => if (is_else_early) 2 else 4,
            .except_handler => 3,
            .finally_clause => if (is_finally_first) 0 else 5,
            else => 1,
        };
    }

    fn class_of(order: *const VisitOrder, options: struct { owner: u32, parameter: u32 }) Class {
        assert(order.tree.parent_of(options.parameter) == options.owner);
        assert(order.tree.kind_at(options.parameter) == .arg);

        const start = order.tree.at(options.parameter).token_start;
        const before = order.kind_before(start);
        if (before == .star) return .variadic;
        if (before == .star_star) return .keywords;

        const separators = order.separators_of(options.owner);
        if (separators.star < start) return .keyword_only;
        if (separators.slash > start) return .positional;
        return .plain;
    }

    fn separators_of(order: *const VisitOrder, list: u32) Separators {
        assert(list < order.tree.count());

        const held = order.separators;

        if (held.list != list) {
            held.* = .{ .list = list };
            order.separators_read(held);
        }

        assert(held.list == list);

        return held.*;
    }

    fn separators_read(order: *const VisitOrder, separators: *Separators) void {
        const list = order.tree.at(separators.list);
        const kind = order.tree.kind_at(separators.list);
        var position = list.token_start;
        var child = order.tree.child_first_of(separators.list);

        assert(kind == .arguments or kind == .lambda);
        assert(list.token_end <= order.raw.len);

        for (0..order.tree.count()) |_| {
            const node = child orelse break;
            const held = order.tree.at(node);

            order.separators_note(separators, .{ .end = held.token_start, .start = position });
            position = held.token_end;
            child = order.tree.sibling_next_of(node);
        }

        order.separators_note(separators, .{ .end = list.token_end, .start = position });
    }

    fn separators_note(
        order: *const VisitOrder,
        separators: *Separators,
        gap: struct { end: u32, start: u32 },
    ) void {
        assert(gap.start <= gap.end);
        assert(gap.end <= order.raw.len);

        for (order.raw[gap.start..gap.end], gap.start..) |kind, position| {
            const index: u32 = @intCast(position);

            switch (kind) {
                .slash => separators.slash = index,
                .star => separators.star = @min(separators.star, index),
                else => {},
            }
        }
    }

    fn decorated_by(order: *const VisitOrder, decorator: u32) u32 {
        assert(order.tree.kind_at(decorator) == .decorator);
        assert(decorator < order.tree.count());

        var held = decorator;

        for (0..order.tree.count()) |_| {
            if (order.tree.kind_at(held) != .decorator) break;

            held = order.tree.sibling_next_of(held) orelse break;
        }

        return held;
    }

    fn is_class_body(order: *const VisitOrder, node: u32) bool {
        assert(node < order.tree.count());
        assert(order.tree.count() > 0);

        var held = node;

        for (0..order.tree.count()) |_| {
            const parent = order.tree.parent_of(held) orelse return false;

            switch (order.tree.kind_at(parent)) {
                .async_function_def, .function_def => {
                    if (order.tree.kind_at(held) == .block) return false;
                },
                .class_def => if (order.tree.kind_at(held) == .block) return true,
                .lambda => return false,
                else => {},
            }

            held = parent;
        }

        return false;
    }

    fn is_clause_first(order: *const VisitOrder, clause: u32) bool {
        assert(order.tree.kind_at(clause) == .comprehension);

        const owner = order.tree.parent_of(clause) orelse return true;
        var child = order.tree.child_first_of(owner);

        for (0..3) |_| {
            const held = child orelse break;
            if (order.tree.kind_at(held) == .comprehension) return held == clause;

            child = order.tree.sibling_next_of(held);
        }

        return false;
    }

    fn is_compile(order: *const VisitOrder) bool {
        assert(order.tree.count() > 0);

        return order.stage == .compile;
    }

    fn is_dictionary_value(order: *const VisitOrder, child: u32) bool {
        assert(order.tree.parent_of(child) != null);
        assert(child < order.tree.count());

        const before = order.kind_before(order.tree.at(child).token_start);

        return before == .colon or before == .star_star;
    }

    fn is_last(order: *const VisitOrder, child: u32) bool {
        assert(child < order.tree.count());
        assert(order.tree.parent_of(child) != null);

        return order.tree.sibling_next_of(child) == null;
    }

    fn kind_before(order: *const VisitOrder, position: u32) ?Kind {
        assert(position <= order.raw.len);
        assert(order.raw.len == order.tokens.len);

        var held = position;

        for (0..position) |_| {
            held -= 1;

            if (order.raw[held] != .comment) return order.raw[held];
        }

        return null;
    }

    fn ordinal_of(order: *const VisitOrder, child: u32) u32 {
        assert(child < order.tree.count());

        const parent = order.tree.parent_of(child).?;

        assert(parent < child);

        var held = order.tree.child_first_of(parent);
        var ordinal: u32 = 0;

        for (0..ordinal_max) |_| {
            if (held.? == child) break;

            held = order.tree.sibling_next_of(held.?);
            ordinal += 1;
        }

        assert(ordinal <= ordinal_max);

        return ordinal;
    }
};

pub const Entry = struct {
    kind: CheckKind,
    node: u32,
};

pub const Separators = struct {
    list: u32 = std.math.maxInt(u32),
    slash: u32 = 0,
    star: u32 = std.math.maxInt(u32),
};

pub const Stage = enum {
    analysis,
    compile,
    symtable,
};

const Class = enum {
    keyword_only,
    keywords,
    plain,
    positional,
    variadic,
};

const Part = enum(u32) {
    decorator,
    parameter_debug,
    default,
    type_parameters,
    annotation,
    parameter,
    body,
};

const Path = struct {
    child: ?u32 = null,
    grandchild: ?u32 = null,
    great_grandchild: ?u32 = null,
    is_deep: bool = false,
    node: u32,

    fn climb(path: *Path, tree: *const Tree) void {
        assert(path.node > 0);

        const parent = tree.parent_of(path.node).?;

        assert(parent < path.node);

        path.is_deep = path.great_grandchild != null;
        path.great_grandchild = path.grandchild;
        path.grandchild = path.child;
        path.child = path.node;
        path.node = parent;
    }
};

const Rank = struct {
    major: u32,
    minor: u64,

    fn of(major: u32, minor: u64) Rank {
        assert(major <= rank_last);
        assert(minor <= minor_max);

        return .{ .major = major, .minor = minor };
    }
};

const Split = struct {
    current: Path,
    owner: u32,
    previous: Path,
};

const comprehension_clauses: u32 = 2;
const comprehension_element: u32 = 3;
const comprehension_own: u32 = 1;
const minor_max: u64 = @as(u64, std.math.maxInt(u32)) * 8;
const ordinal_max: u32 = 2;
const rank_last: u32 = std.math.maxInt(u32);

comptime {
    assert(comprehension_own < comprehension_clauses);
    assert(comprehension_clauses < comprehension_element);
}

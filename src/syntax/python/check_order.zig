const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CheckError = @import("check.zig").CheckError;
const CheckKind = @import("check.zig").CheckKind;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Feature = @import("check.zig").Feature;
const FoldedKind = @import("check_support.zig").FoldedKind;
const KeyInteger = @import("pattern_key.zig").KeyInteger;
const Kind = @import("kind.zig").Kind;
const MalformedReason = @import("lex.zig").MalformedReason;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const View = @import("ast.zig").View;
const cpython = @import("cpython.zig");
const location = @import("pgen.zig").location;
const recovery = @import("recovery.zig");
const scope_depth_max = @import("semantic.zig").scope_depth_max;
const visit_order = @import("visit_order.zig");
const walk_from = @import("../tree.zig").walk_from;
const Tree = TreeType(Kind);

pub const NestingInput = struct {
    errors: *ArrayType(CheckError),
    future_annotations: bool,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,
};

pub const OrderInput = struct {
    errors: *ArrayType(CheckError),
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,
};

pub const Phase = enum(u8) {
    parse,
    ast,
    future,
    symtable,
    symtable_analyze,
    compile,
};

const Entry = struct {
    anchor: u32,
    kind: CheckKind,
    offset: u32,
    phase: Phase,

    fn unanchored(entry: *const Entry) Entry {
        assert(entry.phase == .symtable_analyze);

        var held = entry.*;

        held.anchor = none;

        assert(held.offset == entry.offset);

        return held;
    }
};

const Edge = struct {
    node: u32,
    parent: u32,
};

const EntryPair = struct {
    current: Entry,
    previous: Entry,
};

const FinallyFrame = struct {
    clause: u32,
    pass: u8,
};

const NestFrame = struct {
    node: u32,
    outer_depth: u32,
    outer_exceptional: u32,
    outer_finally_depth: u32,
    outer_in_function: bool,
};

const ScopeOpen = struct {
    depth: u32,
    in_function: bool,
};

const NestWalker = struct {
    ascending: bool,
    current: u32,
    depth: u32,
    exceptional: u32,
    finallies: [finally_depth_max]FinallyFrame,
    finally_depth: u32,
    in_function: bool,
    input: *const NestingInput,
    limit: u32,
    overran: bool,
    scope_depth: u32,
    scopes: [scope_depth_max]NestFrame,

    fn step(walker: *NestWalker) bool {
        assert(walker.depth <= walker.limit);
        assert(walker.scope_depth <= scope_depth_max);

        if (walker.current == none) return false;
        if (walker.ascending) return walker.ascend();

        walker.descend();

        return walker.current != none;
    }

    fn overflow(walker: *NestWalker, span: Span, node: u32) void {
        assert(span.end() <= walker.input.source.len);
        assert(node < walker.input.tree.count());
        assert(walker.scope_depth <= scope_depth_max);

        if (walker.input.errors.full()) {
            walker.overran = true;
        } else {
            walker.input.errors.push(.{
                .anchor = walker.repeated_finally() orelse node,
                .kind = .blocks_nested_too_deep,
                .span = span,
            });
        }

        if (walker.scope_depth == 0) {
            walker.current = none;

            return;
        }

        walker.scope_depth -= 1;

        const frame = walker.scopes[walker.scope_depth];

        walker.depth = frame.outer_depth;
        walker.exceptional = frame.outer_exceptional;
        walker.finally_depth = frame.outer_finally_depth;
        walker.in_function = frame.outer_in_function;
        walker.current = frame.node;
        walker.ascending = true;
    }

    fn descend(walker: *NestWalker) void {
        const node = walker.current;
        const tree = walker.input.tree;
        const kind = tree.kind_at(node);

        assert(node < tree.count());
        assert(!walker.ascending);

        if (tree.parent_of(node)) |parent| {
            if (walker.is_uncompiled_child(.{ .node = node, .parent = parent }, kind)) {
                walker.ascending = true;

                return;
            }

            if (walker.enter_scope(.{ .node = node, .parent = parent }, kind)) return;
        }

        switch (kind) {
            .@"for", .@"while" => {
                if (walker.depth + 1 > walker.limit) {
                    return walker.overflow(walker.token_span_first(node), node);
                }

                const first = tree.child_first_of(node) orelse {
                    walker.ascending = true;

                    return;
                };

                if (tree.kind_at(first) != .else_clause) walker.depth += 1;

                walker.current = first;
            },
            .async_for => walker.descend_async_for(node),
            .with_item => walker.descend_with_item(node),
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                if (walker.view(node).child_first_of(.comprehension)) |clause| {
                    walker.current = clause.index();
                } else {
                    walker.descend_first(node);
                }
            },
            .comprehension => {
                const owner = tree.parent_of(node);
                const owned = owner != null and is_comp_owner(tree.kind_at(owner.?));

                const iterator = if (owned)
                    walker.child_index(.{ .node = node, .ordinal = 1 })
                else
                    none;

                if (iterator != none) {
                    walker.current = iterator;
                } else if (owned) {
                    walker.ascending = true;
                } else {
                    walker.descend_first(node);
                }
            },
            .@"try", .try_star => walker.descend_try(node),
            .except_handler => walker.descend_handler(node),
            else => walker.descend_first(node),
        }
    }

    fn descend_with_item(walker: *NestWalker, node: u32) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(node) == .with_item);
        assert(!walker.ascending);

        const owner = tree.parent_of(node);
        const owned = owner != null and
            (tree.kind_at(owner.?) == .with or tree.kind_at(owner.?) == .async_with);

        if (owned) {
            if (tree.child_first_of(node)) |context| {
                walker.current = context;
            } else {
                walker.ascending = true;
            }
        } else {
            walker.descend_first(node);
        }
    }

    fn descend_async_for(walker: *NestWalker, node: u32) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(node) == .async_for);
        assert(!walker.ascending);

        const iterator = walker.child_index(.{ .node = node, .ordinal = 1 });
        const has_iterator = iterator != none and
            tree.kind_at(iterator) != .block and
            tree.kind_at(iterator) != .else_clause;

        if (has_iterator) {
            walker.current = iterator;

            return;
        }

        if (walker.depth + 1 > walker.limit) {
            return walker.overflow(walker.token_span_first(node), node);
        }

        const first = tree.child_first_of(node) orelse {
            walker.ascending = true;

            return;
        };

        if (tree.kind_at(first) != .else_clause) walker.depth += 1;

        walker.current = first;
    }

    fn descend_try(walker: *NestWalker, node: u32) void {
        assert(node < walker.input.tree.count());
        assert(!walker.ascending);

        const held = walker.view(node);

        assert(held.kind() == .@"try" or held.kind() == .try_star);

        const has_finally = held.child_first_of(.finally_clause) != null;
        const has_handlers = held.child_first_of(.except_handler) != null;

        if (has_finally) {
            if (walker.depth + 1 > walker.limit) {
                return walker.overflow(walker.token_span_first(node), node);
            }

            walker.depth += 1;
        }

        if (has_handlers) {
            if (walker.depth + 1 > walker.limit) {
                return walker.overflow(walker.token_span_first(node), node);
            }

            walker.depth += 1;
        }

        if (held.child_first_of(.block)) |body| {
            walker.current = body.index();

            return;
        }

        if (has_handlers) walker.depth -= 1;
        if (has_finally) walker.depth -= 1;

        walker.ascending = true;
    }

    fn descend_handler(walker: *NestWalker, node: u32) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(node) == .except_handler);
        assert(!walker.ascending);

        const owner = tree.parent_of(node);
        const owned = owner != null and
            (tree.kind_at(owner.?) == .@"try" or tree.kind_at(owner.?) == .try_star);

        const first = tree.child_first_of(node) orelse {
            walker.ascending = true;

            return;
        };

        if (owned) {
            if (tree.kind_at(first) == .block) {
                if (walker.depth + 1 > walker.limit) {
                    return walker.overflow(walker.token_span_first(node), node);
                }

                walker.depth += 1;
            }
        }

        walker.current = first;
    }

    fn descend_first(walker: *NestWalker, node: u32) void {
        assert(node < walker.input.tree.count());
        assert(!walker.ascending);

        if (walker.input.tree.child_first_of(node)) |first| {
            walker.current = first;
        } else {
            walker.ascending = true;
        }
    }

    fn is_uncompiled_child(walker: *const NestWalker, edge: Edge, kind: Kind) bool {
        const tree = walker.input.tree;

        assert(edge.parent < edge.node);
        assert(tree.kind_at(edge.node) == kind);

        switch (tree.kind_at(edge.parent)) {
            .ann_assign => {
                if (walker.child_index(.{ .node = edge.parent, .ordinal = 1 }) != edge.node) {
                    return false;
                }

                if (walker.in_function) return true;

                if (walker.input.future_annotations) {
                    if (walker.input.version.at_least(.py310)) return true;

                    const target = tree.child_first_of(edge.parent) orelse return false;

                    return tree.kind_at(target) == .name_node;
                }

                if (walker.input.version.at_least(.py314)) {
                    const target = tree.child_first_of(edge.parent) orelse return false;

                    return tree.kind_at(target) != .name_node;
                }

                return false;
            },
            .arg => return walker.input.future_annotations,
            .async_function_def, .function_def => switch (kind) {
                .arguments, .block, .decorator, .type_params => return false,
                else => return walker.input.future_annotations,
            },
            else => return false,
        }
    }

    fn enter_scope(walker: *NestWalker, edge: Edge, kind: Kind) bool {
        assert(edge.parent < edge.node);
        assert(walker.input.tree.kind_at(edge.node) == kind);

        const open = walker.scope_open_of(edge, kind) orelse return false;
        const scope_blocked = walker.exceptional > 0 or walker.scope_depth >= scope_depth_max;

        if (scope_blocked) {
            walker.ascending = true;

            return true;
        }

        walker.scopes[walker.scope_depth] = .{
            .node = edge.node,
            .outer_depth = walker.depth,
            .outer_exceptional = walker.exceptional,
            .outer_finally_depth = walker.finally_depth,
            .outer_in_function = walker.in_function,
        };

        walker.scope_depth += 1;
        walker.depth = open.depth;
        walker.exceptional = 0;
        walker.in_function = open.in_function;

        return false;
    }

    fn scope_open_of(walker: *const NestWalker, edge: Edge, kind: Kind) ?ScopeOpen {
        const tree = walker.input.tree;
        const version = walker.input.version;

        assert(edge.parent < edge.node);
        assert(tree.kind_at(edge.node) == kind);

        const ann_scoped = version.at_least(.py314) or
            (walker.input.future_annotations and version.at_least(.py310));

        return switch (tree.kind_at(edge.parent)) {
            .async_function_def, .function_def => switch (kind) {
                .block => .{
                    .depth = @intFromBool(version.at_least(.py312) and
                        walker.stops_iteration(edge.parent)),
                    .in_function = true,
                },
                .arguments, .decorator, .type_params => null,
                else => blk: {
                    if (ann_scoped) break :blk .{ .depth = 0, .in_function = false };

                    if (walker.view(edge.parent).child_first_of(.type_params) == null) {
                        break :blk null;
                    }

                    break :blk .{ .depth = 0, .in_function = false };
                },
            },
            .arg => walker.argument_scope(edge.parent, ann_scoped),
            .class_def => switch (kind) {
                .block => .{ .depth = 0, .in_function = false },
                .decorator, .type_params => null,
                else => if (walker.view(edge.parent).child_first_of(.type_params) == null)
                    null
                else
                    .{ .depth = 0, .in_function = false },
            },
            .lambda => if (walker.is_child_last(edge))
                .{ .depth = 0, .in_function = true }
            else
                null,
            .ann_assign => blk: {
                if (!ann_scoped) break :blk null;

                if (walker.child_index(.{ .node = edge.parent, .ordinal = 1 }) != edge.node) {
                    break :blk null;
                }

                break :blk .{ .depth = 0, .in_function = false };
            },
            .param_spec, .type_var, .type_var_tuple => .{ .depth = 0, .in_function = false },
            .type_alias => if (walker.is_child_last(edge))
                .{ .depth = 0, .in_function = false }
            else
                null,
            else => null,
        };
    }

    fn argument_scope(walker: *const NestWalker, argument: u32, ann_scoped: bool) ?ScopeOpen {
        const tree = walker.input.tree;

        assert(tree.kind_at(argument) == .arg);

        if (ann_scoped) return .{ .depth = 0, .in_function = false };

        const arguments = tree.parent_of(argument) orelse return null;
        const owner = tree.parent_of(arguments) orelse return null;
        const owner_kind = tree.kind_at(owner);
        const is_fn = owner_kind == .function_def or owner_kind == .async_function_def;
        if (!is_fn) return null;
        if (walker.view(owner).child_first_of(.type_params) == null) return null;
        return .{ .depth = 0, .in_function = false };
    }

    fn ascend(walker: *NestWalker) bool {
        const node = walker.current;
        const tree = walker.input.tree;

        assert(node < tree.count());
        assert(walker.ascending);

        while (walker.scope_depth > 0) {
            if (walker.scopes[walker.scope_depth - 1].node != node) break;

            walker.scope_depth -= 1;

            const frame = walker.scopes[walker.scope_depth];

            walker.depth = frame.outer_depth;
            walker.exceptional = frame.outer_exceptional;
            walker.finally_depth = frame.outer_finally_depth;
            walker.in_function = frame.outer_in_function;
        }

        const parent = tree.parent_of(node) orelse return false;

        switch (tree.kind_at(parent)) {
            .@"for", .@"while" => {
                if (tree.sibling_next_of(node)) |next| {
                    if (tree.kind_at(next) == .else_clause) walker.depth -= 1;

                    walker.visit(next);
                } else {
                    if (tree.kind_at(node) != .else_clause) walker.depth -= 1;

                    walker.current = parent;
                }
            },
            .async_for => walker.ascend_async_for(.{ .node = node, .parent = parent }),
            .with_item => walker.ascend_with_item(.{ .node = node, .parent = parent }),
            .async_with, .with => {
                if (tree.sibling_next_of(node)) |next| {
                    walker.visit(next);
                } else {
                    walker.depth -= walker.with_item_count(parent);
                    walker.current = parent;
                }
            },
            .comprehension => walker.ascend_comprehension(.{ .node = node, .parent = parent }),
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                walker.ascend_comp_owner(.{ .node = node, .parent = parent });
            },
            .except_handler => walker.ascend_handler(.{ .node = node, .parent = parent }),
            .@"try", .try_star => walker.ascend_try(.{ .node = node, .parent = parent }),
            else => walker.ascend_sibling(.{ .node = node, .parent = parent }),
        }

        return walker.current != none;
    }

    fn ascend_with_item(walker: *NestWalker, edge: Edge) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(edge.parent) == .with_item);
        assert(edge.parent < edge.node);

        const owner = tree.parent_of(edge.parent);
        const owned = owner != null and
            (tree.kind_at(owner.?) == .with or tree.kind_at(owner.?) == .async_with);

        if (owned) {
            const is_entered = tree.child_first_of(edge.parent) == edge.node and
                !walker.is_tuple_rest(.{ .item = edge.parent, .node = owner.? });

            if (is_entered) {
                if (walker.depth + 1 > walker.limit) {
                    const span = if (walker.input.version.at_least(.py312))
                        walker.view(edge.node).unwrap_parenthesized().span()
                    else
                        walker.token_span_first(owner.?);

                    walker.overflow(span, edge.parent);

                    return;
                }

                walker.depth += 1;
            }
        }

        walker.ascend_sibling(edge);
    }

    fn ascend_sibling(walker: *NestWalker, edge: Edge) void {
        assert(edge.parent < edge.node);
        assert(walker.ascending);

        if (walker.input.tree.sibling_next_of(edge.node)) |next| {
            walker.visit(next);
        } else {
            walker.current = edge.parent;
        }
    }

    fn ascend_async_for(walker: *NestWalker, edge: Edge) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(edge.parent) == .async_for);
        assert(edge.parent < edge.node);

        const target = walker.child_index(.{ .node = edge.parent, .ordinal = 0 });
        const iterator = walker.child_index(.{ .node = edge.parent, .ordinal = 1 });
        const iterator_missing = iterator == none or
            tree.kind_at(iterator) == .block or
            tree.kind_at(iterator) == .else_clause;

        if (iterator_missing) {
            if (tree.sibling_next_of(edge.node)) |next| {
                if (tree.kind_at(next) == .else_clause) walker.depth -= 1;

                walker.visit(next);
            } else {
                if (tree.kind_at(edge.node) != .else_clause) walker.depth -= 1;

                walker.current = edge.parent;
            }

            return;
        }

        if (edge.node == iterator) {
            if (walker.depth + 1 > walker.limit) {
                return walker.overflow(walker.token_span_first(edge.parent), edge.parent);
            }

            walker.depth += 1;
            return walker.visit(target);
        }

        if (edge.node == target) {
            const body = walker.child_index(.{ .node = edge.parent, .ordinal = 2 });

            if (body == none) {
                walker.depth -= 1;
                walker.current = edge.parent;
            } else {
                if (tree.kind_at(body) == .else_clause) walker.depth -= 1;

                walker.visit(body);
            }

            return;
        }

        if (tree.kind_at(edge.node) == .else_clause) {
            walker.current = edge.parent;

            return;
        }

        walker.depth -= 1;

        if (tree.sibling_next_of(edge.node)) |else_node| {
            walker.visit(else_node);
        } else {
            walker.current = edge.parent;
        }
    }

    fn ascend_comprehension(walker: *NestWalker, edge: Edge) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(edge.parent) == .comprehension);
        assert(edge.parent < edge.node);

        const comp = tree.parent_of(edge.parent) orelse return walker.ascend_sibling(edge);

        if (!is_comp_owner(tree.kind_at(comp))) {
            return walker.ascend_sibling(edge);
        }

        const target = walker.child_index(.{ .node = edge.parent, .ordinal = 0 });
        const iterator = walker.child_index(.{ .node = edge.parent, .ordinal = 1 });

        if (edge.node == iterator) {
            const clause_first = walker.view(comp).child_first_of(.comprehension).?.index();
            const opens_scope = tree.kind_at(comp) == .generator_exp or
                !walker.input.version.at_least(.py312);
            const opens_comp_scope = edge.parent == clause_first and opens_scope;

            if (opens_comp_scope) {
                if (!walker.enter_comprehension(comp)) return;
            }

            const is_async = walker.input.version.at_least(.py310) and
                walker.view(edge.parent).token_first(.async_keyword) != null;

            if (is_async) {
                if (walker.depth + 1 > walker.limit) {
                    return walker.overflow(walker.span_of(comp), comp);
                }

                walker.depth += 1;
            }

            return walker.visit(target);
        }

        if (edge.node == target) {
            if (tree.sibling_next_of(iterator)) |if_first| {
                walker.visit(if_first);
            } else {
                walker.current = edge.parent;
            }

            return;
        }

        walker.ascend_sibling(edge);
    }

    fn enter_comprehension(walker: *NestWalker, comp: u32) bool {
        assert(is_comp_owner(walker.input.tree.kind_at(comp)));
        assert(walker.scope_depth <= scope_depth_max);

        const is_skipped = walker.exceptional > 0 or walker.scope_depth >= scope_depth_max;

        if (is_skipped) {
            walker.current = comp;

            return false;
        }

        walker.scopes[walker.scope_depth] = .{
            .node = comp,
            .outer_depth = walker.depth,
            .outer_exceptional = walker.exceptional,
            .outer_finally_depth = walker.finally_depth,
            .outer_in_function = walker.in_function,
        };

        walker.scope_depth += 1;
        walker.depth = 0;
        walker.exceptional = 0;
        walker.in_function = false;

        return true;
    }

    fn ascend_comp_owner(walker: *NestWalker, edge: Edge) void {
        const tree = walker.input.tree;

        assert(edge.parent < edge.node);
        assert(walker.ascending);

        if (tree.kind_at(edge.node) == .comprehension) {
            if (tree.sibling_next_of(edge.node)) |next| {
                if (tree.kind_at(next) == .comprehension) {
                    return walker.visit(next);
                }
            }

            if (tree.child_first_of(edge.parent)) |first| {
                if (tree.kind_at(first) != .comprehension) {
                    return walker.visit(first);
                }
            }
        } else if (tree.sibling_next_of(edge.node)) |next| {
            if (tree.kind_at(next) != .comprehension) {
                return walker.visit(next);
            }
        } else {}

        const inlined = tree.kind_at(edge.parent) != .generator_exp and
            walker.input.version.at_least(.py312);

        if (inlined) walker.depth -= walker.async_clause_count(edge.parent);

        walker.current = edge.parent;
    }

    fn ascend_handler(walker: *NestWalker, edge: Edge) void {
        const tree = walker.input.tree;

        assert(tree.kind_at(edge.parent) == .except_handler);
        assert(edge.parent < edge.node);

        const owner = tree.parent_of(edge.parent);
        const owned = owner != null and
            (tree.kind_at(owner.?) == .@"try" or tree.kind_at(owner.?) == .try_star);

        if (!owned) {
            return walker.ascend_sibling(edge);
        }

        if (tree.kind_at(edge.node) == .block) {
            walker.depth -= 1;
            walker.current = edge.parent;

            return;
        }

        if (tree.sibling_next_of(edge.node)) |next| {
            if (tree.kind_at(next) == .block) {
                if (walker.depth + 1 > walker.limit) {
                    return walker.overflow(walker.token_span_first(edge.parent), edge.parent);
                }

                walker.depth += 1;
            }

            return walker.visit(next);
        }

        walker.current = edge.parent;
    }

    fn ascend_try(walker: *NestWalker, edge: Edge) void {
        assert(edge.parent < edge.node);
        assert(edge.parent < walker.input.tree.count());

        const tree = walker.input.tree;
        const held = walker.view(edge.parent);

        assert(held.kind() == .@"try" or held.kind() == .try_star);

        if (tree.kind_at(edge.node) == .except_handler) {
            if (tree.sibling_next_of(edge.node)) |next| {
                if (tree.kind_at(next) == .except_handler) {
                    return walker.visit(next);
                }
            }
        }

        const else_first = held.kind() == .@"try" and walker.input.version.at_least(.py311);
        const handler_first = held.child_first_of(.except_handler);
        const else_node = held.child_first_of(.else_clause);
        const finally_node = held.child_first_of(.finally_clause);

        switch (tree.kind_at(edge.node)) {
            .block => {
                if (handler_first != null) walker.depth -= 1;

                const run_else = handler_first != null and else_first and else_node != null;

                if (run_else) {
                    walker.visit(else_node.?.index());
                } else if (handler_first) |handler| {
                    if (walker.input.version.at_least(.py39)) walker.depth += 1;

                    walker.visit(handler.index());
                } else {
                    walker.ascend_try_finally(edge.parent, finally_node);
                }
            },
            .else_clause => {
                const run_handler = else_first and handler_first != null;

                if (run_handler) {
                    walker.depth += 1;
                    walker.visit(handler_first.?.index());
                } else {
                    walker.ascend_try_finally(edge.parent, finally_node);
                }
            },
            .except_handler => {
                if (walker.input.version.at_least(.py39)) walker.depth -= 1;

                const run_else = !else_first and else_node != null;

                if (run_else) {
                    walker.visit(else_node.?.index());
                } else {
                    walker.ascend_try_finally(edge.parent, finally_node);
                }
            },
            .finally_clause => walker.leave_finally(.{
                .clause = edge.node,
                .parent = edge.parent,
            }),
            else => walker.current = edge.parent,
        }
    }

    fn visit(walker: *NestWalker, node: u32) void {
        assert(node < walker.input.tree.count());

        walker.current = node;
        walker.ascending = false;
    }

    fn ascend_try_finally(walker: *NestWalker, parent: u32, finally_node: ?View) void {
        assert(parent < walker.input.tree.count());

        if (finally_node) |clause| {
            walker.depth -= 1;
            walker.enter_finally(.{ .clause = clause.index(), .parent = parent });
        } else {
            walker.current = parent;
        }
    }

    fn enter_finally(walker: *NestWalker, options: struct { clause: u32, parent: u32 }) void {
        assert(options.parent < options.clause);
        assert(walker.input.tree.kind_at(options.clause) == .finally_clause);
        assert(walker.depth < walker.limit);

        if (walker.finally_depth >= finally_depth_max) {
            walker.current = options.parent;

            return;
        }

        if (walker.exceptional == 0) {
            walker.finallies[walker.finally_depth] = .{ .clause = options.clause, .pass = 1 };
            walker.finally_depth += 1;
            return walker.visit(options.clause);
        }

        walker.finallies[walker.finally_depth] = .{ .clause = options.clause, .pass = 2 };
        walker.finally_depth += 1;
        walker.depth += 1;
        walker.exceptional += 1;
        walker.visit(options.clause);
    }

    fn leave_finally(walker: *NestWalker, options: struct { clause: u32, parent: u32 }) void {
        assert(walker.input.tree.kind_at(options.clause) == .finally_clause);
        assert(options.parent < options.clause);

        const matches_top = walker.finally_depth > 0 and
            walker.finallies[walker.finally_depth - 1].clause == options.clause;

        if (matches_top) {
            const top = &walker.finallies[walker.finally_depth - 1];

            if (top.pass == 1) {
                assert(walker.depth < walker.limit);

                top.pass = 2;
                walker.depth += 1;
                walker.exceptional += 1;
                return walker.visit(options.clause);
            }

            walker.finally_depth -= 1;
            walker.depth -= 1;
            walker.exceptional -= 1;
        }

        walker.current = options.parent;
    }

    fn repeated_finally(walker: *const NestWalker) ?u32 {
        assert(walker.finally_depth <= finally_depth_max);
        assert(walker.exceptional <= walker.finally_depth);

        if (walker.exceptional == 0) return null;
        if (!walker.input.version.at_least(.py39)) return null;

        for (walker.finallies[0..walker.finally_depth]) |frame| {
            if (frame.pass == 2) return frame.clause;
        }

        return null;
    }

    fn stops_iteration(walker: *const NestWalker, node: u32) bool {
        assert(node < walker.input.tree.count());

        const tree = walker.input.tree;
        const kind = tree.kind_at(node);

        assert(kind == .function_def or kind == .async_function_def);

        if (kind == .async_function_def) return true;

        const block = walker.view(node).child_first_of(.block) orelse return false;
        var steps = walk_from(Tree, tree, block.index());
        var inner: u32 = 0;

        for (0..steps.step_max) |_| {
            const stepped = steps.next() orelse break;

            switch (stepped) {
                .enter => |held| {
                    const held_kind = tree.kind_at(held);

                    switch (held_kind) {
                        .async_function_def,
                        .class_def,
                        .function_def,
                        .generator_exp,
                        .lambda,
                        .param_spec,
                        .type_alias,
                        .type_var,
                        .type_var_tuple,
                        => inner += 1,
                        .await, .yield, .yield_from => if (inner == 0) return true,
                        .comprehension => {
                            const is_awaited = inner == 0 and walker.is_async_clause(held);
                            if (is_awaited) return true;
                        },
                        else => {},
                    }
                },
                .leave => |held| switch (tree.kind_at(held)) {
                    .async_function_def,
                    .class_def,
                    .function_def,
                    .generator_exp,
                    .lambda,
                    .param_spec,
                    .type_alias,
                    .type_var,
                    .type_var_tuple,
                    => inner -= 1,
                    else => {},
                },
            }
        }

        return false;
    }

    fn is_async_clause(walker: *const NestWalker, clause: u32) bool {
        assert(walker.input.tree.kind_at(clause) == .comprehension);

        return walker.view(clause).token_first(.async_keyword) != null;
    }

    fn async_clause_count(walker: *const NestWalker, node: u32) u32 {
        assert(node < walker.input.tree.count());
        assert(walker.input.version.at_least(.py312));

        var clauses = walker.view(node).children_of(.comprehension);
        var count: u32 = 0;

        for (0..walker.input.tree.count()) |_| {
            const clause = clauses.next() orelse break;
            if (walker.child_index(.{ .node = clause.index(), .ordinal = 1 }) == none) continue;
            if (clause.token_first(.async_keyword) == null) continue;

            count += 1;
        }

        assert(count <= walker.input.tree.count());

        return count;
    }

    fn is_tuple_rest(walker: *const NestWalker, options: struct { item: u32, node: u32 }) bool {
        assert(options.node < options.item);
        assert(walker.input.tree.kind_at(options.item) == .with_item);

        if (walker.input.version.at_least(.py39)) return false;
        if (walker.view(options.node).token_first(.paren_open) == null) return false;

        return walker.input.tree.child_first_of(options.node) != options.item;
    }

    fn with_item_count(walker: *const NestWalker, node: u32) u32 {
        assert(node < walker.input.tree.count());
        assert(walker.input.tree.kind_at(node) == .with or
            walker.input.tree.kind_at(node) == .async_with);

        var items = walker.view(node).children_of(.with_item);
        var count: u32 = 0;

        for (0..walker.input.tree.count()) |_| {
            const item = items.next() orelse break;
            if (walker.input.tree.child_first_of(item.index()) == null) continue;
            if (walker.is_tuple_rest(.{ .item = item.index(), .node = node })) continue;

            count += 1;
        }

        assert(count <= walker.input.tree.count());

        return count;
    }

    fn child_index(walker: *const NestWalker, options: struct { node: u32, ordinal: u32 }) u32 {
        assert(options.node < walker.input.tree.count());
        assert(options.ordinal < walker.input.tree.count());

        const held = walker.view(options.node).child_at(options.ordinal) orelse return none;

        return held.index();
    }

    fn is_child_last(walker: *const NestWalker, edge: Edge) bool {
        assert(edge.parent < edge.node);
        assert(walker.input.tree.parent_of(edge.node) == edge.parent);

        return walker.input.tree.sibling_next_of(edge.node) == null;
    }

    fn token_span_first(walker: *const NestWalker, node: u32) Span {
        assert(node < walker.input.tree.count());
        assert(walker.input.tokens.len == walker.input.raw.len);

        const held = walker.view(node);

        return held.token_at(held.token_start()).span();
    }

    fn span_of(walker: *const NestWalker, node: u32) Span {
        assert(node < walker.input.tree.count());
        assert(walker.input.tokens.len == walker.input.raw.len);

        return walker.input.tree.at(node).span(Token, walker.input.tokens);
    }

    fn view(walker: *const NestWalker, node: u32) View {
        assert(node < walker.input.tree.count());
        assert(walker.input.tokens.len == walker.input.raw.len);

        return View.init(walker.input.tree, walker.input.tokens, walker.input.raw, node);
    }
};

pub const Folded = struct {
    int_value: ?i64 = null,
    kind: FoldedKind,
    length: ?u32 = null,
    origin: u32 = none,
    repeat_unit: u32 = 0,
    truthy: ?bool = null,
};

pub const FoldBinaryNumeric = struct {
    left: Folded,
    operator: Kind,
    right: Folded,
};

const block_depth_max: u32 = 21;
const block_depth_max_pre312: u32 = 20;
const finally_depth_max: u32 = 256;
const none: u32 = std.math.maxInt(u32);
pub const sequence_bytes_max: u32 = 4096;
const sequence_tuple_max: u32 = 256;

comptime {
    assert(block_depth_max_pre312 < block_depth_max);
    assert(finally_depth_max >= block_depth_max);
}

comptime {
    assert(sequence_tuple_max < sequence_bytes_max);
}

pub fn phase_of(err: CheckError, source: []const u8, version: PythonVersion) Phase {
    assert(err.span.end() <= source.len);
    assert(@backingInt(version) >= @backingInt(PythonVersion.py38));

    return switch (err.kind) {
        .debug_assigned => if (version == .py38)
            .ast
        else if (version.at_least(.py314))
            .symtable
        else
            .compile,
        .keyword_repeated => if (version == .py38) .ast else .compile,
        .async_comprehension_outside_async,
        .await_outside_async,
        .await_outside_function,
        .debug_deleted,
        .future_import_late,
        => if (version.at_least(.py314)) .symtable else .compile,
        .future_braces,
        .future_feature_undefined,
        => .future,
        .f_string_debug_nested, .keyword_constant => if (version.at_least(.py39)) .parse else .ast,
        .integer_digits_exceeded => if (version == .py38) .ast else .parse,
        .f_string_unparenthesized_generator,
        .lazy_future_import,
        .type_parameter_bound,
        .type_parameters_empty,
        => .parse,
        .target_assign_invalid => if (version.at_least(.py39)) .parse else .ast,
        .target_delete_invalid => delete_target_phase(err, source, version),
        .unsupported => |feature| unsupported_phase(feature, version),
        .annotated_global,
        .annotated_nonlocal,
        .comprehension_in_class_annotation_scope,
        .duplicate_parameter,
        .expression_in_type_scope,
        .global_after_use,
        .import_star_not_module,
        .lambda_in_class_annotation_scope,
        .lazy_import_in_class,
        .lazy_import_in_function,
        .lazy_import_in_try,
        .lazy_import_star,
        .nonlocal_after_assign,
        .nonlocal_after_use,
        .parameter_global,
        .parameter_nonlocal,
        .type_parameter_duplicate,
        .type_parameter_reserved,
        .walrus_comprehension_in_class,
        .walrus_comprehension_in_generic,
        .walrus_comprehension_in_type_alias,
        .walrus_comprehension_in_type_bound,
        .walrus_in_comprehension_iterable,
        .walrus_rebinds_comprehension_variable,
        .yield_in_comprehension,
        => .symtable,
        .nonlocal_and_global,
        .nonlocal_at_module,
        .nonlocal_type_parameter,
        .nonlocal_without_binding,
        => .symtable_analyze,
        else => .compile,
    };
}

fn unsupported_phase(feature: Feature, version: PythonVersion) Phase {
    assert(@backingInt(version) >= @backingInt(PythonVersion.py38));

    if (feature != .comprehension_unpacking) return .parse;
    return if (version == .py38) .ast else .parse;
}

fn delete_target_phase(err: CheckError, source: []const u8, version: PythonVersion) Phase {
    assert(err.kind == .target_delete_invalid);
    assert(err.span.end() <= source.len);

    if (version.at_least(.py39)) return .parse;

    if (err.span.length > 0) {
        if (source[err.span.offset] == '*') return .compile;
    }

    return .ast;
}

pub fn order_errors(input: *const OrderInput) void {
    assert(input.source.len <= std.math.maxInt(u32));
    assert(input.errors.count() <= input.errors.capacity());
    assert(input.tokens.len == input.raw.len);

    const slice = input.errors.slice();

    if (slice.len > 1) {
        var index: usize = 1;

        while (index < slice.len) : (index += 1) {
            const current = slice[index];
            const phase_current = phase_ordered(input, current);
            var slot = index;

            while (slot > 0) {
                const previous = slice[slot - 1];
                const phase_previous = phase_ordered(input, previous);
                const pair: EntryPair = .{
                    .current = .{
                        .anchor = current.anchor,
                        .kind = current.kind,
                        .offset = current.span.offset,
                        .phase = phase_current,
                    },
                    .previous = .{
                        .anchor = previous.anchor,
                        .kind = previous.kind,
                        .offset = previous.span.offset,
                        .phase = phase_previous,
                    },
                };
                if (!precedes(input, &pair)) break;

                slice[slot] = previous;
                slot -= 1;
            }

            slice[slot] = current;
        }
    }

    adjust_fstring_errors(input);
}

fn precedes(input: *const OrderInput, pair: *const EntryPair) bool {
    assert(@backingInt(pair.current.phase) <= @backingInt(Phase.compile));
    assert(@backingInt(pair.previous.phase) <= @backingInt(Phase.compile));

    if (@backingInt(pair.current.phase) != @backingInt(pair.previous.phase)) {
        return @backingInt(pair.current.phase) < @backingInt(pair.previous.phase);
    }

    if (pair.current.phase == .parse) return pair.current.offset < pair.previous.offset;

    const stage: visit_order.Stage = switch (pair.current.phase) {
        .compile => .compile,
        .symtable => .symtable,
        .symtable_analyze => return precedes_analyzed(input, pair),
        else => return false,
    };

    return precedes_visited(input, pair, stage);
}

fn precedes_analyzed(input: *const OrderInput, pair: *const EntryPair) bool {
    assert(pair.current.phase == .symtable_analyze);
    assert(pair.previous.phase == .symtable_analyze);

    const statements: EntryPair = .{
        .current = pair.current.unanchored(),
        .previous = pair.previous.unanchored(),
    };

    if (precedes_visited(input, &statements, .analysis)) return true;

    const reversed: EntryPair = .{
        .current = statements.previous,
        .previous = statements.current,
    };

    if (precedes_visited(input, &reversed, .analysis)) return false;
    return precedes_visited(input, pair, .symtable);
}

fn precedes_visited(
    input: *const OrderInput,
    pair: *const EntryPair,
    stage: visit_order.Stage,
) bool {
    assert(pair.current.phase == pair.previous.phase);
    assert(input.tokens.len == input.raw.len);

    var separators: visit_order.Separators = .{};

    const order: visit_order.VisitOrder = .{
        .raw = input.raw,
        .separators = &separators,
        .source = input.source,
        .stage = stage,
        .tokens = input.tokens,
        .tree = input.tree,
        .version = input.version,
    };

    return order.precedes(&.{
        .current = order.entry_of(pair.current.kind, .{
            .anchor = pair.current.anchor,
            .offset = pair.current.offset,
        }),
        .previous = order.entry_of(pair.previous.kind, .{
            .anchor = pair.previous.anchor,
            .offset = pair.previous.offset,
        }),
    });
}

fn phase_ordered(input: *const OrderInput, err: CheckError) Phase {
    assert(err.span.end() <= input.source.len);
    assert(input.tree.count() > 0);

    const phase = phase_of(err, input.source, input.version);
    if (err.kind != .future_import_late) return phase;
    if (input.version.at_least(.py312)) return phase;

    return if (is_future_joined(input, err.anchor)) .future else phase;
}

fn is_future_joined(input: *const OrderInput, statement: u32) bool {
    assert(statement < input.tree.count());
    assert(input.tree.kind_at(statement) == .import_from);

    if (input.tree.parent_of(statement) != 0) return false;

    const offset = input.tree.at(statement).span(Token, input.tokens).offset;
    var child = input.tree.child_first_of(0);
    var is_first = true;

    for (0..input.tree.count()) |_| {
        const node = child orelse return false;
        if (node == statement) return false;

        const start = input.tree.at(node).span(Token, input.tokens).offset;
        const is_leading = is_future_import(input, node) or
            (is_first and starts_string_literal(input.source, start));
        if (!is_leading) return on_same_line(input.source, .{ .first = start, .second = offset });

        is_first = false;
        child = input.tree.sibling_next_of(node);
    }

    return false;
}

fn is_future_import(input: *const OrderInput, node: u32) bool {
    assert(node < input.tree.count());
    assert(input.raw.len == input.tokens.len);

    if (input.tree.kind_at(node) != .import_from) return false;

    const token = input.tree.at(node).token_start + 1;
    if (token >= input.tokens.len) return false;

    const held = input.tokens[token];

    return std.mem.eql(u8, input.source[held.offset..held.end()], "__future__");
}

fn adjust_fstring_errors(input: *const OrderInput) void {
    assert(input.source.len <= std.math.maxInt(u32));
    assert(input.tokens.len == input.raw.len);

    if (input.version.at_least(.py312)) return;

    for (input.errors.slice()) |*err| {
        if (is_fstring_reparse_check(err.*, input.source, input.version)) {
            if (recovery.fstring_reparse_span(
                input.source,
                input.tokens,
                input.raw,
                err.span,
                input.version,
            )) |adjusted| {
                err.span = adjusted;
            }

            continue;
        }

        if (is_fstring_skip_fix(err.kind)) continue;

        if (is_keyword_moved(input, err)) continue;

        const request: location.Request = .{
            .offset = err.span.offset,
            .raw = input.raw,
            .source = input.source,
            .tokens = input.tokens,
            .tree = input.tree,
            .version = input.version,
        };

        const offset = location.located(&request) orelse continue;
        const is_exact = input.version.at_least(.py310) and offset == err.span.offset;
        if (is_exact) continue;

        err.span = .{ .length = 0, .offset = offset };
    }
}

fn is_keyword_moved(input: *const OrderInput, err: *const CheckError) bool {
    assert(err.span.end() <= input.source.len);
    assert(input.tokens.len == input.raw.len);

    if (err.kind != .keyword_repeated) return false;

    const keyword = input.tree.at(err.anchor).span(Token, input.tokens).offset;

    return keyword != err.span.offset;
}

fn is_fstring_reparse_check(err: CheckError, source: []const u8, version: PythonVersion) bool {
    assert(err.span.end() <= source.len);
    assert(!version.at_least(.py312));

    return switch (err.kind) {
        .starred_misplaced => version.at_least(.py39),
        .unsupported => |feature| switch (feature) {
            .comprehension_unpacking => if (version == .py38)
                err.span.offset < source.len and source[err.span.offset] == 'f'
            else
                true,
            .starred_subscript => !version.at_least(.py311),
            else => false,
        },
        else => false,
    };
}

fn is_fstring_skip_fix(kind: CheckKind) bool {
    return switch (kind) {
        .f_string_debug_nested, .f_string_unparenthesized_generator => true,
        .unsupported => |feature| feature == .f_string_syntax,
        else => false,
    };
}

pub fn reconcile_errors(
    source: []const u8,
    diagnostics: *ArrayType(Diagnostic),
    checks: *ArrayType(CheckError),
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(checks.count() <= checks.capacity());

    if (diagnostics.count() > 0) {
        reconcile_with_syntax(source, diagnostics, checks, version);

        return;
    }

    if (checks.count() == 0) return;

    const first = checks.get(0);
    const top_phase = phase_of(first, source, version);
    const promoted_phase = top_phase == .parse or top_phase == .ast;
    if (!promoted_phase) return;

    const promoted = promoted_diagnostic(first);

    if (diagnostics.count() < diagnostics.capacity()) diagnostics.push(promoted);

    retain_phase(checks, source, version, top_phase);
}

pub fn reconcile_fault(
    source: []const u8,
    diagnostics: *ArrayType(Diagnostic),
    checks: *ArrayType(CheckError),
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostics.count() > 0);
    assert(checks.count() <= checks.capacity());

    const first = &diagnostics.slice()[0];
    const offset = first.span.offset;

    retain_phase(checks, source, version, .parse);

    const slice = checks.slice();
    var write: u32 = 0;

    for (slice) |err| {
        const is_same = err.span.offset == offset and first.detail == cpython.detail;

        if (is_same) first.* = promoted_diagnostic(err);
        if (err.span.offset <= offset) continue;

        slice[write] = err;
        write += 1;
    }

    checks.truncate(write);
}

fn reconcile_with_syntax(
    source: []const u8,
    diagnostics: *ArrayType(Diagnostic),
    checks: *ArrayType(CheckError),
    version: PythonVersion,
) void {
    assert(diagnostics.count() > 0);
    assert(source.len <= std.math.maxInt(u32));

    const syntax_first = earliest_diagnostic(diagnostics.const_slice());

    if (!is_fatal_diagnostic(syntax_first)) {
        const ast_deferred_38 = version == .py38 and syntax_first.detail == recovery.detail_ast_38;

        if (earliest_parse_check(checks.const_slice(), source, version)) |best| {
            const outranked = !ast_deferred_38 and
                best.span.offset < syntax_first.span.offset and
                syntax_outranks_check(source, syntax_first, best, version);

            if (outranked) {
                checks.truncate(0);

                return;
            }

            const is_fault = syntax_first.detail == cpython.detail;
            const is_named = is_fault and best.span.offset == syntax_first.span.offset;
            const is_before = best.span.offset < syntax_first.span.offset;
            const beats_syntax = ast_deferred_38 or is_named or is_before;

            if (beats_syntax) {
                promote_check(diagnostics, best);
                retain_phase(checks, source, version, .parse);

                return;
            }
        }

        if (ast_deferred_38) {
            if (earliest_ast_check(checks.const_slice(), source, version)) |best| {
                if (best.span.offset < syntax_first.span.offset) promote_check(diagnostics, best);
            }

            retain_phase(checks, source, version, .ast);

            return;
        }
    }

    retain_phase(checks, source, version, .parse);
}

fn promote_check(diagnostics: *ArrayType(Diagnostic), best: CheckError) void {
    assert(diagnostics.capacity() > 0);
    assert(best.span.length <= std.math.maxInt(u32) - best.span.offset);

    diagnostics.truncate(0);
    diagnostics.push(promoted_diagnostic(best));
}

fn promoted_diagnostic(err: CheckError) Diagnostic {
    assert(err.span.length <= std.math.maxInt(u32) - err.span.offset);

    const kind = promoted_kind(err.kind);
    const reason = promoted_reason(err.kind);

    assert(!kind.includes_found());

    return .{
        .detail = @backingInt(reason),
        .expected = null,
        .found = null,
        .kind = kind,
        .span = err.span,
    };
}

fn promoted_kind(kind: CheckKind) Diagnostic.Kind {
    const result: Diagnostic.Kind = switch (kind) {
        .debug_assigned, .keyword_constant, .target_assign_invalid => .invalid_assignment_target,
        .f_string_debug_nested, .integer_digits_exceeded => .invalid_literal,
        .f_string_unparenthesized_generator => .invalid_expression,
        .keyword_repeated => .duplicate_property,
        .lazy_future_import => .invalid_import,
        .target_delete_invalid => .invalid_delete,
        .type_parameter_bound, .type_parameters_empty => .invalid_type,
        .unsupported => |feature| promoted_feature_kind(feature),
        else => unreachable,
    };

    assert(!result.includes_found());

    return result;
}

fn promoted_feature_kind(feature: Feature) Diagnostic.Kind {
    const result: Diagnostic.Kind = switch (feature) {
        .comprehension_unpacking,
        .starred_subscript,
        .starred_unpacking,
        => .invalid_expression,
        .except_star,
        .match_statement,
        .parenthesized_with_items,
        .type_alias_statement,
        .unparenthesized_except_tuple,
        => .invalid_statement,
        .f_string_syntax, .template_string => .invalid_literal,
        .lazy_import => .invalid_import,
        .pattern_unary_plus => .invalid_operator,
        .relaxed_decorator => .invalid_decorator,
        .starred_annotation,
        .type_parameter_defaults,
        .type_parameters,
        => .invalid_type,
    };

    assert(!result.includes_found());

    return result;
}

fn promoted_reason(kind: CheckKind) MalformedReason {
    const result: MalformedReason = switch (kind) {
        .debug_assigned => .check_debug_assigned,
        .f_string_debug_nested => .check_f_string_debug_nested,
        .f_string_unparenthesized_generator => .check_f_string_unparenthesized_generator,
        .integer_digits_exceeded => .check_integer_digits_exceeded,
        .keyword_constant => .check_keyword_constant,
        .keyword_repeated => .check_keyword_repeated,
        .lazy_future_import => .check_lazy_future_import,
        .target_assign_invalid => .check_target_assign_invalid,
        .target_delete_invalid => .check_target_delete_invalid,
        .type_parameter_bound => |bound| switch (bound) {
            .parameter_specification_bound => .check_parameter_specification_bound,
            .parameter_specification_constraints => .check_parameter_specification_constraints,
            .type_variable_tuple_bound => .check_type_variable_tuple_bound,
            .type_variable_tuple_constraints => .check_type_variable_tuple_constraints,
        },
        .type_parameters_empty => .check_type_parameters_empty,
        .unsupported => |feature| promoted_feature_reason(feature),
        else => unreachable,
    };

    assert(@backingInt(result) >= @backingInt(MalformedReason.check_debug_assigned));

    return result;
}

fn promoted_feature_reason(feature: Feature) MalformedReason {
    const result: MalformedReason = switch (feature) {
        .comprehension_unpacking => .check_unsupported_comprehension_unpacking,
        .except_star => .check_unsupported_except_star,
        .f_string_syntax => .check_unsupported_f_string_syntax,
        .lazy_import => .check_unsupported_lazy_import,
        .match_statement => .check_unsupported_match_statement,
        .parenthesized_with_items => .check_unsupported_parenthesized_with_items,
        .pattern_unary_plus => .check_unsupported_pattern_unary_plus,
        .relaxed_decorator => .check_unsupported_relaxed_decorator,
        .starred_annotation => .check_unsupported_starred_annotation,
        .starred_subscript => .check_unsupported_starred_subscript,
        .starred_unpacking => .check_unsupported_starred_unpacking,
        .template_string => .check_unsupported_template_string,
        .type_alias_statement => .check_unsupported_type_alias_statement,
        .type_parameter_defaults => .check_unsupported_type_parameter_defaults,
        .type_parameters => .check_unsupported_type_parameters,
        .unparenthesized_except_tuple => .check_unsupported_unparenthesized_except_tuple,
    };

    assert(@backingInt(result) >= @backingInt(MalformedReason.check_debug_assigned));

    return result;
}

fn earliest_ast_check(
    slice: []const CheckError,
    source: []const u8,
    version: PythonVersion,
) ?CheckError {
    assert(slice.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    for (slice) |err| {
        if (phase_of(err, source, version) == .ast) return err;
    }

    return null;
}

fn syntax_outranks_check(
    source: []const u8,
    diag: Diagnostic,
    best: CheckError,
    version: PythonVersion,
) bool {
    assert(diag.span.end() <= source.len);
    assert(best.span.end() <= source.len);

    if (version.at_least(.py310)) return is_tokenizer_priority_310(source, diag, best, version);
    if (version == .py39) return is_same_line_tokenizer_39(source, diag, best);
    return false;
}

fn is_tokenizer_priority_310(
    source: []const u8,
    diag: Diagnostic,
    best: CheckError,
    version: PythonVersion,
) bool {
    assert(version.at_least(.py310));
    assert(diag.span.end() <= source.len);
    assert(best.span.end() <= source.len);

    if (diag.kind != .unexpected_token) return false;
    if (diag.expected != null) return false;

    const found = diag.found orelse return false;

    if (is_closer_u16(found)) return diag.span.length == 0;
    if (found != Kind.error_token.to_u16()) return false;
    if (diag.span.offset >= source.len) return false;

    return is_error_token_priority_310(source, diag, best, version);
}

fn is_error_token_priority_310(
    source: []const u8,
    diag: Diagnostic,
    best: CheckError,
    version: PythonVersion,
) bool {
    assert(diag.span.offset < source.len);
    assert(best.span.end() <= source.len);
    assert(version.at_least(.py310));

    const offset = diag.span.offset;
    const byte = source[offset];

    if (diag.span.length == 0) {
        const is_open = byte == '(' or byte == '[' or byte == '{';

        if (is_open) {
            return on_same_statement(source, .{ .first = best.span.offset, .second = offset });
        }
    }

    if (offset > 0) {
        if (source[offset - 1] == '\\') {
            return on_same_statement(source, .{ .first = best.span.offset, .second = offset });
        }
    }

    if (byte >= 0x80) return true;

    if (version.at_least(.py311)) {
        const is_ctrl = byte == 0x7f or
            (byte < 0x20 and byte != '\t' and byte != '\n' and byte != '\r' and byte != 0x0c);
        if (is_ctrl) return true;
    }

    if (diag.span.length == 0) {
        if (starts_string_literal(source, offset)) return true;
    }

    if (is_number_error_offset(source, offset)) return true;

    if (version.at_least(.py314)) {
        if (diag.span.length > 0) {
            const end = diag.span.end();

            if (end < source.len) {
                const quote = source[end] == '\'' or source[end] == '"';
                if (quote) return true;
            }
        }
    }

    return false;
}

fn is_same_line_tokenizer_39(
    source: []const u8,
    diag: Diagnostic,
    best: CheckError,
) bool {
    assert(diag.span.end() <= source.len);
    assert(best.span.end() <= source.len);

    if (!on_same_line(source, .{ .first = best.span.offset, .second = diag.span.offset })) {
        return false;
    }

    const target_eligible = best.kind == .target_delete_invalid or
        (best.kind == .target_assign_invalid and
            line_starts_for_or_with(source, best.span.offset));
    if (!target_eligible) return false;

    const found = diag.found orelse return false;
    if (is_closer_u16(found)) return true;
    return found == Kind.error_token.to_u16();
}

fn is_closer_u16(found: u16) bool {
    assert(Kind.of_u16(found) != null);

    const matched = found == Kind.paren_close.to_u16() or
        found == Kind.bracket_close.to_u16() or
        found == Kind.brace_close.to_u16();

    return matched;
}

fn on_same_statement(source: []const u8, pair: struct { first: u32, second: u32 }) bool {
    assert(pair.first <= source.len);
    assert(pair.second <= source.len);

    const low = @min(pair.first, pair.second);
    const high = @max(pair.first, pair.second);

    return std.mem.findAny(u8, source[low..high], "\n;") == null;
}

fn on_same_line(source: []const u8, pair: struct { first: u32, second: u32 }) bool {
    assert(pair.first <= source.len);
    assert(pair.second <= source.len);

    const low = @min(pair.first, pair.second);
    const high = @max(pair.first, pair.second);

    return std.mem.findScalar(u8, source[low..high], '\n') == null;
}

fn starts_string_literal(source: []const u8, offset: u32) bool {
    assert(offset < source.len);
    assert(source.len <= std.math.maxInt(u32));

    var index = offset;
    const limit = @min(source.len, offset + 2);

    while (index < limit) : (index += 1) {
        const byte = source[index];
        const is_quote = byte == '\'' or byte == '"';
        if (is_quote) return true;

        const is_prefix = switch (std.ascii.toLower(byte)) {
            'b', 'f', 'r', 't', 'u' => true,
            else => false,
        };
        if (!is_prefix) return false;
    }

    if (index >= source.len) return false;
    return source[index] == '\'' or source[index] == '"';
}

fn is_number_error_offset(source: []const u8, offset: u32) bool {
    assert(offset < source.len);
    assert(source.len <= std.math.maxInt(u32));

    const byte = source[offset];
    if (std.ascii.isDigit(byte)) return true;

    const is_dot_digit = byte == '.' and offset + 1 < source.len and
        std.ascii.isDigit(source[offset + 1]);
    if (is_dot_digit) return true;

    const is_exp_sign = (byte == '+' or byte == '-') and offset >= 2 and
        (source[offset - 1] == 'e' or source[offset - 1] == 'E');
    const is_word = std.ascii.isAlphanumeric(byte) or byte == '_' or is_exp_sign;
    if (!is_word) return false;

    var start = if (is_exp_sign) offset - 1 else offset;

    while (start > 0) {
        const previous = source[start - 1];
        const continues = std.ascii.isAlphanumeric(previous) or previous == '_' or previous == '.';
        if (!continues) break;

        start -= 1;
    }

    if (std.ascii.isDigit(source[start])) return true;
    return source[start] == '.' and start + 1 < source.len and
        std.ascii.isDigit(source[start + 1]);
}

fn line_starts_for_or_with(source: []const u8, offset: u32) bool {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var start = offset;

    while (start > 0) {
        if (source[start - 1] == '\n') break;

        start -= 1;
    }

    while (start < offset) : (start += 1) {
        const byte = source[start];
        const is_space = byte == ' ' or byte == '\t' or byte == 0x0c;
        if (!is_space) break;
    }

    const tail = source[start..offset];
    if (std.mem.startsWith(u8, tail, "for ")) return true;
    if (std.mem.startsWith(u8, tail, "with ")) return true;
    if (std.mem.startsWith(u8, tail, "async ")) return true;
    return false;
}

fn earliest_diagnostic(slice: []const Diagnostic) Diagnostic {
    assert(slice.len > 0);

    var best = slice[0];

    for (slice[1..]) |diag| {
        if (diag.span.offset < best.span.offset) best = diag;
    }

    assert(best.span.offset <= slice[0].span.offset);

    return best;
}

fn earliest_parse_check(
    slice: []const CheckError,
    source: []const u8,
    version: PythonVersion,
) ?CheckError {
    assert(slice.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    var best: ?CheckError = null;

    for (slice) |err| {
        if (phase_of(err, source, version) != .parse) continue;

        if (best) |held| {
            if (err.span.offset < held.span.offset) best = err;
        } else {
            best = err;
        }
    }

    if (best) |held| assert(phase_of(held, source, version) == .parse);

    return best;
}

fn is_fatal_diagnostic(diag: Diagnostic) bool {
    assert(diag.span.length <= std.math.maxInt(u32) - diag.span.offset);

    const fatal = switch (diag.kind) {
        .depth_exceeded,
        .encoding_invalid,
        .encoding_undecodable,
        .encoding_unsupported,
        .invalid_utf8_byte,
        .null_byte,
        => true,
        else => false,
    };

    if (fatal) assert(diag.kind != .unexpected_token);

    return fatal;
}

fn retain_phase(
    checks: *ArrayType(CheckError),
    source: []const u8,
    version: PythonVersion,
    keep: Phase,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(checks.count() <= checks.capacity());

    const slice = checks.slice();
    var write: u32 = 0;

    for (slice) |err| {
        if (phase_of(err, source, version) != keep) continue;

        slice[write] = err;
        write += 1;
    }

    checks.truncate(write);
}

pub fn check_nesting(input: *const NestingInput) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.tree.count() > 0);

    const limit: u32 = if (input.version.at_least(.py312))
        block_depth_max
    else
        block_depth_max_pre312;

    var walker: NestWalker = .{
        .ascending = false,
        .current = 0,
        .depth = 0,
        .exceptional = 0,
        .finallies = undefined,
        .finally_depth = 0,
        .in_function = false,
        .input = input,
        .limit = limit,
        .overran = false,
        .scope_depth = 0,
        .scopes = undefined,
    };

    const step_max = (@as(u64, input.tree.count()) * 2 + 1) * (@as(u64, limit) + 2);

    for (0..step_max) |_| {
        if (!walker.step()) break;
    }

    if (walker.current != none) {
        assert(walker.depth == 0);
        assert(walker.scope_depth == 0);
        assert(walker.finally_depth == 0);
        assert(walker.exceptional == 0);
    }

    return walker.overran;
}

fn is_comp_owner(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .dict_comp, .generator_exp, .list_comp, .set_comp => true,
        else => false,
    };

    if (result) assert(kind != .comprehension);

    return result;
}

pub fn constant_int_value(integer: *const KeyInteger) ?i64 {
    assert(integer.digits.len > 0);
    assert(integer.radix >= 2);

    var value: i64 = 0;

    for (integer.digits) |byte| {
        if (byte == '_') continue;

        const digit = std.fmt.charToDigit(byte, integer.radix) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        value = std.math.mul(i64, value, integer.radix) catch |err| switch (err) {
            error.Overflow => return null,
        };
        value = std.math.add(i64, value, digit) catch |err| switch (err) {
            error.Overflow => return null,
        };
    }

    if (integer.negative) {
        return std.math.negate(value) catch |err| switch (err) {
            error.Overflow => null,
        };
    }

    return value;
}

pub fn sequence_index_resolve(raw: i64, length: u32) ?u32 {
    assert(length < std.math.maxInt(u32));

    const bound: i64 = @intCast(length);

    const adjusted = if (raw < 0)
        std.math.add(i64, raw, bound) catch |err| switch (err) {
            error.Overflow => return null,
        }
    else
        raw;

    if (adjusted < 0) return null;
    if (adjusted >= bound) return null;

    assert(adjusted >= 0);

    return @intCast(adjusted);
}

pub fn fold_sequence_repeat(options: *const struct { count: Folded, sequence: Folded }) ?Folded {
    assert(options.sequence.kind.is_sequence());
    assert(options.count.kind == .int or options.count.kind == .bool);

    const limit: u32 = if (options.sequence.kind == .tuple)
        sequence_tuple_max
    else
        sequence_bytes_max;

    const factor = options.count.int_value orelse return null;

    if (factor <= 0) return .{ .kind = options.sequence.kind, .length = 0, .truthy = false };

    const base_length = options.sequence.length orelse return null;
    if (base_length == 0) return .{ .kind = options.sequence.kind, .length = 0, .truthy = false };

    const total = @as(i128, base_length) * factor;
    if (total > limit) return null;

    return .{
        .kind = options.sequence.kind,
        .length = @intCast(total),
        .origin = options.sequence.origin,
        .repeat_unit = options.sequence.repeat_unit,
        .truthy = true,
    };
}

pub fn fold_binary_numeric(numeric: *const FoldBinaryNumeric) ?Folded {
    assert(numeric.operator.is_token());

    if (!numeric.left.kind.is_numeric()) return null;
    if (!numeric.right.kind.is_numeric()) return null;

    const has_complex = numeric.left.kind == .complex or numeric.right.kind == .complex;
    const has_float = numeric.left.kind == .float or numeric.right.kind == .float;
    const wide: FoldedKind = if (has_complex) .complex else if (has_float) .float else .int;

    assert(wide.is_numeric());

    if (numeric.operator == .slash) {
        if (numeric.right.truthy == false) return null;
        return .{ .kind = if (wide == .complex) .complex else .float };
    }

    if (numeric.operator == .star_star) {
        const right_int = numeric.right.kind == .int or numeric.right.kind == .bool;

        if (right_int) {
            const exp = numeric.right.int_value orelse return null;
            if (exp < 0) return null;
            if (exp > 64) return null;
        }

        return .{ .kind = wide };
    }

    if (wide != .int) {
        return switch (numeric.operator) {
            .minus, .plus, .star => .{ .kind = wide },
            .percent, .slash_slash => blk: {
                if (wide == .complex) break :blk null;
                if (numeric.right.truthy == false) break :blk null;
                break :blk .{ .kind = wide };
            },
            else => null,
        };
    }

    return fold_binary_int(numeric);
}

fn fold_binary_int(numeric: *const FoldBinaryNumeric) ?Folded {
    assert(numeric.operator.is_token());
    assert(numeric.left.kind == .int or numeric.left.kind == .bool);

    const left = numeric.left.int_value;
    const right = numeric.right.int_value;

    switch (numeric.operator) {
        .plus, .minus, .star => {
            const value = checked_binary_int(&.{ .left = left, .right = right }, numeric.operator);

            return .{ .int_value = value, .kind = .int, .truthy = int_truthy(value) };
        },
        .percent, .slash_slash => {
            if (numeric.right.truthy == false) return null;

            const value = checked_division_modulo(
                &.{ .left = left, .right = right },
                numeric.operator,
            );

            return .{ .int_value = value, .kind = .int, .truthy = int_truthy(value) };
        },
        .greater_greater, .less_less => return fold_binary_shift(numeric),
        .ampersand, .bar, .caret => {
            const both_bool = numeric.left.kind == .bool and numeric.right.kind == .bool;
            const value = bitwise_int(&.{ .left = left, .right = right }, numeric.operator);

            return .{
                .int_value = value,
                .kind = if (both_bool) .bool else .int,
                .truthy = int_truthy(value),
            };
        },
        else => return null,
    }
}

fn checked_binary_int(pair: *const struct { left: ?i64, right: ?i64 }, operator: Kind) ?i64 {
    assert(operator == .plus or operator == .minus or operator == .star);

    const lhs = pair.left orelse return null;
    const rhs = pair.right orelse return null;

    return switch (operator) {
        .plus => std.math.add(i64, lhs, rhs) catch |err| switch (err) {
            error.Overflow => null,
        },
        .minus => std.math.sub(i64, lhs, rhs) catch |err| switch (err) {
            error.Overflow => null,
        },
        .star => std.math.mul(i64, lhs, rhs) catch |err| switch (err) {
            error.Overflow => null,
        },
        else => unreachable,
    };
}

fn checked_division_modulo(pair: *const struct { left: ?i64, right: ?i64 }, operator: Kind) ?i64 {
    assert(operator == .percent or operator == .slash_slash);

    if (pair.left == null) return null;
    if (pair.right == null) return null;

    const lhs = pair.left.?;
    const rhs = pair.right.?;
    if (rhs == 0) return null;

    const negates_min = lhs == std.math.minInt(i64) and rhs == -1;
    if (negates_min) return null;

    if (operator == .slash_slash) {
        const quotient = @divFloor(lhs, rhs);
        const rest = @as(i128, lhs) - @as(i128, quotient) * rhs;

        assert(@abs(rest) < @abs(rhs));
        assert(@abs(quotient) <= @abs(lhs));

        return quotient;
    }

    const remainder = @mod(lhs, rhs);

    assert(remainder == 0 or (remainder > 0) == (rhs > 0));

    return remainder;
}

fn bitwise_int(pair: *const struct { left: ?i64, right: ?i64 }, operator: Kind) ?i64 {
    assert(operator == .ampersand or operator == .bar or operator == .caret);

    const lhs = pair.left orelse return null;
    const rhs = pair.right orelse return null;

    const result = switch (operator) {
        .ampersand => lhs & rhs,
        .bar => lhs | rhs,
        .caret => lhs ^ rhs,
        else => unreachable,
    };

    assert(operator != .ampersand or (result & ~lhs) == 0);
    assert(operator != .bar or (result & lhs) == lhs);
    assert(operator != .caret or (result ^ rhs) == lhs);

    return result;
}

fn fold_binary_shift(numeric: *const FoldBinaryNumeric) ?Folded {
    assert(numeric.operator == .greater_greater or numeric.operator == .less_less);
    assert(numeric.left.kind == .int or numeric.left.kind == .bool);

    const shift = numeric.right.int_value orelse return null;
    if (shift < 0) return null;
    if (shift > 128) return null;

    const value: ?i64 = if (numeric.left.int_value) |left| blk: {
        if (numeric.operator == .greater_greater) {
            break :blk if (shift >= 63)
                (if (left < 0) -1 else 0)
            else
                left >> @intCast(shift);
        }

        if (shift >= 63) break :blk null;

        break :blk std.math.shlExact(i64, left, @intCast(shift)) catch |err| switch (err) {
            error.Overflow => null,
        };
    } else null;

    return .{ .int_value = value, .kind = .int, .truthy = int_truthy(value) };
}

fn int_truthy(value: ?i64) ?bool {
    const held = value orelse return null;

    return held != 0;
}

pub fn fold_unary_op(operator: Kind, operand: *const Folded) ?Folded {
    assert(operator.is_token());
    if (operand.repeat_unit > 0) assert(operand.kind.is_sequence());

    return switch (operator) {
        .not_keyword => blk: {
            const truthy = if (operand.truthy) |truth| !truth else null;
            const value: ?i64 = if (truthy) |truth| @intFromBool(truth) else null;

            break :blk .{ .int_value = value, .kind = .bool, .truthy = truthy };
        },
        .plus => switch (operand.kind) {
            .bool, .int => .{
                .int_value = operand.int_value,
                .kind = .int,
                .truthy = operand.truthy,
            },
            .float, .complex => .{ .kind = operand.kind, .truthy = operand.truthy },
            else => null,
        },
        .minus => switch (operand.kind) {
            .bool, .int => .{
                .int_value = if (operand.int_value) |integer|
                    std.math.negate(integer) catch |err| switch (err) {
                        error.Overflow => null,
                    }
                else
                    null,
                .kind = .int,
                .truthy = operand.truthy,
            },
            .float, .complex => .{ .kind = operand.kind, .truthy = operand.truthy },
            else => null,
        },
        .tilde => switch (operand.kind) {
            .bool, .int => blk: {
                const inverted = if (operand.int_value) |value| ~value else null;
                const truthy = if (inverted) |value| value != 0 else null;

                break :blk .{ .int_value = inverted, .kind = .int, .truthy = truthy };
            },
            else => null,
        },
        else => null,
    };
}

pub fn fold_binary_op(binary: *const FoldBinaryNumeric, node: u32) ?Folded {
    assert(binary.operator.is_token());
    assert(node < none);

    if (binary.operator == .plus) {
        const same_sequence = binary.left.kind == binary.right.kind and
            binary.left.kind.is_sequence();

        if (same_sequence) {
            const length = checked_add_u32(.{
                .left = binary.left.length,
                .right = binary.right.length,
            });

            const non_empty = (binary.left.truthy orelse true) or
                (binary.right.truthy orelse true);
            const both_tuple_origins = binary.left.kind == .tuple and
                binary.left.origin != none and
                binary.right.origin != none;
            const origin = if (both_tuple_origins) node else none;

            return .{
                .kind = binary.left.kind,
                .length = length,
                .origin = origin,
                .repeat_unit = length orelse 0,
                .truthy = non_empty,
            };
        }
    }

    if (binary.operator == .star) {
        const left_repeat = binary.left.kind.is_sequence() and
            (binary.right.kind == .int or binary.right.kind == .bool);

        if (left_repeat) {
            return fold_sequence_repeat(&.{ .count = binary.right, .sequence = binary.left });
        }

        const right_repeat = binary.right.kind.is_sequence() and
            (binary.left.kind == .int or binary.left.kind == .bool);

        if (right_repeat) {
            return fold_sequence_repeat(&.{ .count = binary.left, .sequence = binary.right });
        }
    }

    return fold_binary_numeric(binary);
}

fn checked_add_u32(pair: struct { left: ?u32, right: ?u32 }) ?u32 {
    if (pair.left == null) return null;
    if (pair.right == null) return null;

    return std.math.add(u32, pair.left.?, pair.right.?) catch |err| switch (err) {
        error.Overflow => null,
    };
}

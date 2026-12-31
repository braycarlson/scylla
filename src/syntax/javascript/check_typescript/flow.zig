const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const TreeType = @import("../../tree.zig").TreeType;
const nodes = @import("../check_ecmascript.zig").nodes;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

pub const Reach = enum(u2) {
    no,
    maybe,
    yes,

    fn joined(first: *const Reach, second: Reach) Reach {
        return if (@backingInt(first.*) >= @backingInt(second)) first.* else second;
    }

    fn limited(first: *const Reach, second: Reach) Reach {
        return if (@backingInt(first.*) <= @backingInt(second)) first.* else second;
    }
};

pub const Reading = enum {
    declared,
    written,
};

pub const Outcome = struct {
    bare: ?u32 = null,
    end: Reach,
    returns: bool = false,
};

const Branches = struct {
    fails: Reach,
    holds: Reach,
};

const Frame = struct {
    cursor: ?u32 = null,
    entry: Reach,
    exit: Reach = .no,
    held: Reach = .no,
    node: u32,
    previous: u32,
    resumed: Reach = .no,
    stage: u8 = 0,
};

const Walk = struct {
    bare: ?u32 = null,
    exhausted: bool = false,
    flow: Reach = .yes,
    reading: Reading,
    returns: bool = false,
    table: *const Table,
    top: u32 = Scratch.offset_none,

    const Exit = enum {
        exit,
        resumed,
    };

    fn visit(walk: *Walk, node: u32) void {
        const tree = walk.table.tree;

        assert(node < tree.count());
        assert(!walk.exhausted);

        switch (tree.kind_at(node)) {
            .break_statement => walk.leave(node, .exit),
            .continue_statement => walk.leave(node, .resumed),
            .do_statement,
            .for_in_statement,
            .for_statement,
            .if_statement,
            .labeled_statement,
            .statement_block,
            .switch_case,
            .switch_default,
            .switch_statement,
            .try_statement,
            .while_statement,
            .with_statement,
            => walk.open(node),
            .expression_statement => {
                const held = tree.child_first_of(node) orelse return;

                if (walk.ends_in_call(held)) walk.flow = walk.flow.limited(.maybe);
            },
            .return_statement => {
                walk.returns = true;

                if (tree.child_first_of(node) == null) walk.bare = walk.bare orelse node;

                walk.flow = .no;
            },
            .throw_statement => walk.flow = .no,
            else => {},
        }
    }

    fn open(walk: *Walk, node: u32) void {
        const scratch = walk.table.context.scratch;

        assert(node < walk.table.tree.count());
        assert(walk.top == Scratch.offset_none or walk.top < scratch.used);

        walk.top = scratch.create(Frame, .{
            .entry = walk.flow,
            .node = node,
            .previous = walk.top,
        }) orelse {
            walk.exhausted = true;

            return;
        };
    }

    fn leave(walk: *Walk, node: u32, exit: Exit) void {
        const scratch = walk.table.context.scratch;
        const tree = walk.table.tree;

        assert(node < tree.count());
        assert(walk.top != Scratch.offset_none);

        const label = tree.child_first_of(node);
        var offset = walk.top;
        var target: ?*Frame = null;

        for (0..tree.count()) |_| {
            if (offset == Scratch.offset_none) break;

            const frame = scratch.at(Frame, offset);

            offset = frame.previous;

            switch (tree.kind_at(frame.node)) {
                .do_statement, .for_in_statement, .for_statement, .while_statement => {
                    if (exit == .resumed) target = frame;

                    if (label == null) {
                        target = frame;

                        break;
                    }
                },
                .labeled_statement => {
                    const name = label orelse continue;
                    const held = tree.child_first_of(frame.node) orelse continue;
                    if (!walk.equals(.{ name, held })) continue;
                    if (exit == .exit) target = frame;

                    break;
                },
                .switch_statement => {
                    if (label != null) continue;
                    if (exit == .resumed) continue;

                    target = frame;

                    break;
                },
                else => {},
            }
        }

        if (target) |frame| {
            switch (exit) {
                .exit => frame.exit = frame.exit.joined(walk.flow),
                .resumed => frame.resumed = frame.resumed.joined(walk.flow),
            }
        }

        walk.flow = .no;
    }

    fn equals(walk: *const Walk, labels: [2]u32) bool {
        const context = walk.table.context;
        const tree = walk.table.tree;

        assert(labels[0] < tree.count());
        assert(labels[1] < tree.count());

        const first = context.node_text(tree, labels[0]);
        const second = context.node_text(tree, labels[1]);

        return std.mem.eql(u8, first, second);
    }

    fn step(walk: *Walk) void {
        const scratch = walk.table.context.scratch;
        const tree = walk.table.tree;

        assert(!walk.exhausted);
        assert(walk.top != Scratch.offset_none);

        const frame = scratch.at(Frame, walk.top);

        const done = switch (tree.kind_at(frame.node)) {
            .do_statement => walk.step_do(frame),
            .for_in_statement, .with_statement => walk.step_body(frame),
            .for_statement, .while_statement => walk.step_loop(frame),
            .if_statement => walk.step_if(frame),
            .labeled_statement => walk.step_body(frame),
            .statement_block, .switch_case, .switch_default => walk.step_block(frame),
            .switch_statement => walk.step_switch(frame),
            .try_statement => walk.step_try(frame),
            else => unreachable,
        };

        if (done) {
            scratch.release(walk.top);
            walk.top = frame.previous;
        }
    }

    fn step_block(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(frame.stage <= 1);
        assert(frame.node < tree.count());

        if (frame.stage == 0) {
            frame.cursor = tree.child_first_of(frame.node);
            frame.stage = 1;
        }

        const child = frame.cursor orelse return true;

        frame.cursor = tree.sibling_next_of(child);
        walk.visit(child);

        return false;
    }

    fn step_body(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(frame.stage <= 1);
        assert(frame.node < tree.count());

        if (frame.stage == 0) {
            const body = scan.child_last(tree, frame.node) orelse return true;

            frame.stage = 1;
            walk.visit(body);

            return false;
        }

        if (tree.kind_at(frame.node) == .for_in_statement) walk.flow = frame.entry;

        walk.flow = walk.flow.joined(frame.exit);

        return true;
    }

    fn step_do(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(tree.kind_at(frame.node) == .do_statement);
        assert(frame.stage <= 1);

        if (frame.stage == 0) {
            const body = tree.child_first_of(frame.node) orelse return true;

            frame.stage = 1;
            walk.visit(body);

            return false;
        }

        walk.flow = walk.flow.joined(frame.resumed);

        const branches = walk.branches_of(scan.child_last(tree, frame.node));

        walk.flow = branches.fails.joined(frame.exit);

        return true;
    }

    fn step_if(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(tree.kind_at(frame.node) == .if_statement);
        assert(frame.stage <= 2);

        switch (frame.stage) {
            0 => {
                const branches = walk.branches_of(tree.child_first_of(frame.node));

                frame.held = branches.fails;
                walk.flow = branches.holds;

                if (scan.child_at(tree, .{ .node = frame.node, .target = 1 })) |then| {
                    walk.visit(then);
                }
            },
            1 => {
                frame.exit = walk.flow;
                walk.flow = frame.held;

                if (scan.child_of_kind(tree, frame.node, .else_clause)) |clause| {
                    if (tree.child_first_of(clause)) |otherwise| walk.visit(otherwise);
                }
            },
            else => {
                walk.flow = walk.flow.joined(frame.exit);

                return true;
            },
        }

        frame.stage += 1;

        return false;
    }

    fn step_loop(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(frame.stage <= 1);
        assert(frame.node < tree.count());

        if (frame.stage == 1) {
            walk.flow = frame.held.joined(frame.exit);

            return true;
        }

        const body = scan.child_last(tree, frame.node) orelse return true;

        const condition = if (tree.kind_at(frame.node) == .for_statement)
            scan.child_at(tree, .{ .node = frame.node, .target = 1 })
        else
            tree.child_first_of(frame.node);

        const branches = walk.branches_of(condition);

        frame.held = branches.fails;
        frame.stage = 1;
        walk.flow = branches.holds;
        walk.visit(body);

        return false;
    }

    fn step_switch(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(tree.kind_at(frame.node) == .switch_statement);
        assert(frame.stage <= 1);

        const body = scan.child_of_kind(tree, frame.node, .switch_body) orelse return true;

        if (frame.stage == 0) {
            frame.cursor = tree.child_first_of(body);
            frame.stage = 1;
            walk.flow = .no;
        }

        if (frame.cursor) |clause| {
            frame.cursor = tree.sibling_next_of(clause);
            walk.flow = walk.flow.joined(frame.entry);
            walk.visit(clause);

            return false;
        }

        walk.flow = walk.flow.joined(frame.exit);

        if (scan.has_child_kind(tree, body, .switch_default)) return true;

        const exhausts = walk.may_exhaust(tree.child_first_of(frame.node).?);
        const skipped = if (exhausts) frame.entry.limited(.maybe) else frame.entry;

        walk.flow = walk.flow.joined(skipped);

        return true;
    }

    fn step_try(walk: *Walk, frame: *Frame) bool {
        const tree = walk.table.tree;

        assert(tree.kind_at(frame.node) == .try_statement);
        assert(frame.stage <= 3);

        switch (frame.stage) {
            0 => if (tree.child_first_of(frame.node)) |block| walk.visit(block),
            1 => {
                frame.held = walk.flow;

                const catches = scan.child_of_kind(tree, frame.node, .catch_clause);

                if (catches) |clause| {
                    walk.flow = frame.entry;

                    if (scan.child_last(tree, clause)) |block| walk.visit(block);
                } else {
                    walk.flow = .no;
                }
            },
            2 => {
                frame.held = frame.held.joined(walk.flow);

                const finally = scan.child_of_kind(tree, frame.node, .finally_clause);

                if (finally) |clause| {
                    walk.flow = frame.entry;

                    if (scan.child_last(tree, clause)) |block| walk.visit(block);
                } else {
                    walk.flow = frame.held;
                }
            },
            else => {
                walk.flow = walk.flow.limited(frame.held);

                return true;
            },
        }

        frame.stage += 1;

        return false;
    }

    fn branches_of(walk: *const Walk, condition: ?u32) Branches {
        const tree = walk.table.tree;
        const flow = walk.flow;

        assert(condition == null or condition.? < tree.count());
        assert(walk.top != Scratch.offset_none);

        const wrapped = condition orelse return .{ .fails = flow, .holds = flow };
        const loops = tree.kind_at(tree.parent_of(wrapped).?) == .for_statement;
        const held = if (loops) wrapped else tree.child_first_of(wrapped) orelse wrapped;
        const direct = walk.atom_branches(held);
        if (tree.kind_at(held) != .binary_expression) return direct;

        const operator = nodes.binary_operator_token(walk.table.context, tree, held) orelse
            return direct;

        const left = tree.child_first_of(held) orelse return direct;
        const right = tree.sibling_next_of(left) orelse return direct;
        const first = walk.atom_branches(left);
        const second = walk.atom_branches(right);

        return switch (walk.table.context.raw[operator]) {
            .ampersand_ampersand => .{
                .fails = first.fails.joined(second.fails.limited(first.holds)),
                .holds = first.holds.limited(second.holds),
            },
            .bar_bar => .{
                .fails = first.fails.limited(second.fails),
                .holds = first.holds.joined(second.holds.limited(first.fails)),
            },
            else => direct,
        };
    }

    fn atom_branches(walk: *const Walk, node: u32) Branches {
        const flow = walk.flow;
        const tree = walk.table.tree;

        assert(node < tree.count());
        assert(walk.top != Scratch.offset_none);

        return switch (tree.kind_at(node)) {
            .binary_expression, .parenthesized_expression, .unary_expression => blk: {
                const held = if (walk.branches_inside(node)) flow.limited(.maybe) else flow;

                break :blk .{ .fails = held, .holds = held };
            },
            .empty_statement, .true => .{ .fails = .no, .holds = flow },
            .false => .{ .fails = flow, .holds = .no },
            else => .{ .fails = flow, .holds = flow },
        };
    }

    fn branches_inside(walk: *const Walk, node: u32) bool {
        const context = walk.table.context;
        const tree = walk.table.tree;

        assert(node < tree.count());
        assert(walk.top != Scratch.offset_none);

        var held = node;

        for (0..tree.count()) |_| {
            switch (tree.kind_at(held)) {
                .binary_expression => {
                    const operator = nodes.binary_operator_token(context, tree, held) orelse
                        return true;

                    return switch (context.raw[operator]) {
                        .ampersand_ampersand, .bar_bar, .question_question => true,
                        else => false,
                    };
                },
                .parenthesized_expression, .unary_expression => {
                    held = tree.child_first_of(held) orelse return true;
                },
                else => return false,
            }
        }

        unreachable;
    }

    fn may_exhaust(walk: *const Walk, value: u32) bool {
        const table = walk.table;
        const tree = table.tree;

        assert(value < tree.count());
        assert(walk.top != Scratch.offset_none);

        if (walk.reading == .written) return false;

        const held = scan.unwrap_parens(tree, value);
        if (tree.kind_at(held) != .identifier_node) return true;

        const found = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = held })) {
            .found => |found| found.symbol,
            .none, .refused, .reserved => return true,
        };

        const declaration = table.declaration_of(.{
            .flags = flag.variable,
            .symbol = found,
        }) orelse return true;

        const annotation = scan.child_of_kind(tree, declaration.node, .type_annotation) orelse
            return true;

        const annotated = tree.child_first_of(annotation) orelse return true;
        if (tree.at(annotated).token_start <= tree.at(declaration.name).token_start) return true;
        if (tree.kind_at(annotated) != .predefined_type) return true;

        const text = table.context.node_text(tree, annotated);

        for ([_][]const u8{ "any", "bigint", "number", "string", "unknown" }) |word| {
            if (std.mem.eql(u8, text, word)) return false;
        }

        return true;
    }

    fn ends_in_call(walk: *const Walk, expression: u32) bool {
        const tree = walk.table.tree;

        assert(expression < tree.count());
        assert(walk.top != Scratch.offset_none);

        switch (tree.kind_at(expression)) {
            .call_expression => {},
            .sequence_expression => return walk.reading == .declared,
            else => return false,
        }

        const callee = tree.child_first_of(expression) orelse return false;
        const held = scan.unwrap_parens(tree, callee);

        switch (tree.kind_at(held)) {
            .arrow_function, .function_expression, .generator_function => return true,
            else => if (walk.reading == .written) return false,
        }

        return switch (tree.kind_at(held)) {
            .identifier_node => walk.may_diverge(held),
            .member_expression, .meta_property, .this => true,
            else => false,
        };
    }

    fn may_diverge(walk: *const Walk, callee: u32) bool {
        const table = walk.table;
        const tree = table.tree;

        assert(callee < tree.count());
        assert(tree.kind_at(callee) == .identifier_node);

        const found = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = callee })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => return true,
        };

        const symbol = table.symbol_at(found);
        if (symbol.flags != flag.function) return true;

        const declaration = table.declaration_at(symbol.first);
        if (declaration.next != symbols.none) return true;

        const annotated = [_]Kind{
            .asserts_annotation,
            .type_annotation,
            .type_predicate_annotation,
        };

        for (annotated) |kind| {
            if (scan.has_child_kind(tree, declaration.node, kind)) return true;
        }

        return false;
    }
};

pub fn body_outcome(table: *const Table, body: u32, reading: Reading) ?Outcome {
    const scratch = table.context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    const tree = table.tree;

    assert(body < tree.count());
    assert(tree.kind_at(body) == .statement_block);

    var walk: Walk = .{ .reading = reading, .table = table };

    walk.visit(body);

    for (0..tree.count() * 8) |_| {
        if (walk.exhausted) return null;
        if (walk.top == Scratch.offset_none) break;

        walk.step();
    }

    assert(walk.top == Scratch.offset_none);
    assert(scratch.used == mark);

    return .{ .bare = walk.bare, .end = walk.flow, .returns = walk.returns };
}

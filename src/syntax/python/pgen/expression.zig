const std = @import("std");
const assert = std.debug.assert;
const cpython = @import("../cpython.zig");
const Checker = @import("checker.zig").Checker;
const TokenKind = cpython.token.TokenKind;
const Tree = @import("tree.zig").Tree;
const call = @import("call.zig");
const parameter = @import("parameter.zig");
const parse_literals = @import("../parse_literals.zig");
const strings = @import("strings.zig");
const target = @import("target.zig");

const format_digits = "Exceeds the limit (4300) for integer string conversion: " ++
    "value has %d digits; use sys.set_int_max_str_digits() to increase the limit " ++
    "- Consider hexadecimal for huge integer literals to avoid decimal conversion limits.";

pub fn children(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    if (is_operand(&checker.tree, index)) {
        checker.tasks.push(.{ .kind = .expression, .node = index });
    }

    checker.tasks.push(.{ .kind = .children, .node = node.next });
}

pub fn clause(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const tree = &checker.tree;

    if (node.rule == .comp_if) {
        checker.tasks.push(.{
            .kind = .expression,
            .node = tree.child(.{ .parent = index, .position = 1 }),
        });

        if (node.count == 3) {
            checker.tasks.push(.{
                .kind = .clauses,
                .node = tree.child(.{ .parent = index, .position = 2 }),
            });
        }

        return;
    }

    const loop = if (node.rule == .comp_for)
        tree.child(.{ .parent = index, .position = 1 })
    else
        index;

    assert(tree.at(loop).rule == .sync_comp_for);

    checker.tasks.push(.{
        .kind = .targets,
        .node = tree.child(.{ .parent = loop, .position = 1 }),
    });

    checker.tasks.push(.{
        .kind = .expression,
        .node = tree.child(.{ .parent = loop, .position = 3 }),
    });

    if (tree.at(loop).count == 5) {
        checker.tasks.push(.{
            .kind = .clauses,
            .node = tree.child(.{ .parent = loop, .position = 4 }),
        });
    }
}

pub fn comprehension(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const element = checker.tree.child(.{ .parent = index, .position = 0 });

    assert(has_clause(&checker.tree, .{ .index = index, .position = 1 }));

    checker.tasks.push(.{ .kind = .expression, .node = element });
    checker.tasks.push(.{ .kind = .element, .node = element });

    checker.tasks.push(.{
        .kind = .clauses,
        .node = checker.tree.child(.{ .parent = index, .position = 1 }),
    });
}

pub fn convert(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    switch (node.rule) {
        .atom => atom(checker, index),
        .comparison => {
            checker.tasks.push(.{
                .kind = .children,
                .node = checker.tree.child(.{ .parent = index, .position = 1 }),
            });

            checker.tasks.push(.{ .kind = .expression, .node = node.first });
        },
        .lambdef, .lambdef_nocond => {
            if (node.count == 4) {
                parameter.start(checker, checker.tree.child(.{ .parent = index, .position = 1 }));
            }

            checker.tasks.push(.{ .kind = .expression, .node = checker.tree.last(index) });
        },
        .namedexpr_test => named(checker, index),
        .token => token(checker, index),
        .trailer => trailer(checker, index),
        else => checker.tasks.push(.{ .kind = .children, .node = node.first }),
    }
}

pub fn element_check(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    if (target.describe(checker, index).form != .starred) return;

    checker.fail(index, .{ .format = "iterable unpacking cannot be used in comprehension" });
}

pub fn has_clause(tree: *const Tree, bounds: struct { index: u32, position: u32 }) bool {
    if (tree.at(bounds.index).count <= bounds.position) return false;

    const rule = tree.at(tree.child(.{ .parent = bounds.index, .position = bounds.position })).rule;

    return rule == .comp_for or rule == .sync_comp_for;
}

pub fn is_operand(tree: *const Tree, index: u32) bool {
    assert(index < tree.count);

    const node = tree.at(index);

    if (node.rule != .token) return node.rule != .comp_op;

    return switch (node.kind) {
        .ellipsis,
        .keyword_false,
        .keyword_none,
        .keyword_true,
        .keyword_yield,
        .name,
        .number,
        .string,
        => true,
        else => false,
    };
}

pub fn named(checker: *Checker, index: u32) void {
    assert(checker.tree.at(index).count == 3);

    checker.tasks.push(.{
        .kind = .expression,
        .node = checker.tree.child(.{ .parent = index, .position = 0 }),
    });

    checker.tasks.push(.{
        .kind = .expression,
        .node = checker.tree.child(.{ .parent = index, .position = 2 }),
    });

    checker.tasks.push(.{ .kind = .named, .node = index });
}

fn atom(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const first = checker.tree.at(node.first);

    if (first.kind == .string) return strings.start(checker, index);

    assert(node.count >= 2);

    const content = checker.tree.child(.{ .parent = index, .position = 1 });
    const held = checker.tree.at(content);
    const is_plain = held.rule != .dictorsetmaker and held.rule != .testlist_comp;

    if (is_plain) return checker.tasks.push(.{ .kind = .children, .node = content });

    if (has_clause(&checker.tree, .{ .index = content, .position = 1 })) {
        return comprehension(checker, content);
    }

    if (held.rule == .dictorsetmaker) {
        const is_unpacking = checker.tree.takes(held.first, .star_star);
        const position: u32 = if (is_unpacking) 2 else 3;

        if (has_clause(&checker.tree, .{ .index = content, .position = position })) {
            if (is_unpacking) {
                return checker.fail(index, .{
                    .format = "dict unpacking cannot be used in dict comprehension",
                });
            }

            checker.tasks.push(.{ .kind = .expression, .node = held.first });

            checker.tasks.push(.{
                .kind = .expression,
                .node = checker.tree.child(.{ .parent = content, .position = 2 }),
            });

            checker.tasks.push(.{
                .kind = .clauses,
                .node = checker.tree.child(.{ .parent = content, .position = 3 }),
            });

            return;
        }
    }

    checker.tasks.push(.{ .kind = .children, .node = held.first });
}

fn token(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    if (node.kind == .string) return strings.start(checker, index);
    if (node.kind != .number) return;

    const text = checker.text_of(index);

    if (!parse_literals.exceeds_decimal_digits(text)) return;

    const separators: u32 = @intCast(std.mem.countScalar(u8, text, '_'));

    checker.fail(index, .{
        .format = format_digits,
        .numbers = .{ @as(u32, @intCast(text.len)) - separators, 0 },
    });
}

fn trailer(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const kind = checker.tree.at(node.first).kind;

    if (kind == .dot) return;

    const content = checker.tree.child(.{ .parent = index, .position = 1 });

    if (kind == .bracket_left) return checker.tasks.push(.{ .kind = .children, .node = content });

    assert(kind == .paren_left);

    if (node.count == 3) call.start(checker, content, false);
}

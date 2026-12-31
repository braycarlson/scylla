const std = @import("std");
const assert = std.debug.assert;
const Collected = rust_lower.Collected;
const Head = rust_path.Head;
const Inference = @import("rust_infer.zig").Inference;
const Kind = @import("../rust.zig").Kind;
const Primitive = rust_name.Primitive;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const rust_destructure = @import("rust_destructure.zig");
const rust_infer = @import("rust_infer.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_path = @import("rust_path.zig");
const rust_predicate = @import("rust_predicate.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const scan = @import("../../text.zig").scan;

pub const Operator = struct {
    first: Kind,
    is_doubled: bool,

    pub fn is_shift(operator: Operator) bool {
        assert(operator.first.is_token());

        return switch (operator.first) {
            .greater, .less => operator.is_doubled,
            else => false,
        };
    }

    fn is_truth(operator: Operator) bool {
        assert(operator.first.is_token());

        return switch (operator.first) {
            .ampersand, .@"or" => operator.is_doubled,
            .greater, .less => !operator.is_doubled,
            .bang_equal, .equal_equal, .greater_equal, .less_equal, .or_or => true,
            else => false,
        };
    }
};

const never_macros = [_][]const u8{ "panic", "todo", "unimplemented", "unreachable" };
const number_macros = [_][]const u8{ "column", "line" };

const text_macros = [_][]const u8{
    "concat",
    "env",
    "file",
    "include_str",
    "module_path",
    "stringify",
};

const unit_macros = [_][]const u8{
    "assert",
    "assert_eq",
    "assert_ne",
    "debug_assert",
    "debug_assert_eq",
    "debug_assert_ne",
    "eprint",
    "eprintln",
    "print",
    "println",
};

pub fn function_walk(inference: *Inference) void {
    const view = inference.view_at(inference.root);

    assert(inference.root > 0);
    assert(inference.storage.scopes.count() == 1);

    const signature = view.child_first_of(.signature) orelse return;
    const body = view.child_first_of(.block) orelse return;

    signature_take(inference, signature);
    body_walk(inference, body.index());
    coerce(inference, body.index(), inference.output);
}

pub fn is_pattern(kind: Kind) bool {
    assert(kind.is_node() or kind.is_token());

    return switch (kind) {
        .expr_const,
        .expr_lit,
        .expr_macro,
        .expr_path,
        .expr_range,
        .pat_ident,
        .pat_or,
        .pat_paren,
        .pat_reference,
        .pat_rest,
        .pat_slice,
        .pat_struct,
        .pat_tuple,
        .pat_tuple_struct,
        .pat_type,
        .pat_wild,
        => true,
        else => false,
    };
}

pub fn macro_name_of(inference: *const Inference, view: RustView) ?[]const u8 {
    assert(view.index() > 0);
    assert(view.kind() == .expr_macro or view.kind() == .stmt_macro);

    const macro = view.child_first_of(.macro) orelse return null;
    const path = macro.child_first_of(.path) orelse return null;
    const segment = path.children_of(.path_segment).last() orelse return null;
    const name = rust_name.name_of(segment, .ident) orelse return null;

    return rust_name.bare_of(name.text(inference.front.source));
}

pub fn operand_last_of(view: RustView) ?RustView {
    assert(view.index() > 0);
    assert(view.index() < view.tree.count());

    var children = view.children();
    var found: ?RustView = null;

    for (0..child_count_max) |_| {
        const child = children.next() orelse return found;
        if (is_expression(child.kind())) found = child;
    }

    return found;
}

pub fn operand_of(view: RustView) ?RustView {
    assert(view.index() > 0);
    assert(view.index() < view.tree.count());

    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        if (is_expression(child.kind())) return child;
    }

    return null;
}

pub fn operator_between(pair: *const struct { left: RustView, right: RustView }) Operator {
    assert(pair.left.index() < pair.right.index());

    const position = pair.left.token_end();

    assert(position < pair.right.token_end());

    return .{
        .first = pair.left.raw[position],
        .is_doubled = position + 1 < pair.right.token_start(),
    };
}

pub fn pattern_child_of(view: RustView) ?RustView {
    assert(view.index() > 0);
    assert(view.index() < view.tree.count());

    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        if (is_pattern(child.kind())) return child;
    }

    return null;
}

pub fn value_after(options: *const struct { target: RustView, view: RustView }) ?RustView {
    assert(options.view.kind() == .local);
    assert(options.target.index() > options.view.index());

    const next = options.view.tree.sibling_next_of(options.target.index()) orelse return null;
    const held = options.view.at(next);

    return if (is_expression(held.kind())) held else null;
}

fn array_constrain(inference: *Inference, view: RustView) void {
    const types = inference.types();
    const element = inference.fresh();

    assert(view.kind() == .expr_array or view.kind() == .expr_repeat);
    assert(view.index() > inference.root);

    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (!is_expression(child.kind())) continue;

        coerce(inference, child.index(), element);

        if (view.kind() == .expr_repeat) break;
    }

    inference.assign(view.index(), types.single(&.{ .kind = .array }, element));
}

fn binary_constrain(inference: *Inference, view: RustView) void {
    assert(view.kind() == .expr_binary);
    assert(view.index() > inference.root);

    const left = operand_of(view) orelse return;
    const right = operand_last_of(view) orelse return;
    if (left.index() == right.index()) return;

    const operator = operator_between(&.{ .left = left, .right = right });

    if (operator.is_truth()) {
        inference.assign(view.index(), primitive(inference, .bool));
        return;
    }

    switch (operator.first) {
        .ampersand_equal,
        .caret_equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .or_equal,
        .percent_equal,
        .plus_equal,
        .slash_equal,
        .star_equal,
        => inference.assign(view.index(), unit(inference)),
        else => inference.demand(.{ .kind = .binary, .node = view.index() }),
    }
}

fn block_type(inference: *Inference, block: RustView) Type {
    assert(block.kind() == .block);
    assert(block.index() > inference.root);

    const last = block.children().last() orelse return unit(inference);
    if (!is_expression(last.kind())) return unit(inference);

    const end = last.token_end();
    const is_tail = end == block.raw.len or block.raw[end] != .semicolon;
    if (is_tail) return inference.held_at(last.index());

    const held = inference.held_at(last.index());
    const is_never = inference.types().at(held).kind == .never;

    return if (is_never) held else unit(inference);
}

fn body_walk(inference: *Inference, body: u32) void {
    const tree = inference.tree;

    assert(body > inference.root);
    assert(body < tree.count());

    var node = body;
    var entering = true;

    for (0..2 * tree.count()) |_| {
        if (entering) {
            entering = false;

            if (is_entered(inference, node)) {
                if (tree.child_first_of(node)) |child| {
                    node = child;
                    entering = true;
                    continue;
                }
            }
        }

        const start = inference.storage.projections.count();
        const view = inference.view_at(node);

        constrain(inference, view);

        _ = rust_unify.settle(inference, start);

        if (node == body) return;

        const above = view.parent() orelse return;

        child_left(inference, &.{ .above = above, .view = view });

        if (tree.sibling_next_of(node)) |sibling| {
            node = sibling;
            entering = true;
        } else {
            node = above.index();
        }
    }
}

fn child_left(
    inference: *Inference,
    options: *const struct { above: RustView, view: RustView },
) void {
    assert(options.above.index() < options.view.index());
    assert(options.view.index() > inference.root);

    const kind = options.view.kind();

    switch (options.above.kind()) {
        .arm => {
            const match = options.above.parent() orelse return;
            const is_last = options.view.tree.sibling_next_of(options.view.index()) == null;
            const is_body = is_last and is_expression(kind);

            if (is_body) {
                coerce(inference, options.view.index(), inference.held_at(match.index()));
                return;
            }

            const pattern = pattern_child_of(options.above) orelse return;
            if (pattern.index() != options.view.index()) return;

            const scrutinee = operand_of(match) orelse return;
            pattern_take(inference, options.view.index(), inference.held_at(scrutinee.index()));
        },
        .expr_call, .expr_method_call => {
            if (!is_expression(kind)) return;

            if (inference.slot_at(options.view.index()).is_head) {
                const is_method = options.above.kind() == .expr_method_call;

                inference.demand(.{
                    .kind = if (is_method) .method else .call,
                    .node = options.above.index(),
                });
            } else if (kind == .expr_closure) {
                return;
            } else {
                inference.demand(.{ .kind = .argument, .node = options.view.index() });
            }
        },
        .expr_closure => {
            if (!is_expression(kind)) return;

            const callable = inference.held_at(options.above.index());
            const term = inference.types().at(callable);
            if (term.kind != .callable) return;

            coerce(
                inference,
                options.view.index(),
                inference.types().part_at(callable, term.count - 1),
            );
        },
        .expr_for_loop => {
            if (!is_expression(kind)) return;

            const pattern = pattern_child_of(options.above) orelse return;
            const held = inference.held_at(options.view.index());
            const start = inference.storage.projections.count();
            const item = inference.project(.each, 0, &.{held});

            _ = rust_unify.settle(inference, start);

            pattern_take(inference, pattern.index(), item);
        },
        else => {},
    }
}

fn closure_open(inference: *Inference, view: RustView) void {
    assert(view.kind() == .expr_closure);
    assert(view.index() > inference.root);

    const types = inference.types();
    var inputs: Collected = .{};
    var patterns: [rust_lower.collected_max]u32 = undefined;
    var output: ?Type = null;
    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        const is_body = view.tree.sibling_next_of(child.index()) == null;
        if (is_body) break;
        if (child.kind() == .attribute) continue;

        const is_input = is_pattern(child.kind()) and inputs.count + 1 < rust_lower.collected_max;

        if (child.kind().is_type()) {
            output = rust_lower.lowered(inference, .{ .node = child.index(), .scope = 0 });
        } else if (is_input) {
            patterns[inputs.count] = child.index();
            inputs.push(inference.fresh());
        } else {
            continue;
        }
    }

    const count = inputs.count;

    inputs.push(output orelse inference.fresh());
    inference.assign(view.index(), types.make(&.{ .kind = .callable }, inputs.slice()));

    for (patterns[0..count], inputs.list[0..count]) |pattern, held| {
        pattern_take(inference, pattern, held);
    }
}

fn coerce(inference: *Inference, node: u32, to: Type) void {
    assert(node > inference.root);
    assert(@backingInt(to) < inference.types().terms.count());

    if (inference.view_at(node).kind() == .expr_closure) {
        inference.assign(node, to);
        return;
    }

    inference.demand(.{ .kind = .coercion, .node = node, .to = to });
}

fn constrain(inference: *Inference, view: RustView) void {
    assert(view.index() > inference.root);

    const node = view.index();
    const kind = view.kind();

    assert(node < inference.tree.count());

    switch (kind) {
        .block => inference.assign(node, block_type(inference, view)),
        .expr_array, .expr_repeat => array_constrain(inference, view),
        .expr_assign => {
            const left = operand_of(view) orelse return;
            const right = operand_last_of(view) orelse return;

            coerce(inference, right.index(), inference.held_at(left.index()));
            inference.assign(node, unit(inference));
        },
        .expr_async, .expr_break, .expr_continue, .expr_return => jump_constrain(inference, view),
        .expr_await => inference.demand(.{ .kind = .awaited, .node = node }),
        .expr_binary => binary_constrain(inference, view),
        .expr_block, .expr_const, .expr_unsafe => {
            const block = view.child_first_of(.block) orelse return;
            inference.assign(node, inference.held_at(block.index()));
        },
        .expr_cast => {
            const spelled = rust_lower.type_child_of(view) orelse return;

            inference.assign(
                node,
                rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 }),
            );
        },
        .expr_field => inference.demand(.{ .kind = .field, .node = node }),
        .expr_for_loop, .expr_while => inference.assign(node, unit(inference)),
        .expr_group, .expr_paren => {
            const inner = operand_of(view) orelse return;
            inference.assign(node, inference.held_at(inner.index()));
        },
        .expr_if => if_constrain(inference, view),
        .expr_index => inference.demand(.{ .kind = .index, .node = node }),
        .expr_let => {
            const pattern = pattern_child_of(view) orelse return;
            const value = view.children().last() orelse return;

            pattern_take(inference, pattern.index(), inference.held_at(value.index()));
            inference.assign(node, primitive(inference, .bool));
        },
        .expr_lit => inference.assign(node, literal_type(inference, view)),
        .expr_macro, .stmt_macro => macro_constrain(inference, view),
        .expr_path => inference.demand(.{ .kind = .path, .node = node }),
        .expr_range => range_constrain(inference, view),
        .expr_raw_addr, .expr_reference => reference_constrain(inference, view),
        .expr_struct => struct_constrain(inference, view),
        .expr_try => inference.demand(.{ .kind = .propagated, .node = node }),
        .expr_try_block, .expr_yield => inference.assign(node, .unknown),
        .expr_tuple => tuple_constrain(inference, view),
        .expr_unary => {
            const is_dereferenced = view.raw[view.token_start()] == .star;

            inference.demand(.{
                .kind = if (is_dereferenced) .dereferenced else .negated,
                .node = node,
            });
        },
        .local => local_constrain(inference, view),
        else => {},
    }
}

fn if_constrain(inference: *Inference, view: RustView) void {
    assert(view.kind() == .expr_if);
    assert(view.index() > inference.root);

    const node = view.index();
    const block = view.child_first_of(.block) orelse return;
    const last = view.children().last() orelse return;

    if (last.index() == block.index()) {
        inference.assign(node, unit(inference));
        return;
    }

    const held = inference.held_at(node);

    coerce(inference, block.index(), held);
    coerce(inference, last.index(), held);
}

fn is_entered(inference: *Inference, node: u32) bool {
    assert(node > inference.root);
    assert(node < inference.tree.count());

    const view = inference.view_at(node);

    switch (view.kind()) {
        .arm, .block, .field_value, .local => return true,
        .expr_async => {
            const inner = inference.fresh();
            inference.assign(node, inference.types().single(&.{ .kind = .future }, inner));
            return true;
        },
        .expr_call, .expr_method_call => {
            if (operand_of(view)) |head| inference.slot_at(head.index()).is_head = true;
            return true;
        },
        .expr_closure => {
            closure_open(inference, view);
            return true;
        },
        .expr_infer, .expr_lit, .expr_path => return false,
        .expr_macro, .stmt_macro => {
            const given = operand_of(view) orelse return false;
            const count = rust_lower.subtree_end(inference, given.index()) - given.index();

            inference.work +|= count * rust_infer.work_per_node;

            return true;
        },
        else => |kind| return is_expression(kind),
    }
}

fn is_expression(kind: Kind) bool {
    assert(kind.is_node() or kind.is_token());

    return switch (kind) {
        .expr_array,
        .expr_assign,
        .expr_async,
        .expr_await,
        .expr_binary,
        .expr_block,
        .expr_break,
        .expr_call,
        .expr_cast,
        .expr_closure,
        .expr_const,
        .expr_continue,
        .expr_field,
        .expr_for_loop,
        .expr_group,
        .expr_if,
        .expr_index,
        .expr_infer,
        .expr_let,
        .expr_lit,
        .expr_loop,
        .expr_macro,
        .expr_match,
        .expr_method_call,
        .expr_paren,
        .expr_path,
        .expr_range,
        .expr_raw_addr,
        .expr_reference,
        .expr_repeat,
        .expr_return,
        .expr_struct,
        .expr_try,
        .expr_try_block,
        .expr_tuple,
        .expr_unary,
        .expr_unsafe,
        .expr_while,
        .expr_yield,
        .stmt_macro,
        => true,
        else => false,
    };
}

fn is_propagating(inference: *const Inference, view: RustView) bool {
    assert(view.index() > inference.root);

    const name = macro_name_of(inference, view) orelse return false;
    const is_named = scan.word_in(&.{ "ready", "try" }, name);

    assert(name.len > 0);

    return is_named and operand_of(view) != null;
}

fn itself_of(inference: *Inference) Type {
    const above = rust_member.block_around(inference, inference.root) orelse return .unknown;

    assert(above.index() < inference.root);
    assert(inference.storage.scopes.count() == 1);

    if (above.kind() == .item_trait) {
        return inference.types().make(&.{ .datum = above.index(), .kind = .parameter }, &.{});
    }

    const spelled = rust_lower.type_child_of(above) orelse return .unknown;

    return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 });
}

fn jump_constrain(inference: *Inference, view: RustView) void {
    assert(view.index() > inference.root);

    const types = inference.types();
    const kind = view.kind();

    if (kind == .expr_async) {
        const block = view.child_first_of(.block) orelse return;
        const held = inference.held_at(view.index());
        if (types.at(held).kind != .future) return;
        return coerce(inference, block.index(), types.part_at(held, 0));
    }

    inference.assign(view.index(), types.make(&.{ .kind = .never }, &.{}));

    const value = operand_of(view) orelse return;

    switch (kind) {
        .expr_break => {
            const target = loop_around(inference, view) orelse return;
            coerce(inference, value.index(), inference.held_at(target));
        },
        .expr_return => coerce(inference, value.index(), returned_of(inference, view)),
        else => {},
    }
}

fn literal_type(inference: *Inference, view: RustView) Type {
    assert(view.kind() == .expr_lit);

    const types = inference.types();
    const text = view.text(inference.front.source);

    if (text.len == 0) return .unknown;

    const held = view.child_first() orelse return .unknown;

    switch (held.kind()) {
        .lit_bool => return primitive(inference, .bool),
        .lit_byte => return primitive(inference, .u8),
        .lit_byte_str => {
            const bytes = types.single(&.{ .kind = .array }, primitive(inference, .u8));
            return types.single(&.{ .kind = .reference }, bytes);
        },
        .lit_char => return primitive(inference, .char),
        .lit_float, .lit_int => {
            if (suffix_of(text)) |suffix| return primitive(inference, suffix);

            const is_whole = held.kind() == .lit_int;
            return types.make(&.{ .kind = if (is_whole) .integer else .float }, &.{});
        },
        .lit_str => {
            return types.single(&.{ .kind = .reference }, primitive(inference, .str));
        },
        else => return .unknown,
    }
}

fn local_constrain(inference: *Inference, view: RustView) void {
    assert(view.kind() == .local);
    assert(view.index() > inference.root);

    const target = pattern_child_of(view) orelse return;
    const value = value_after(&.{ .target = target, .view = view });

    if (target.kind() == .pat_type) {
        const spelled = rust_lower.type_last_of(target) orelse return;
        const pattern = pattern_child_of(target) orelse return;
        const held = rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 });

        if (value) |given| coerce(inference, given.index(), held);
        return pattern_take(inference, pattern.index(), held);
    }

    const held = if (value) |given| inference.held_at(given.index()) else inference.fresh();

    pattern_take(inference, target.index(), held);
}

fn loop_around(inference: *const Inference, jump: RustView) ?u32 {
    assert(jump.kind() == .expr_break);
    assert(jump.index() > inference.root);

    const label = rust_name.name_of(jump, .lifetime);
    var current = jump;

    for (0..frame_depth_max) |_| {
        current = current.parent() orelse return null;

        switch (current.kind()) {
            .expr_async, .expr_closure, .item_fn, .impl_item_fn, .trait_item_fn => return null,
            .expr_block, .expr_for_loop, .expr_loop, .expr_while => {},
            else => continue,
        }

        const wanted = label orelse {
            if (current.kind() == .expr_block) continue;
            return if (current.kind() == .expr_loop) current.index() else null;
        };

        const held = current.child_first_of(.label) orelse continue;
        const name = rust_name.name_of(held, .lifetime) orelse continue;
        const source = inference.front.source;
        if (std.mem.eql(u8, name.text(source), wanted.text(source))) return current.index();
    }

    return null;
}

fn macro_constrain(inference: *Inference, view: RustView) void {
    assert(view.index() > inference.root);
    assert(view.kind() == .expr_macro or view.kind() == .stmt_macro);

    const node = view.index();

    if (is_propagating(inference, view)) {
        inference.demand(.{ .kind = .propagated, .node = node });
    } else {
        inference.assign(node, macro_type(inference, view));
    }
}

fn macro_type(inference: *Inference, view: RustView) Type {
    const types = inference.types();

    assert(view.index() > inference.root);

    const text = macro_name_of(inference, view) orelse return .unknown;

    if (operand_of(view)) |given| {
        const held = inference.held_at(given.index());

        if (std.mem.eql(u8, text, "addr_of")) return types.single(&.{ .kind = .pointer }, held);
        if (std.mem.eql(u8, text, "dbg")) return held;

        if (std.mem.eql(u8, text, "addr_of_mut")) {
            return types.single(&.{ .datum = 1, .kind = .pointer }, held);
        }

        if (std.mem.eql(u8, text, "pin")) {
            const inner = types.single(&.{ .datum = 1, .kind = .reference }, held);
            return rust_lower.family_make(inference, "Pin", &.{inner});
        }

        if (std.mem.eql(u8, text, "vec")) {
            const is_array = types.at(held).kind == .array;
            const item = if (is_array) types.part_at(held, 0) else inference.fresh();

            return rust_lower.family_make(inference, "Vec", &.{item});
        }
    }

    if (std.mem.eql(u8, text, "format")) return rust_lower.family_make(inference, "String", &.{});
    if (std.mem.eql(u8, text, "vec")) return rust_lower.family_make(inference, "Vec", &.{});
    if (scan.word_in(&.{ "cfg", "matches" }, text)) return primitive(inference, .bool);
    if (scan.word_in(&never_macros, text)) return types.make(&.{ .kind = .never }, &.{});
    if (scan.word_in(&number_macros, text)) return primitive(inference, .u32);

    if (scan.word_in(&text_macros, text)) {
        return types.single(&.{ .kind = .reference }, primitive(inference, .str));
    }

    return if (scan.word_in(&unit_macros, text)) unit(inference) else .unknown;
}

fn pattern_take(inference: *Inference, node: u32, held: Type) void {
    assert(node > inference.root);
    assert(@backingInt(held) < inference.types().terms.count());

    inference.demand(.{ .from = held, .kind = .pattern, .node = node });
}

fn primitive(inference: *Inference, held: Primitive) Type {
    assert(@backingInt(held) <= @backingInt(Primitive.usize));
    assert(inference.root > 0);

    return inference.types().make(&.{ .datum = @backingInt(held), .kind = .primitive }, &.{});
}

fn range_constrain(inference: *Inference, view: RustView) void {
    assert(view.kind() == .expr_range);
    assert(view.index() > inference.root);

    const first = operand_of(view);
    const last = operand_last_of(view);
    const is_leading = first != null and first.?.token_start() == view.token_start();
    const start = if (is_leading) first.?.token_end() else view.token_start();

    const name = range_name_of(.{
        .is_inclusive = view.raw[start] == .dot_dot_equal,
        .is_leading = is_leading,
        .is_trailing = last != null and last.?.token_end() == view.token_end(),
    });

    const item = inference.fresh();

    if (first) |held| coerce(inference, held.index(), item);

    if (last) |held| {
        if (held.index() != first.?.index()) coerce(inference, held.index(), item);
    }

    inference.assign(view.index(), rust_lower.family_make(inference, name, &.{item}));
}

fn range_name_of(
    shape: struct { is_inclusive: bool, is_leading: bool, is_trailing: bool },
) []const u8 {
    if (!shape.is_trailing) return if (shape.is_leading) "RangeFrom" else "RangeFull";
    if (shape.is_leading) return if (shape.is_inclusive) "RangeInclusive" else "Range";
    return if (shape.is_inclusive) "RangeToInclusive" else "RangeTo";
}

fn reference_constrain(inference: *Inference, view: RustView) void {
    assert(view.index() > inference.root);

    const inner = operand_of(view) orelse return;
    var is_exclusive = false;

    for (view.raw[view.token_start()..inner.token_start()]) |kind| {
        if (kind == .mut_keyword) is_exclusive = true;
    }

    const is_raw = view.kind() == .expr_raw_addr;

    const term: rust_type.Term = .{
        .datum = @intFromBool(is_exclusive),
        .kind = if (is_raw) .pointer else .reference,
    };

    const held = inference.held_at(inner.index());

    inference.assign(view.index(), inference.types().single(&term, held));
}

fn returned_of(inference: *Inference, jump: RustView) Type {
    const types = inference.types();

    assert(jump.kind() == .expr_return);
    assert(jump.index() > inference.root);

    var current = jump;

    for (0..frame_depth_max) |_| {
        current = current.parent() orelse return .unknown;

        switch (current.kind()) {
            .expr_async => {
                const held = inference.held_at(current.index());
                return if (types.at(held).kind == .future) types.part_at(held, 0) else .unknown;
            },
            .expr_closure => {
                const held = inference.held_at(current.index());
                const term = types.at(held);
                if (term.kind != .callable) return .unknown;
                return types.part_at(held, term.count - 1);
            },
            .impl_item_fn, .item_fn, .trait_item_fn => return inference.output,
            else => {},
        }
    }

    return .unknown;
}

fn signature_take(inference: *Inference, signature: RustView) void {
    assert(inference.root > 0);
    assert(signature.kind() == .signature);

    inference.storage.scopes.slice()[0].itself = itself_of(inference);

    rust_predicate.environment_open(inference);

    var children = signature.children();
    var output: ?RustView = null;

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;

        switch (child.kind()) {
            .pat_type => {
                const pattern = pattern_child_of(child) orelse continue;
                const spelled = rust_lower.type_last_of(child) orelse continue;

                const held = rust_lower.lowered(inference, .{
                    .node = spelled.index(),
                    .scope = 0,
                });

                pattern_take(inference, pattern.index(), held);
            },
            .receiver => {
                const spelled = rust_lower.type_last_of(child) orelse continue;

                inference.assign(
                    child.index(),
                    rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 }),
                );
            },
            else => |kind| if (kind.is_type()) {
                output = child;
            },
        }
    }

    inference.output = if (output) |spelled|
        rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 })
    else
        unit(inference);

    _ = rust_unify.settle(inference, 0);
}

fn struct_constrain(inference: *Inference, view: RustView) void {
    assert(view.kind() == .expr_struct);
    assert(view.index() > inference.root);

    const node = view.index();
    const path = view.child_first_of(.path) orelse return;

    const head = switch (rust_path.head_of(inference, path, .type)) {
        .declared => |held| held,
        .constructor, .unknown => {
            return inference.assign(node, rust_path.outside_type_of(inference, path));
        },
    };

    const built = rust_path.built_of(inference, &head);
    if (built == .unknown) return;

    inference.assign(node, built);

    const scope = rust_destructure.scope_of(inference, built);
    var fields = view.children_of(.field_value);

    for (0..child_count_max) |_| {
        const field = fields.next() orelse return;
        const value = operand_last_of(field) orelse continue;
        const word = rust_name.name_of(field, .ident);
        const name = word orelse rust_name.name_of(field, .index) orelse value;
        const text = name.text(inference.front.source);
        if (text.len == 0) continue;

        const held = rust_destructure.field_type_of(inference, text, .{
            .holder = head.holder,
            .scope = scope,
        }) orelse
            continue;

        coerce(inference, value.index(), held);
    }
}

fn suffix_of(text: []const u8) ?Primitive {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const is_hexadecimal = std.mem.startsWith(u8, text, "0x");

    for (0..text.len) |index| {
        const start = text.len - 1 - index;
        const byte = text[start];
        if (std.ascii.isDigit(byte)) continue;
        if (index > 4) return null;
        if (start == 0) return null;

        const suffix = Primitive.of(text[start..]) orelse {
            if (std.mem.endsWith(u8, text, "size")) continue;
            return null;
        };

        const is_misread = is_hexadecimal and suffix.is_float();

        return if (is_misread) null else suffix;
    }

    return null;
}

fn tuple_constrain(inference: *Inference, view: RustView) void {
    assert(view.kind() == .expr_tuple);
    assert(view.index() > inference.root);

    var parts: Collected = .{};
    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (is_expression(child.kind())) parts.push(inference.held_at(child.index()));
    }

    inference.assign(view.index(), inference.types().make(&.{ .kind = .tuple }, parts.slice()));
}

fn unit(inference: *Inference) Type {
    assert(inference.root > 0);
    assert(inference.types().terms.count() > 0);

    return inference.types().make(&.{ .kind = .tuple }, &.{});
}

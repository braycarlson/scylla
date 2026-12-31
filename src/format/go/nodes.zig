const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../../syntax.zig").go.Kind;
const Token = @import("../../syntax.zig").Token;
const Tree = @import("../../syntax.zig").tree.TreeType(Kind);

pub const Nodes = struct {
    kinds: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    pub fn after(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        return nodes.token_next(nodes.token_last(node));
    }

    pub fn assignment_of(nodes: *const Nodes, node: u32) Assignment {
        assert(nodes.kind_of(node) == .assign_stmt);

        const first = nodes.child_first(node);
        const operator = nodes.list_end(first);
        const left = nodes.elements(first, operator).?;
        const right = nodes.elements(nodes.sibling(left.last), nodes.token_count()).?;

        return .{ .left = left, .operator = operator, .right = right };
    }

    pub fn call_of(nodes: *const Nodes, node: u32) Call {
        assert(nodes.kind_of(node) == .call_expr);

        const function = nodes.child_first(node);
        const arguments = nodes.elements(nodes.sibling(function), nodes.token_count());
        const close = nodes.token_last(node);
        var ellipsis: ?u32 = null;

        if (arguments) |held| {
            const next = nodes.after(held.last);

            if (nodes.kinds[next] == .dot_dot_dot) ellipsis = next;
        }

        return .{
            .arguments = arguments,
            .close = close,
            .ellipsis = ellipsis,
            .function = function,
            .open = nodes.after(function),
        };
    }

    pub fn child_first(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        const child = nodes.tree.child_first_of(node).?;

        assert(child > node);

        return child;
    }

    pub fn clause_of(nodes: *const Nodes, node: u32) Clause {
        assert(node < nodes.tree.count());

        const colon = nodes.clause_colon(node);
        const child = nodes.tree.child_first_of(node);
        const cases = nodes.elements(child, colon);
        const next = if (cases) |held| nodes.sibling(held.last) else child;

        return .{
            .body = nodes.elements(next, nodes.token_count()),
            .cases = cases,
            .colon = colon,
        };
    }

    fn clause_colon(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        const start = nodes.token_first(node);
        const next = nodes.token_next(start);
        if (nodes.kinds[start] == .default_keyword) return next;

        const child = nodes.child_first(node);
        if (nodes.kind_of(node) == .comm_clause) return nodes.after(child);
        return nodes.list_end(child);
    }

    pub fn combines_with_name(nodes: *const Nodes, node: u32) bool {
        assert(node < nodes.tree.count());

        var current = node;

        for (0..nodes.tree.count()) |_| {
            switch (nodes.kind_of(current)) {
                .binary_expr => {
                    const left = nodes.child_first(current);
                    if (nodes.holds_type_element(nodes.sibling(left).?)) return false;

                    current = left;
                },
                .paren_expr, .star_expr => {
                    return !nodes.holds_type_element(nodes.child_first(current));
                },
                else => return false,
            }
        }

        unreachable;
    }

    pub fn elements(nodes: *const Nodes, first: ?u32, limit: u32) ?Elements {
        assert(limit <= nodes.token_count());

        if (first) |node| assert(node < nodes.tree.count());

        const start = first orelse return null;
        if (nodes.token_first(start) >= limit) return null;

        var count: u32 = 1;
        var last = start;

        for (0..nodes.tree.count()) |_| {
            const next = nodes.sibling(last) orelse break;
            if (nodes.token_first(next) >= limit) break;

            count += 1;
            last = next;
        }

        assert(last >= start);

        return .{ .count = count, .first = start, .last = last };
    }

    pub fn field_of(nodes: *const Nodes, node: u32) Field {
        assert(nodes.kind_of(node) == .field);

        const all = nodes.elements(nodes.child_first(node), nodes.token_count()).?;
        const is_tagged = all.count > 1 and nodes.kind_of(all.last) == .basic_lit;
        const values = all.count - @intFromBool(is_tagged);

        assert(values > 0);

        var last = all.first;
        var name: ?u32 = null;

        for (1..values) |_| {
            name = last;
            last = nodes.sibling(last).?;
        }

        const names: ?Elements = if (name) |held| .{
            .count = values - 1,
            .first = all.first,
            .last = held,
        } else null;

        return .{ .names = names, .tag = if (is_tagged) all.last else null, .type = last };
    }

    pub fn field_count(nodes: *const Nodes, list: u32) u32 {
        assert(nodes.kind_of(list) == .field_list);

        var child = nodes.tree.child_first_of(list);
        var count: u32 = 0;

        for (0..nodes.tree.count()) |_| {
            const node = child orelse break;
            const names = nodes.field_of(node).names;

            count += if (names) |held| held.count else 1;
            child = nodes.sibling(node);
        }

        assert(count < nodes.tree.count());

        return count;
    }

    pub fn header_of(nodes: *const Nodes, node: u32) Header {
        assert(node < nodes.tree.count());

        var token = nodes.token_next(nodes.token_first(node));
        var child = nodes.child_first(node);
        var part: ?u32 = null;
        var header: Header = .{ .block = child, .condition = null, .initial = null, .post = null };

        for (0..header_part_count_max) |index| {
            part = null;

            const is_block = nodes.kind_of(child) == .block_stmt;
            const is_last = is_block and nodes.token_first(child) == token;
            const is_missing = is_last or is_semicolon(nodes.kinds[token]);

            if (!is_missing) {
                part = child;
                token = nodes.after(child);
                child = nodes.sibling(child).?;
            }

            header.block = child;

            const is_ended = !is_semicolon(nodes.kinds[token]);

            switch (index) {
                0 => if (is_ended) {
                    header.condition = part;
                } else {
                    header.initial = part;
                },
                1 => header.condition = part,
                else => header.post = part,
            }

            if (is_ended) break;

            token = nodes.token_next(token);
        }

        assert(nodes.kind_of(header.block) == .block_stmt);

        return header;
    }

    pub fn header_stripped(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        var current = node;

        for (0..nodes.tree.count()) |_| {
            if (nodes.kind_of(current) != .paren_expr) return current;

            const inner = nodes.child_first(current);

            if (nodes.kind_of(inner) != .paren_expr) {
                return if (nodes.holds_named_composite(inner)) current else inner;
            }

            current = inner;
        }

        unreachable;
    }

    fn holds_named_composite(nodes: *const Nodes, node: u32) bool {
        assert(node < nodes.tree.count());

        const last = nodes.tree.descendant_last_of(node);
        var current = node;

        for (node..last + 1) |_| {
            if (current > last) return false;

            switch (nodes.kind_of(current)) {
                .composite_lit => {
                    const child = nodes.composite_type(current);

                    if (child) |held| {
                        if (nodes.is_type_name(held)) return true;
                    }

                    current = nodes.tree.descendant_last_of(current) + 1;
                },
                .paren_expr => current = nodes.tree.descendant_last_of(current) + 1,
                else => current += 1,
            }
        }

        return false;
    }

    fn holds_type_element(nodes: *const Nodes, node: u32) bool {
        assert(node < nodes.tree.count());

        const last = nodes.tree.descendant_last_of(node);
        var current = node;

        for (node..last + 1) |_| {
            if (current > last) return false;

            switch (nodes.kind_of(current)) {
                .array_type,
                .chan_type,
                .func_type,
                .interface_type,
                .map_type,
                .struct_type,
                => return true,
                .binary_expr, .paren_expr => current += 1,
                else => {
                    const is_tilde = nodes.kinds[nodes.token_first(current)] == .tilde;
                    const is_unary = nodes.kind_of(current) == .unary_expr;
                    const is_element = is_tilde and is_unary;

                    if (is_element) return true;

                    current = nodes.tree.descendant_last_of(current) + 1;
                },
            }
        }

        return false;
    }

    pub fn composite_type(nodes: *const Nodes, node: u32) ?u32 {
        assert(nodes.kind_of(node) == .composite_lit);

        if (nodes.kinds[nodes.token_first(node)] == .brace_open) return null;
        return nodes.child_first(node);
    }

    pub fn is_alias(nodes: *const Nodes, typed: u32) bool {
        assert(typed > 0);

        var token = nodes.token_first(typed);

        for (0..nodes.tokens.len) |_| {
            token -= 1;

            if (nodes.kinds[token] != .comment) break;
        }

        return nodes.kinds[token] == .equal;
    }

    fn is_type_name(nodes: *const Nodes, node: u32) bool {
        assert(node < nodes.tree.count());

        var current = node;

        for (0..nodes.tree.count()) |_| {
            const kind = nodes.kind_of(current);
            if (kind != .selector_expr) return kind == .ident;

            current = nodes.child_first(current);
        }

        unreachable;
    }

    pub fn kind_of(nodes: *const Nodes, node: u32) Kind {
        assert(node < nodes.tree.count());

        return nodes.tree.kind_at(node);
    }

    pub fn label_count(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        var count: u32 = 0;
        var current = node;

        for (0..nodes.tree.count()) |_| {
            if (nodes.kind_of(current) != .labeled_stmt) return count;

            count += 1;
            current = nodes.sibling(nodes.child_first(current)) orelse return count;
        }

        unreachable;
    }

    fn list_end(nodes: *const Nodes, first: u32) u32 {
        assert(first < nodes.tree.count());

        var node = first;

        for (0..nodes.tree.count()) |_| {
            const next = nodes.after(node);
            if (nodes.kinds[next] != .comma) return next;

            node = nodes.sibling(node).?;
        }

        unreachable;
    }

    pub fn offset_end(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        return nodes.tokens[nodes.token_last(node)].end();
    }

    pub fn offset_of(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        return nodes.tokens[nodes.token_first(node)].offset;
    }

    pub fn operator_of(nodes: *const Nodes, node: u32) u32 {
        assert(nodes.kind_of(node) == .binary_expr);

        return nodes.after(nodes.child_first(node));
    }

    pub fn operators_of(nodes: *const Nodes, node: u32, held: []const Operators) Operators {
        assert(nodes.kind_of(node) == .binary_expr);
        assert(held.len == nodes.tree.count());

        const left = nodes.child_first(node);
        const right = nodes.sibling(left).?;
        const operator = nodes.kinds[nodes.operator_of(node)];
        const precedence = precedence_of(operator);

        var operators: Operators = .{
            .is_product_held = precedence == 5,
            .is_sum_held = precedence == 4,
            .problem = nodes.problem_of(operator, right),
        };

        if (nodes.precedence_at(left) >= precedence) operators.merge(held[left]);
        if (nodes.precedence_at(right) > precedence) operators.merge(held[right]);
        return operators;
    }

    pub fn precedence_at(nodes: *const Nodes, node: u32) u8 {
        assert(node < nodes.tree.count());

        if (nodes.kind_of(node) != .binary_expr) return 0;
        return precedence_of(nodes.kinds[nodes.operator_of(node)]);
    }

    fn problem_of(nodes: *const Nodes, operator: Kind, right: u32) u6 {
        assert(operator.is_token());
        assert(right < nodes.tree.count());

        const next = nodes.kinds[nodes.token_first(right)];
        const is_joined = next == .ampersand or next == .caret;

        const problem: u6 = switch (nodes.kind_of(right)) {
            .star_expr => if (operator == .slash) problem_max else 0,
            .unary_expr => switch (operator) {
                .ampersand => if (is_joined) problem_max else 0,
                .minus, .plus => if (next == operator) problem_max - 1 else 0,
                else => 0,
            },
            else => 0,
        };

        assert(problem <= problem_max);

        return problem;
    }

    pub fn range_of(nodes: *const Nodes, node: u32) Range {
        assert(nodes.kind_of(node) == .range_stmt);

        const first = nodes.child_first(node);
        const start = nodes.token_next(nodes.token_first(node));

        if (nodes.kinds[start] == .range_keyword) {
            return .{ .expression = first, .key = null, .operator = 0, .value = null };
        }

        const next = nodes.sibling(first).?;
        const operator = nodes.after(first);

        if (nodes.kinds[operator] != .comma) {
            return .{ .expression = next, .key = first, .operator = operator, .value = null };
        }

        return .{
            .expression = nodes.sibling(next).?,
            .key = first,
            .operator = nodes.after(next),
            .value = next,
        };
    }

    pub fn sibling(nodes: *const Nodes, node: u32) ?u32 {
        assert(node < nodes.tree.count());

        return nodes.tree.sibling_next_of(node);
    }

    pub fn signature_of(nodes: *const Nodes, node: u32) Signature {
        assert(nodes.kind_of(node) == .func_type);

        var child: ?u32 = nodes.child_first(node);
        var signature: Signature = .{
            .name = null,
            .parameters = node,
            .receiver = null,
            .results = null,
            .types = null,
        };

        const parent = nodes.tree.parent_of(node);
        const is_declared = parent != null and nodes.kind_of(parent.?) == .func_decl;

        if (is_declared) {
            if (nodes.kind_of(child.?) == .field_list) {
                signature.receiver = child;
                child = nodes.sibling(child.?);
            }

            signature.name = child;
            child = nodes.sibling(child.?);
        }

        if (nodes.kinds[nodes.token_first(child.?)] == .bracket_open) {
            signature.types = child;
            child = nodes.sibling(child.?);
        }

        signature.parameters = child.?;
        signature.results = nodes.sibling(child.?);

        assert(nodes.kind_of(signature.parameters) == .field_list);

        return signature;
    }

    pub fn slice_of(nodes: *const Nodes, node: u32) Slice {
        assert(nodes.kind_of(node) == .slice_expr);

        const operand = nodes.child_first(node);
        const open = nodes.after(operand);
        var child = nodes.sibling(operand);
        var slice: Slice = .{ .count = 0, .indices = @splat(null), .open = open };
        var token = nodes.token_next(open);

        for (&slice.indices) |*index| {
            const is_absent = nodes.kinds[token] == .colon or nodes.kinds[token] == .bracket_close;

            if (!is_absent) {
                index.* = child;
                token = nodes.after(child.?);
                child = nodes.sibling(child.?);
            }

            slice.count += 1;

            if (nodes.kinds[token] != .colon) break;

            token = nodes.token_next(token);
        }

        assert(slice.count > 1);
        assert(nodes.kinds[token] == .bracket_close);

        return slice;
    }

    pub fn specification_of(nodes: *const Nodes, node: u32) Specification {
        assert(nodes.kind_of(node) == .value_spec);

        const first = nodes.child_first(node);
        const end = nodes.list_end(first);
        const names = nodes.elements(first, end).?;
        var specification: Specification = .{ .names = names, .type = null, .values = null };
        var next = nodes.sibling(names.last) orelse return specification;

        if (nodes.kinds[end] != .equal) {
            specification.type = next;
            next = nodes.sibling(next) orelse return specification;
        }

        specification.values = nodes.elements(next, nodes.token_count());

        return specification;
    }

    pub fn stripped(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        var current = node;

        for (0..nodes.tree.count()) |_| {
            if (nodes.kind_of(current) != .paren_expr) return current;

            current = nodes.child_first(current);
        }

        unreachable;
    }

    pub fn text_at(nodes: *const Nodes, token: u32) []const u8 {
        assert(token < nodes.token_count());

        return nodes.tokens[token].text(nodes.source);
    }

    pub fn token_count(nodes: *const Nodes) u32 {
        assert(nodes.kinds.len == nodes.tokens.len);

        return @intCast(nodes.tokens.len);
    }

    pub fn token_first(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        const token = nodes.tree.at(node).token_start;

        assert(nodes.kinds[token] != .comment);
        assert(nodes.kinds[token] != .newline);

        return token;
    }

    pub fn token_last(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        const at = nodes.tree.at(node);
        var token = at.token_end;

        for (at.token_start..at.token_end) |_| {
            token -= 1;

            const is_filler = nodes.kinds[token] == .comment or nodes.kinds[token] == .newline;

            if (!is_filler) break;
        }

        assert(token >= at.token_start);

        return token;
    }

    pub fn token_leading(nodes: *const Nodes) u32 {
        assert(nodes.tokens.len > 0);

        const is_commented = nodes.kinds[0] == .comment;
        const last = nodes.token_count() - 1;
        const token = if (is_commented) @min(nodes.token_next(0), last) else 0;

        assert(token <= last);

        return token;
    }

    pub fn token_next(nodes: *const Nodes, token: u32) u32 {
        assert(token < nodes.token_count());

        const is_joined = nodes.kinds[token] == .colon;
        var next = token + 1;

        for (next..nodes.tokens.len) |_| {
            const kind = nodes.kinds[next];
            const is_skipped = kind == .comment or (is_joined and kind == .newline);
            if (!is_skipped) break;

            next += 1;
        }

        assert(next > token);

        return next;
    }
};

pub const Assignment = struct {
    left: Elements,
    operator: u32,
    right: Elements,
};

pub const Call = struct {
    arguments: ?Elements,
    close: u32,
    ellipsis: ?u32,
    function: u32,
    open: u32,
};

pub const Clause = struct {
    body: ?Elements,
    cases: ?Elements,
    colon: u32,
};

pub const Elements = struct {
    count: u32,
    first: u32,
    last: u32,
};

pub const Field = struct {
    names: ?Elements,
    tag: ?u32,
    type: u32,
};

pub const Header = struct {
    block: u32,
    condition: ?u32,
    initial: ?u32,
    post: ?u32,
};

pub const Operators = packed struct(u8) {
    is_product_held: bool,
    is_sum_held: bool,
    problem: u6,

    pub const none: Operators = .{ .is_product_held = false, .is_sum_held = false, .problem = 0 };

    pub fn cutoff(operators: Operators, depth: u32) u8 {
        assert(depth > 0);
        assert(operators.problem <= problem_max);

        const is_mixed = operators.is_product_held and operators.is_sum_held;
        const at_depth_one: u8 = if (is_mixed) 5 else 6;
        const unproblematic = if (depth > 1) 4 else at_depth_one;
        const result = if (operators.problem > 0) operators.problem + 1 else unproblematic;

        assert(result > 0);
        assert(result <= problem_max + 1);

        return result;
    }

    fn merge(operators: *Operators, other: Operators) void {
        assert(operators.problem <= problem_max);
        assert(other.problem <= problem_max);

        operators.* = .{
            .is_product_held = operators.is_product_held or other.is_product_held,
            .is_sum_held = operators.is_sum_held or other.is_sum_held,
            .problem = @max(operators.problem, other.problem),
        };
    }
};

pub const Range = struct {
    expression: u32,
    key: ?u32,
    operator: u32,
    value: ?u32,
};

pub const Signature = struct {
    name: ?u32,
    parameters: u32,
    receiver: ?u32,
    results: ?u32,
    types: ?u32,
};

pub const Slice = struct {
    count: u32,
    indices: [3]?u32,
    open: u32,
};

pub const Specification = struct {
    names: Elements,
    type: ?u32,
    values: ?Elements,
};

const header_part_count_max = 3;
const problem_max: u6 = 5;

pub fn is_semicolon(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .newline or kind == .semicolon;
}

pub fn precedence_of(kind: Kind) u8 {
    assert(kind.is_token());

    return switch (kind) {
        .bar_bar => 1,
        .ampersand_ampersand => 2,
        .bang_equal, .equal_equal, .greater, .greater_equal, .less, .less_equal => 3,
        .bar, .caret, .minus, .plus => 4,
        .ampersand,
        .ampersand_caret,
        .greater_greater,
        .less_less,
        .percent,
        .slash,
        .star,
        => 5,
        else => 0,
    };
}

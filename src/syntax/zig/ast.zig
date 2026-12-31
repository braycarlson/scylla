const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const lex = @import("lex.zig").lex;
const raw_of = @import("../raw.zig").raw_of;
const Front = @import("../front.zig").Front;
const Fronts = @import("../fronts.zig").Fronts;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);
pub const Literal = enum { character, multiline, number, text };

pub const View = struct {
    node: u32,
    raw: []const Kind,
    tokens: []const Token,
    tree: *const Tree,

    pub fn init(tree: *const Tree, tokens: []const Token, raw: []const Kind, node: u32) View {
        assert(node < tree.count());
        assert(tokens.len == raw.len);

        return .{ .node = node, .raw = raw, .tokens = tokens, .tree = tree };
    }

    fn cast(view: *const View, kinds: []const Kind) ?View {
        assert(kinds.len > 0);
        assert(view.node < view.tree.count());

        if (kind_in(view.kind(), kinds)) return view.*;
        return null;
    }

    fn children_empty(view: *const View) Children {
        assert(view.node < view.tree.count());

        var found = view.children_of_kind(.{ .wanted = null });

        found.current = null;
        found.remaining = 0;

        assert(found.kind == null);
        assert(found.current == null);

        return found;
    }

    fn children_of_kind(view: *const View, filter: KindFilter) Children {
        if (filter.wanted) |held| assert(held.is_node());
        assert(view.node < view.tree.count());

        const found: Children = .{
            .current = view.tree.child_first_of(view.node),
            .kind = filter.wanted,
            .raw = view.raw,
            .remaining = view.tree.count() - view.node - 1,
            .tokens = view.tokens,
            .tree = view.tree,
        };

        if (found.current) |child| assert(child > view.node);
        assert(found.remaining < view.tree.count());

        return found;
    }

    fn positions_of_kind(view: *const View, filter: PositionFilter) Positions {
        assert(view.node < view.tree.count());

        const node = view.tree.at(view.node);

        if (filter.wanted) |held| assert(held.is_token());
        assert(node.token_end <= view.raw.len);

        return .{
            .child = view.tree.child_first_of(view.node),
            .kind = filter.wanted,
            .limit = node.token_end,
            .position = node.token_start,
            .raw = view.raw,
            .remaining = node.token_end - node.token_start,
            .skip_trivia = filter.skip_trivia,
            .tree = view.tree,
        };
    }

    pub fn as_call(view: *const View) ?Call {
        assert(view.node < view.tree.count());

        const held = view.cast(&call_kinds) orelse return null;

        assert(kind_in(held.kind(), &call_kinds));
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn as_container(view: *const View) ?Container {
        assert(view.node < view.tree.count());

        const held = view.cast(&container_kinds) orelse return null;

        assert(kind_in(held.kind(), &container_kinds));
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn as_declaration(view: *const View) ?Declaration {
        assert(view.node < view.tree.count());

        const held = view.cast(&.{.var_decl}) orelse return null;

        assert(held.kind() == .var_decl);
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn as_field(view: *const View) ?Field {
        assert(view.node < view.tree.count());

        const held = view.cast(&.{.container_field}) orelse return null;

        assert(held.kind() == .container_field);
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn as_function(view: *const View) ?Function {
        assert(view.node < view.tree.count());

        const held = view.cast(&function_kinds) orelse return null;

        assert(kind_in(held.kind(), &function_kinds));
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn as_operation(view: *const View) ?Operation {
        assert(view.node < view.tree.count());

        const held = view.cast(&operation_kinds) orelse return null;

        assert(kind_in(held.kind(), &operation_kinds));
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn as_statement(view: *const View) ?Statement {
        assert(view.node < view.tree.count());

        const held = view.cast(&statement_kinds) orelse return null;

        assert(kind_in(held.kind(), &statement_kinds));
        assert(held.node == view.node);

        return .{ .view = held };
    }

    pub fn at(view: *const View, node: u32) View {
        assert(node < view.tree.count());
        assert(view.tokens.len == view.raw.len);

        return .{ .node = node, .raw = view.raw, .tokens = view.tokens, .tree = view.tree };
    }

    pub fn child_first(view: *const View) ?View {
        assert(view.node < view.tree.count());

        var found = view.children();
        const held = found.next() orelse return null;

        assert(held.node > view.node);
        assert(view.tree.parent_of(held.node).? == view.node);

        return held;
    }

    pub fn child_first_of(view: *const View, wanted: Kind) ?View {
        assert(view.node < view.tree.count());
        assert(wanted.is_node());

        var found = view.children_of(wanted);
        const held = found.next() orelse return null;

        assert(held.kind() == wanted);
        assert(held.node > view.node);

        return held;
    }

    pub fn children(view: *const View) Children {
        assert(view.node < view.tree.count());
        assert(view.tokens.len == view.raw.len);

        return view.children_of_kind(.{ .wanted = null });
    }

    pub fn children_of(view: *const View, wanted: Kind) Children {
        assert(wanted.is_node());
        assert(view.node < view.tree.count());

        return view.children_of_kind(.{ .wanted = wanted });
    }

    pub fn holds(view: *const View, wanted: Kind) bool {
        assert(wanted.is_token());
        assert(view.node < view.tree.count());

        const position = view.token_first(wanted) orelse return false;

        assert(view.raw[position] == wanted);
        assert(position < view.token_end());

        return true;
    }

    pub fn index(view: *const View) u32 {
        assert(view.node < view.tree.count());
        assert(view.tokens.len == view.raw.len);

        return view.node;
    }

    pub fn kind(view: *const View) Kind {
        assert(view.node < view.tree.count());

        const held = view.tree.kind_at(view.node);

        assert(held.is_node());

        return held;
    }

    pub fn parent(view: *const View) ?View {
        assert(view.node < view.tree.count());

        const above = view.tree.parent_of(view.node) orelse return null;

        assert(above < view.node);

        assert(view.node > 0);

        return view.at(above);
    }

    pub fn positions(view: *const View) Positions {
        assert(view.node < view.tree.count());
        assert(view.tokens.len == view.raw.len);

        return view.positions_of_kind(.{ .skip_trivia = false, .wanted = null });
    }

    pub fn positions_of(view: *const View, wanted: Kind) Positions {
        assert(wanted.is_token());
        assert(view.node < view.tree.count());

        return view.positions_of_kind(.{ .skip_trivia = false, .wanted = wanted });
    }

    pub fn span(view: *const View) Span {
        assert(view.node < view.tree.count());

        const node = view.tree.at(view.node);
        const extent = node.span(Token, view.tokens);

        assert(node.token_end <= view.tokens.len);
        if (extent.length > 0) assert(node.token_start < node.token_end);

        return extent;
    }

    pub fn text(view: *const View, source: []const u8) []const u8 {
        assert(view.span().end() <= source.len);

        const extent = view.span();

        assert(source.len <= std.math.maxInt(u32));
        assert(extent.end() <= source.len);

        return extent.text(source);
    }

    pub fn token_at(view: *const View, position: u32) Token {
        assert(position < view.tokens.len);
        assert(view.tokens.len == view.raw.len);

        return view.tokens[position];
    }

    pub fn token_end(view: *const View) u32 {
        assert(view.node < view.tree.count());

        const node = view.tree.at(view.node);

        assert(node.token_start <= node.token_end);
        assert(node.token_end <= view.tokens.len);

        return node.token_end;
    }

    pub fn token_first(view: *const View, wanted: Kind) ?u32 {
        assert(view.node < view.tree.count());
        assert(wanted.is_token());

        if (kind_in(view.kind(), &container_kinds)) {
            if (kind_in(wanted, &header_kinds)) return view.token_header(wanted);
        }

        var found = view.positions_of(wanted);
        const position = found.next() orelse return null;

        assert(view.raw[position] == wanted);
        assert(position >= view.token_start());

        return position;
    }

    fn token_header(view: *const View, wanted: Kind) ?u32 {
        assert(kind_in(view.kind(), &container_kinds));
        assert(kind_in(wanted, &header_kinds));

        var found = view.positions();

        for (0..view.raw.len + 1) |_| {
            const position = found.next() orelse return null;
            const held = view.raw[position];
            if (held == wanted) return position;
            if (held == .brace_open) return null;
        }

        unreachable;
    }

    pub fn token_kind(view: *const View, position: u32) Kind {
        assert(position < view.raw.len);
        assert(view.raw[position].is_token());

        return view.raw[position];
    }

    pub fn token_start(view: *const View) u32 {
        assert(view.node < view.tree.count());

        const node = view.tree.at(view.node);

        assert(node.token_start <= node.token_end);
        assert(node.token_start <= view.tokens.len);

        return node.token_start;
    }
};

pub const Call = struct {
    view: View,

    pub fn arguments(call: *const Call) Children {
        assert(kind_in(call.view.kind(), &call_kinds));

        var found = call.view.children();

        if (call.view.kind() == .call) _ = found.next();

        if (found.current) |child| assert(child > call.view.node);

        return found;
    }

    pub fn callee(call: *const Call) ?View {
        assert(kind_in(call.view.kind(), &call_kinds));

        if (call.view.kind() == .builtin_call) return null;

        const held = call.view.child_first() orelse return null;

        assert(held.node > call.view.node);

        return held;
    }

    pub fn name_token(call: *const Call) ?u32 {
        assert(kind_in(call.view.kind(), &call_kinds));

        if (call.view.kind() == .builtin_call) return call.view.token_first(.builtin);

        const held = call.callee() orelse return null;
        if (held.kind() == .field_access) return held.positions_of(.identifier).last();

        const position = held.token_first(.identifier) orelse return null;

        assert(held.token_kind(position) == .identifier);

        return position;
    }
};

pub const Container = struct {
    view: View,

    pub fn declarations(container: *const Container) Children {
        assert(kind_in(container.view.kind(), &container_kinds));

        const found = container.view.children_of(.var_decl);

        assert(found.kind.? == .var_decl);

        return found;
    }

    pub fn fields(container: *const Container) Children {
        assert(kind_in(container.view.kind(), &container_kinds));

        const found = container.view.children_of(.container_field);

        assert(found.kind.? == .container_field);

        return found;
    }

    pub fn functions(container: *const Container) Children {
        assert(kind_in(container.view.kind(), &container_kinds));

        const found = container.view.children_of(.fn_decl);

        assert(found.kind.? == .fn_decl);

        return found;
    }

    fn is_tagged(container: *const Container) bool {
        assert(container.view.node < container.view.tree.count());

        const held = container.view.kind();

        assert(kind_in(held, &container_kinds));
        assert(held.is_node());

        if (held == .tagged_union) return true;
        if (container.keyword() != .union_keyword) return false;

        const open = container.view.token_first(.paren_open) orelse return false;
        const brace = container.view.token_first(.brace_open) orelse return true;

        return open < brace;
    }

    pub fn keyword(container: *const Container) ?Kind {
        assert(kind_in(container.view.kind(), &container_kinds));

        var found = container.view.positions_of_kind(.{ .skip_trivia = true, .wanted = null });

        assert(found.skip_trivia);

        for (0..container.view.raw.len + 1) |_| {
            const position = found.next() orelse return null;
            const kind = container.view.token_kind(position);

            switch (kind) {
                .doc_comment, .extern_keyword, .packed_keyword => continue,
                .enum_keyword, .opaque_keyword, .struct_keyword, .union_keyword => {
                    assert(position >= container.view.token_start());

                    return kind;
                },
                else => return null,
            }
        }

        return null;
    }
};

pub const Declaration = struct {
    view: View,

    fn value_start(declaration: *const Declaration) u32 {
        assert(declaration.view.kind() == .var_decl);

        const end = declaration.view.token_end();
        const start = declaration.view.token_first(.equal) orelse end;

        assert(start <= end);

        return start;
    }

    pub fn is_mutable(declaration: *const Declaration) bool {
        assert(declaration.view.kind() == .var_decl);

        const held = declaration.view.holds(.var_keyword);

        if (held) assert(declaration.view.token_start() < declaration.view.token_end());

        return held;
    }

    pub fn is_public(declaration: *const Declaration) bool {
        assert(declaration.view.kind() == .var_decl);

        const held = declaration.view.holds(.pub_keyword);

        if (held) assert(declaration.view.token_start() < declaration.view.token_end());

        return held;
    }

    pub fn name_token(declaration: *const Declaration) ?u32 {
        assert(declaration.view.kind() == .var_decl);

        const position = declaration.view.token_first(.identifier) orelse return null;

        assert(declaration.view.token_kind(position) == .identifier);

        return position;
    }

    pub fn type_of(declaration: *const Declaration) ?View {
        assert(declaration.view.node < declaration.view.tree.count());

        const colon = declaration.view.token_first(.colon) orelse return null;
        const stop = declaration.value_start();
        var found = declaration.view.children();

        assert(declaration.view.kind() == .var_decl);

        assert(colon < declaration.view.token_end());

        for (0..declaration.view.tree.count()) |_| {
            const held = found.next() orelse return null;
            if (held.token_start() <= colon) continue;
            if (held.token_end() > stop) continue;

            assert(held.node > declaration.view.node);

            return held;
        }

        return null;
    }

    pub fn value(declaration: *const Declaration) ?View {
        assert(declaration.view.kind() == .var_decl);

        const equal = declaration.view.token_first(.equal) orelse return null;
        const held = child_after(&declaration.view, equal) orelse return null;

        assert(held.token_start() > equal);

        return held;
    }
};

pub const Field = struct {
    view: View,

    fn is_bare_member(field: *const Field) bool {
        assert(field.view.kind() == .container_field);

        if (field.view.holds(.colon)) return false;

        const above = field.view.parent() orelse return false;
        const container = above.as_container() orelse return false;

        assert(above.node < field.view.node);

        if (container.is_tagged()) return true;
        return container.keyword() == .enum_keyword;
    }

    fn is_named(field: *const Field) bool {
        assert(field.view.kind() == .container_field);

        const held = field.name_token() != null;

        if (held) assert(field.view.token_start() < field.view.token_end());

        return held;
    }

    pub fn name_token(field: *const Field) ?u32 {
        assert(field.view.kind() == .container_field);

        if (!field.is_bare_member()) {
            const position = field.view.token_first(.identifier) orelse return null;

            assert(field.view.token_kind(position) == .identifier);

            return position;
        }

        const first = field.view.child_first() orelse return null;
        if (first.kind() != .identifier_node) return null;

        if (field.view.token_first(.equal)) |equal| {
            if (first.token_start() >= equal) return null;
        }

        const position = first.token_first(.identifier) orelse return null;

        assert(first.token_kind(position) == .identifier);

        return position;
    }

    pub fn type_of(field: *const Field) ?View {
        assert(field.view.kind() == .container_field);

        if (field.is_bare_member()) return null;

        const held = field.view.child_first() orelse return null;

        if (field.view.token_first(.equal)) |equal| {
            if (held.token_start() >= equal) return null;
        }

        assert(held.node > field.view.node);

        return held;
    }

    pub fn value(field: *const Field) ?View {
        assert(field.view.kind() == .container_field);

        const equal = field.view.token_first(.equal) orelse return null;
        const held = child_after(&field.view, equal) orelse return null;

        assert(held.token_start() > equal);

        return held;
    }
};

pub const Function = struct {
    view: View,

    pub fn body(function: *const Function) ?View {
        assert(kind_in(function.view.kind(), &function_kinds));

        if (function.view.kind() == .fn_proto) return null;

        assert(function.view.kind() == .fn_decl);

        const held = function.view.children_of(.block).last() orelse return null;

        assert(held.kind() == .block);

        return held;
    }

    fn is_extern(function: *const Function) bool {
        assert(kind_in(function.view.kind(), &function_kinds));

        const signature = function.prototype() orelse return false;

        assert(signature.kind() == .fn_proto);

        return signature.holds(.extern_keyword);
    }

    pub fn is_public(function: *const Function) bool {
        assert(kind_in(function.view.kind(), &function_kinds));

        const signature = function.prototype() orelse return false;

        assert(signature.kind() == .fn_proto);

        return signature.holds(.pub_keyword);
    }

    pub fn name_token(function: *const Function) ?u32 {
        assert(kind_in(function.view.kind(), &function_kinds));

        const signature = function.prototype() orelse return null;
        const keyword = signature.token_first(.fn_keyword) orelse return null;
        const open = signature.token_first(.paren_open) orelse signature.token_end();
        var found = signature.positions_of(.identifier);

        assert(keyword < signature.token_end());

        for (0..signature.raw.len + 1) |_| {
            const position = found.next() orelse return null;
            if (position <= keyword) continue;
            if (position >= open) return null;

            assert(signature.token_kind(position) == .identifier);

            return position;
        }

        return null;
    }

    pub fn parameters(function: *const Function) Parameters {
        assert(kind_in(function.view.kind(), &function_kinds));

        const signature = function.prototype() orelse {
            return .{
                .children = function.view.children_empty(),
                .closing = null,
                .remaining = 0,
            };
        };

        const children = signature.children();

        const found: Parameters = .{
            .children = children,
            .closing = signature.token_first(.paren_close),
            .remaining = children.remaining,
        };

        if (found.closing) |closing| assert(closing < signature.token_end());

        return found;
    }

    pub fn prototype(function: *const Function) ?View {
        assert(kind_in(function.view.kind(), &function_kinds));

        if (function.view.kind() == .fn_proto) return function.view;

        const held = function.view.child_first_of(.fn_proto) orelse return null;

        assert(held.node > function.view.node);

        return held;
    }

    pub fn returns(function: *const Function) ?View {
        assert(kind_in(function.view.kind(), &function_kinds));

        const signature = function.prototype() orelse return null;
        const closing = signature.positions_of(.paren_close).last() orelse return null;
        const held = signature.children().last() orelse return null;
        if (held.token_start() <= closing) return null;

        assert(signature.kind() == .fn_proto);
        assert(held.node > signature.node);

        return held;
    }
};

pub const Operation = struct {
    view: View,

    pub fn operands(operation: *const Operation) Children {
        assert(kind_in(operation.view.kind(), &operation_kinds));

        const found = operation.view.children();

        assert(found.kind == null);

        return found;
    }

    pub fn operator_tokens(operation: *const Operation) Positions {
        assert(kind_in(operation.view.kind(), &operation_kinds));

        const found = operation.view.positions_of_kind(.{ .skip_trivia = true, .wanted = null });

        assert(found.kind == null);
        assert(found.skip_trivia);

        return found;
    }
};

pub const Statement = struct {
    view: View,

    pub fn body(statement: *const Statement) ?View {
        assert(kind_in(statement.view.kind(), &statement_kinds));

        const held: ?View = switch (statement.view.kind()) {
            .@"for", .@"if", .@"while" => branch_body(&statement.view),
            .@"defer", .@"errdefer", .test_decl => statement.view.child_first(),
            .block, .@"switch" => null,
            else => unreachable,
        };

        if (held) |node| assert(node.node > statement.view.node);

        return held;
    }

    pub fn cases(statement: *const Statement) Children {
        assert(kind_in(statement.view.kind(), &statement_kinds));

        const found = statement.view.children_of(.switch_case);

        assert(found.kind.? == .switch_case);

        return found;
    }

    pub fn else_branch(statement: *const Statement) ?View {
        assert(kind_in(statement.view.kind(), &statement_kinds));

        switch (statement.view.kind()) {
            .@"for", .@"if", .@"while" => {},
            .block, .@"defer", .@"errdefer", .@"switch", .test_decl => return null,
            else => unreachable,
        }

        const otherwise = statement.view.token_first(.else_keyword) orelse return null;
        const held = child_after(&statement.view, otherwise) orelse return null;

        assert(held.token_start() > otherwise);

        return held;
    }

    pub fn header(statement: *const Statement) ?View {
        assert(kind_in(statement.view.kind(), &statement_kinds));

        const held = statement.view.child_first() orelse return null;

        assert(held.node > statement.view.node);

        return held;
    }

    pub fn statements(statement: *const Statement) Children {
        assert(kind_in(statement.view.kind(), &statement_kinds));

        if (statement.view.kind() == .block) return statement.view.children();

        const held = statement.body() orelse return statement.view.children_empty();
        if (held.kind() != .block) return statement.view.children_empty();

        assert(held.node > statement.view.node);

        return held.children();
    }
};

pub const Children = struct {
    current: ?u32,
    kind: ?Kind,
    raw: []const Kind,
    remaining: u32,
    tokens: []const Token,
    tree: *const Tree,

    pub fn count(children: *const Children) u32 {
        var rest = children.*;
        var total: u32 = 0;

        for (0..children.tree.count()) |_| {
            if (rest.next() == null) break;

            total += 1;
        }

        assert(total < children.tree.count());
        assert(rest.current == null);

        return total;
    }

    pub fn last(children: *const Children) ?View {
        if (children.kind == null) return children.unfiltered_last();

        var rest = children.*;
        var found: ?View = null;

        for (0..children.tree.count()) |_| {
            found = rest.next() orelse break;
        }

        assert(rest.current == null);
        if (found) |held| assert(held.node < children.tree.count());

        return found;
    }

    fn unfiltered_last(children: *const Children) ?View {
        assert(children.kind == null);

        const tree = children.tree;
        const current = children.current orelse return null;
        const parent = tree.parent_of(current) orelse return null;
        const held = tree.child_last_of(parent).?;

        assert(held >= current);

        return View.init(tree, children.tokens, children.raw, held);
    }

    pub fn next(children: *Children) ?View {
        assert(children.tokens.len == children.raw.len);
        assert(children.remaining <= children.tree.count());

        if (children.remaining == 0) return null;

        for (0..children.tree.count()) |_| {
            const current = children.current orelse return null;

            children.current = children.tree.sibling_next_of(current);

            if (children.current) |sibling| assert(sibling > current);

            if (children.kind) |wanted| {
                const node = children.tree.at(current);
                if (node.kind != wanted) continue;
            }

            children.remaining -= 1;

            return View.init(children.tree, children.tokens, children.raw, current);
        }

        assert(children.current == null);

        return null;
    }
};

pub const Parameters = struct {
    children: Children,
    closing: ?u32,
    remaining: u32,

    pub fn next(parameters: *Parameters) ?View {
        assert(parameters.children.kind == null);
        assert(parameters.remaining <= parameters.children.tree.count());

        if (parameters.remaining == 0) return null;

        for (0..parameters.children.tree.count()) |_| {
            const held = parameters.children.next() orelse return null;
            const closing = parameters.closing orelse continue;
            if (held.token_end() > closing) continue;

            assert(held.token_end() <= closing);

            parameters.remaining -= 1;

            return held;
        }

        assert(parameters.children.current == null);

        return null;
    }
};

pub const Positions = struct {
    child: ?u32,
    kind: ?Kind,
    limit: u32,
    position: u32,
    raw: []const Kind,
    remaining: u32,
    skip_trivia: bool,
    tree: *const Tree,

    pub fn last(positions: *const Positions) ?u32 {
        var rest = positions.*;
        var found: ?u32 = null;

        for (0..positions.raw.len + 1) |_| {
            found = rest.next() orelse break;
        }

        assert(rest.position >= rest.limit);
        if (found) |position| assert(position < positions.limit);

        return found;
    }

    pub fn next(positions: *Positions) ?u32 {
        assert(positions.limit <= positions.raw.len);
        assert(positions.remaining <= positions.raw.len);

        if (positions.remaining == 0) return null;

        for (0..positions.raw.len + positions.tree.count() + 1) |_| {
            if (positions.position >= positions.limit) return null;

            if (positions.child) |child| {
                const held = positions.tree.at(child);

                if (held.token_end <= positions.position) {
                    positions.child = positions.tree.sibling_next_of(child);

                    continue;
                }

                if (held.token_start <= positions.position) {
                    positions.child = positions.tree.sibling_next_of(child);
                    positions.position = held.token_end;

                    continue;
                }
            }

            const position = positions.position;
            positions.position += 1;

            if (positions.skip_trivia) {
                if (positions.raw[position].is_trivia()) continue;
            }

            if (positions.kind) |wanted| {
                if (positions.raw[position] != wanted) continue;
            }

            assert(position < positions.limit);

            positions.remaining -= 1;

            return position;
        }

        assert(positions.position >= positions.limit);

        return null;
    }
};

const KindFilter = struct {
    wanted: ?Kind,
};

const PositionFilter = struct {
    skip_trivia: bool,
    wanted: ?Kind,
};

const Fixture = struct {
    arena: std.heap.ArenaAllocator,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        fixture.arena = .init(std.testing.allocator);
        errdefer fixture.arena.deinit();

        const gpa = fixture.arena.allocator();
        var events: Events = undefined;

        try events.init(gpa, 0x4000);
        fixture.raw = try .init(gpa, 4_096);
        fixture.tokens = try .init(gpa, 4_096);
        fixture.tree = try .init(gpa, .{ .diagnostic_count_max = 64, .node_count_max = 4_096 });

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const parser = try gpa.create(Parser);

        const structure = parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &events,
            &fixture.tree,
        );

        assert(structure == .complete);
        assert(fixture.tree.count() > 1);
    }

    fn deinit(fixture: *Fixture) void {
        assert(fixture.tree.count() > 0);
        assert(fixture.tokens.count() == fixture.raw.count());

        fixture.arena.deinit();
    }

    fn find(fixture: *const Fixture, wanted: Kind) View {
        assert(wanted.is_node());
        assert(fixture.tree.count() > 0);

        for (0..fixture.tree.count()) |node| {
            if (fixture.tree.kind_at(@intCast(node)) != wanted) continue;
            return fixture.root().at(@intCast(node));
        }

        std.debug.panic("the tree holds no {s}", .{wanted.name()});
    }

    fn root(fixture: *const Fixture) View {
        const held = View.init(&fixture.tree, fixture.tokens.slice(), fixture.raw.const_slice(), 0);

        assert(held.kind() == .root);
        assert(held.parent() == null);

        return held;
    }
};

const call_kinds = [_]Kind{ .builtin_call, .call };
const container_kinds = [_]Kind{ .container_decl, .tagged_union };
const function_kinds = [_]Kind{ .fn_decl, .fn_proto };

const header_kinds = [_]Kind{
    .brace_open,
    .enum_keyword,
    .extern_keyword,
    .opaque_keyword,
    .packed_keyword,
    .paren_close,
    .paren_open,
    .struct_keyword,
    .union_keyword,
};

const operation_kinds = [_]Kind{
    .add,
    .add_sat,
    .add_wrap,
    .address_of,
    .array_cat,
    .bang_equal_node,
    .bit_and,
    .bit_not,
    .bit_or,
    .bit_xor,
    .bool_and,
    .bool_not,
    .bool_or,
    .@"catch",
    .div,
    .equal_equal_node,
    .greater_or_equal,
    .greater_than,
    .less_or_equal,
    .less_than,
    .merge_error_sets,
    .mod,
    .mul,
    .mul_sat,
    .mul_wrap,
    .negation,
    .negation_wrap,
    .@"orelse",
    .shl,
    .shl_sat,
    .shr,
    .sub,
    .sub_sat,
    .sub_wrap,
    .@"try",
    .unwrap_optional,
};

const statement_kinds = [_]Kind{
    .block,
    .@"defer",
    .@"errdefer",
    .@"for",
    .@"if",
    .@"switch",
    .test_decl,
    .@"while",
};

const tally_max: u32 = 1 << 16;

pub fn literal_class(text: []const u8) Literal {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return .number;

    const held: Literal = switch (text[0]) {
        '"' => .text,
        '\'' => .character,
        '\\' => .multiline,
        else => .number,
    };

    if (held == .text) assert(text[0] == '"');
    if (held == .number) assert(text[0] != '"');

    return held;
}

fn branch_body(view: *const View) ?View {
    assert(view.node < view.tree.count());

    const stop = view.token_first(.else_keyword) orelse view.token_end();
    const closing = token_last_before(view, .paren_close, stop) orelse return null;
    const held = child_after(view, closing) orelse return null;
    if (held.token_start() >= stop) return null;

    assert(held.token_start() > closing);
    assert(held.token_end() <= stop);

    return held;
}

fn child_after(view: *const View, position: u32) ?View {
    assert(position >= view.token_start());

    var found = view.children();

    assert(position < view.token_end());

    for (0..view.tree.count()) |_| {
        const held = found.next() orelse return null;
        if (held.token_start() <= position) continue;

        assert(held.node > view.node);

        return held;
    }

    return null;
}

fn kind_in(kind: Kind, kinds: []const Kind) bool {
    assert(kinds.len > 0);
    if (kind == .error_node) return false;

    const index = std.mem.findScalar(Kind, kinds, kind) orelse return false;

    assert(kinds[index] == kind);

    return true;
}

fn token_last_before(view: *const View, wanted: Kind, limit: u32) ?u32 {
    assert(view.node < view.tree.count());
    assert(wanted.is_token());
    assert(limit <= view.token_end());

    var found = view.positions_of(wanted);
    var last: ?u32 = null;

    for (0..view.raw.len + 1) |_| {
        const position = found.next() orelse break;
        if (position >= limit) break;

        last = position;
    }

    if (last) |position| assert(position < limit);

    return last;
}

fn tally(iterator: anytype) u32 {
    comptime assert(@hasDecl(@TypeOf(iterator), "next"));

    var rest = iterator;
    var total: u32 = 0;

    for (0..tally_max) |_| {
        if (rest.next() == null) break;

        total += 1;
    }

    const after = rest.next();

    assert(total < tally_max);
    assert(after == null);

    return total;
}

test "a function reads its name parameters and body" {
    const source = "pub fn run(one: u32, two: []const u8) u32 {\n    return one;\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.fn_decl).as_function().?;
    const parameter_count = tally(held.parameters());

    try std.testing.expect(held.is_public());
    try std.testing.expect(!held.is_extern());
    try std.testing.expectEqual(2, parameter_count);
    try std.testing.expectEqualStrings("u32", held.returns().?.text(source));
    try std.testing.expectEqual(Kind.block, held.body().?.kind());

    const position = held.name_token().?;

    try std.testing.expectEqualStrings("run", held.view.token_at(position).text(source));
}

test "a declaration reads its type and its value" {
    const source = "pub var held: u32 = 1;\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.var_decl).as_declaration().?;
    const position = held.name_token().?;

    try std.testing.expect(held.is_mutable());
    try std.testing.expect(held.is_public());
    try std.testing.expectEqualStrings("u32", held.type_of().?.text(source));
    try std.testing.expectEqualStrings("1", held.value().?.text(source));
    try std.testing.expectEqualStrings("held", held.view.token_at(position).text(source));
}

test "a container reads its fields and its functions" {
    const source = "const Held = struct {\n    one: u32 = 0,\n    fn run() void {}\n};\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.container_decl).as_container().?;

    try std.testing.expect(!held.is_tagged());
    try std.testing.expectEqual(Kind.struct_keyword, held.keyword().?);
    try std.testing.expectEqual(1, held.fields().count());
    try std.testing.expectEqual(1, held.functions().count());

    var fields = held.fields();
    const field = fields.next().?.as_field().?;

    try std.testing.expect(field.is_named());
    try std.testing.expectEqualStrings("u32", field.type_of().?.text(source));
    try std.testing.expectEqualStrings("0", field.value().?.text(source));
}

test "a call reads its callee and its arguments" {
    const source = "fn run() void {\n    std.debug.print(one, two);\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.call).as_call().?;
    const position = held.name_token().?;

    try std.testing.expectEqual(2, held.arguments().count());
    try std.testing.expectEqualStrings("print", held.view.token_at(position).text(source));
}

test "a builtin call names itself" {
    const source = "const held = @import(\"std\");\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.builtin_call).as_call().?;
    const position = held.name_token().?;

    try std.testing.expect(held.callee() == null);
    try std.testing.expectEqual(1, held.arguments().count());
    try std.testing.expectEqualStrings("@import", held.view.token_at(position).text(source));
}

test "a statement reads its body and its cases" {
    const source = "fn run(one: u32) void {\nswitch (one) {\n0 => {},\nelse => {},\n}\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.@"switch").as_statement().?;

    try std.testing.expectEqual(2, held.cases().count());
    try std.testing.expectEqualStrings("one", held.header().?.text(source));
}

test "a block reads its statements" {
    const source = "fn run() void {\n    one();\n    two();\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = fixture.find(.block).as_statement().?;

    try std.testing.expectEqual(2, held.statements().count());
}

test "an operation reads its operands" {
    for (operation_cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const held = fixture.find(case.kind).as_operation().?;
        const operator_count = tally(held.operator_tokens());

        try std.testing.expectEqual(case.operands, held.operands().count());
        try std.testing.expectEqual(case.operators, operator_count);
    }
}

test "an operation skips comments among its operator tokens" {
    const Case = struct {
        kind: Kind,
        operator: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .kind = .@"orelse",
            .operator = "orelse",
            .source = "fn run() void {\n    const held = one orelse // fallback\n" ++
                "        two;\n    _ = held;\n}\n",
        },
        .{
            .kind = .add,
            .operator = "+",
            .source = "fn run() void {\n    const held = one // left\n" ++
                "        + // right\n        two;\n    _ = held;\n}\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const held = fixture.find(case.kind).as_operation().?;
        var tokens = held.operator_tokens();
        const first = tokens.next().?;
        const second = tokens.next();

        try std.testing.expectEqualStrings(
            case.operator,
            held.view.token_at(first).text(case.source),
        );

        try std.testing.expectEqual(null, second);
    }
}

test "a function reads its return type past attributes" {
    const Case = struct {
        kind: Kind,
        returns: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .kind = .fn_decl,
            .returns = "u8",
            .source = "fn run() callconv(.c) u8 {}\n",
        },
        .{
            .kind = .fn_decl,
            .returns = "u16",
            .source = "fn run(a: u32) align(16) addrspace(.generic) " ++
                "linksection(\".text\") callconv(.c) !u16 {\n    return a;\n}\n",
        },
        .{
            .kind = .fn_proto,
            .returns = "u8",
            .source = "extern fn run() align(16) u8;\n",
        },
        .{
            .kind = .fn_proto,
            .returns = "u8",
            .source = "const Callback = fn () linksection(\".text\") u8;\n",
        },
        .{
            .kind = .fn_decl,
            .returns = "choose: { break :choose u8; }",
            .source = "fn run() align(16) choose: { break :choose u8; } {}\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const held = fixture.find(case.kind).as_function().?;

        try std.testing.expectEqualStrings(case.returns, held.returns().?.text(case.source));
    }
}

test "a function prototype has no body and no parameter as its name" {
    const Case = struct {
        body: ?[]const u8,
        kind: Kind,
        name: ?[]const u8,
        returns: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .body = null,
            .kind = .fn_proto,
            .name = null,
            .returns = "void",
            .source = "const Callback = fn (count: u8) void;\n",
        },
        .{
            .body = null,
            .kind = .fn_proto,
            .name = null,
            .returns = "choose: { break :choose u8; }",
            .source = "const Computed = fn () choose: { break :choose u8; };\n",
        },
        .{
            .body = null,
            .kind = .fn_proto,
            .name = "close",
            .returns = "c_int",
            .source = "extern \"c\" fn close(handle: c_int) c_int;\n",
        },
        .{
            .body = "{ return 1; }",
            .kind = .fn_decl,
            .name = "run",
            .returns = "choose: { break :choose u8; }",
            .source = "fn run() choose: { break :choose u8; } { return 1; }\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const held = fixture.find(case.kind).as_function().?;

        if (case.name) |expected| {
            const position = held.name_token().?;

            try std.testing.expectEqualStrings(
                expected,
                held.view.token_at(position).text(case.source),
            );
        } else {
            try std.testing.expectEqual(null, held.name_token());
        }

        if (case.body) |expected| {
            try std.testing.expectEqualStrings(expected, held.body().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, held.body());
        }

        try std.testing.expectEqualStrings(case.returns, held.returns().?.text(case.source));
    }
}

test "an if statement reads its body and else branch" {
    const Case = struct {
        body: []const u8,
        otherwise: ?[]const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .body = "{ start(); }",
            .otherwise = "{ wait(); }",
            .source = "fn run(ready: bool) void {\n" ++
                "    if (ready) { start(); } else { wait(); }\n}\n",
        },
        .{
            .body = "start()",
            .otherwise = "{ wait(); }",
            .source = "fn run(ready: bool) void {\n" ++
                "    if (ready) start() else { wait(); }\n}\n",
        },
        .{
            .body = "start()",
            .otherwise = "wait()",
            .source = "fn run(ready: bool) void {\n    if (ready) start() else wait();\n}\n",
        },
        .{
            .body = "return",
            .otherwise = null,
            .source = "fn run(done: bool) void {\n    if (done) return;\n}\n",
        },
        .{
            .body = "use(val)",
            .otherwise = "if (other) retry() else stop()",
            .source = "fn run(opt: ?u8) void {\n" ++
                "    if (opt) |val| use(val) else if (other) retry() else stop();\n}\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const held = fixture.find(.@"if").as_statement().?;

        try std.testing.expectEqualStrings(case.body, held.body().?.text(case.source));

        if (case.otherwise) |expected| {
            try std.testing.expectEqualStrings(expected, held.else_branch().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, held.else_branch());
            try std.testing.expectEqual(0, held.statements().count());
        }
    }
}

test "loops defers and tests read their bodies by position" {
    const Case = struct {
        body: []const u8,
        kind: Kind,
        otherwise: ?[]const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .body = "use(item)",
            .kind = .@"for",
            .otherwise = null,
            .source = "fn run(items: []const u8) void {\n    for (items) |item| use(item);\n}\n",
        },
        .{
            .body = "{ use(item); }",
            .kind = .@"for",
            .otherwise = "{ fallback(); }",
            .source = "fn run(items: []const u8) void {\n" ++
                "    for (items) |item| { use(item); } else { fallback(); }\n}\n",
        },
        .{
            .body = "if (item.ready) use(item)",
            .kind = .@"for",
            .otherwise = null,
            .source = "fn run(items: []const u8) void {\n" ++
                "    for (items) |item| if (item.ready) use(item);\n}\n",
        },
        .{
            .body = "step()",
            .kind = .@"while",
            .otherwise = null,
            .source = "fn run() void {\n    while (next()) step();\n}\n",
        },
        .{
            .body = "work(index)",
            .kind = .@"while",
            .otherwise = null,
            .source = "fn run() void {\n" ++
                "    while (index < 10) : ({ index += 1; }) work(index);\n}\n",
        },
        .{
            .body = "{ use(v); }",
            .kind = .@"while",
            .otherwise = "handle(err)",
            .source = "fn run() void {\n" ++
                "    outer: while (next()) |v| : ({ index += 1; }) { use(v); } " ++
                "else |err| handle(err);\n}\n",
        },
        .{
            .body = "close()",
            .kind = .@"defer",
            .otherwise = null,
            .source = "fn run() void {\n    defer close();\n}\n",
        },
        .{
            .body = "undo()",
            .kind = .@"errdefer",
            .otherwise = null,
            .source = "fn run() void {\n    errdefer undo();\n}\n",
        },
        .{
            .body = "{\n    run();\n}",
            .kind = .test_decl,
            .otherwise = null,
            .source = "test \"sample\" {\n    run();\n}\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const held = fixture.find(case.kind).as_statement().?;

        try std.testing.expectEqualStrings(case.body, held.body().?.text(case.source));

        if (case.otherwise) |expected| {
            try std.testing.expectEqualStrings(expected, held.else_branch().?.text(case.source));
        } else {
            try std.testing.expectEqual(null, held.else_branch());
        }
    }
}

test "enum and tagged union members read their names without types" {
    const source_enum = "const State = enum { first, second = 2 };\n";
    var fixture_enum: Fixture = undefined;

    try fixture_enum.init(source_enum);
    defer fixture_enum.deinit();

    var enum_fields = fixture_enum.find(.container_decl).as_container().?.fields();
    const enum_first = enum_fields.next().?.as_field().?;
    const enum_second = enum_fields.next().?.as_field().?;

    try std.testing.expect(enum_first.is_named());
    try std.testing.expectEqualStrings(
        "first",
        enum_first.view.token_at(enum_first.name_token().?).text(source_enum),
    );

    try std.testing.expectEqual(null, enum_first.type_of());
    try std.testing.expectEqual(null, enum_first.value());
    try std.testing.expect(enum_second.is_named());
    try std.testing.expectEqualStrings(
        "second",
        enum_second.view.token_at(enum_second.name_token().?).text(source_enum),
    );

    try std.testing.expectEqual(null, enum_second.type_of());
    try std.testing.expectEqualStrings("2", enum_second.value().?.text(source_enum));

    const source_tuple = "const Pair = struct { u8, u16 = 4 };\n";
    var fixture_tuple: Fixture = undefined;

    try fixture_tuple.init(source_tuple);
    defer fixture_tuple.deinit();

    var tuple_fields = fixture_tuple.find(.container_decl).as_container().?.fields();
    const tuple_first = tuple_fields.next().?.as_field().?;
    const tuple_second = tuple_fields.next().?.as_field().?;

    try std.testing.expect(!tuple_first.is_named());
    try std.testing.expectEqual(null, tuple_first.name_token());
    try std.testing.expectEqualStrings("u8", tuple_first.type_of().?.text(source_tuple));
    try std.testing.expectEqual(null, tuple_first.value());
    try std.testing.expect(!tuple_second.is_named());
    try std.testing.expectEqual(null, tuple_second.name_token());
    try std.testing.expectEqualStrings("u16", tuple_second.type_of().?.text(source_tuple));
    try std.testing.expectEqualStrings("4", tuple_second.value().?.text(source_tuple));
}

test "tagged union variants read bare and typed fields" {
    const Case = struct {
        kind: Kind,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .kind = .tagged_union, .source = "const Value = union(enum) { first, second: u8 };\n" },
        .{ .kind = .container_decl, .source = "const Value = union(Tag) { first, second: u8 };\n" },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const container = fixture.find(case.kind).as_container().?;
        var fields = container.fields();
        const first = fields.next().?.as_field().?;

        try std.testing.expect(container.is_tagged());
        try std.testing.expectEqual(Kind.union_keyword, container.keyword().?);
        try std.testing.expect(first.is_named());
        try std.testing.expectEqualStrings(
            "first",
            first.view.token_at(first.name_token().?).text(case.source),
        );

        try std.testing.expectEqual(null, first.type_of());

        const second = fields.next().?.as_field().?;

        try std.testing.expect(second.is_named());
        try std.testing.expectEqualStrings(
            "second",
            second.view.token_at(second.name_token().?).text(case.source),
        );

        try std.testing.expectEqualStrings("u8", second.type_of().?.text(case.source));
    }
}

test "a container reads its keyword past extern and packed" {
    const Case = struct {
        keyword: Kind,
        kind: Kind,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .keyword = .struct_keyword,
            .kind = .container_decl,
            .source = "const A = extern struct { one: u32 };\n",
        },
        .{
            .keyword = .struct_keyword,
            .kind = .container_decl,
            .source = "const B = packed struct(u32) { one: u32 };\n",
        },
        .{
            .keyword = .union_keyword,
            .kind = .container_decl,
            .source = "const C = extern union { one: u32 };\n",
        },
        .{
            .keyword = .union_keyword,
            .kind = .container_decl,
            .source = "const D = packed union { one: u32 };\n",
        },
        .{
            .keyword = .enum_keyword,
            .kind = .container_decl,
            .source = "const E = enum(u8) { one };\n",
        },
        .{
            .keyword = .opaque_keyword,
            .kind = .container_decl,
            .source = "const F = opaque {};\n",
        },
        .{
            .keyword = .union_keyword,
            .kind = .tagged_union,
            .source = "const G = union(enum) { one };\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init(case.source);
        defer fixture.deinit();

        const container = fixture.find(case.kind).as_container().?;

        try std.testing.expectEqual(case.keyword, container.keyword().?);
    }
}

test "the first token of a kind is the one that a scan of the own tokens finds" {
    const source = "const One = struct { a: u32, b: enum { c, d }, fn e(f: u32) void {} };\n" ++
        "const Two = extern union { a: u32, b: f32 };\n" ++
        "const Three = packed struct(u32) { a: u16, b: u16 = (1 + 1) };\n" ++
        "const Four = union(enum) { a, b: void, const c = opaque {}; };\n" ++
        "const Five = union(enum(u8)) { a = 1, b = 2 };\n" ++
        "const Six = enum(u8) { a, b, _, const c = struct { d: union { e: u8 } }; };\n";

    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const count = fixture.tree.count();
    var found_count: u32 = 0;

    for (0..count) |node| {
        const view = fixture.root().at(@intCast(node));

        for (std.enums.values(Kind)) |kind| {
            if (!kind.is_token()) continue;

            var positions = view.positions();
            var expected: ?u32 = null;

            for (0..view.raw.len) |_| {
                const position = positions.next() orelse break;
                if (view.raw[position] == kind) expected = expected orelse position;
            }

            if (expected != null) found_count += 1;

            try std.testing.expectEqual(expected, view.token_first(kind));
        }
    }

    try std.testing.expect(found_count > count);
}

test "a literal names its class" {
    try std.testing.expectEqual(Literal.number, literal_class("1"));
    try std.testing.expectEqual(Literal.character, literal_class("'c'"));
    try std.testing.expectEqual(Literal.text, literal_class("\"held\""));
    try std.testing.expectEqual(Literal.multiline, literal_class("\\\\held"));
}

test View {
    const gpa = std.testing.allocator;
    const fronts = try gpa.create(Fronts);
    defer gpa.destroy(fronts);

    try fronts.init(gpa, &capacity_doctest, .initOne(.zig), &.{});
    defer fronts.deinit(gpa);

    const source = "fn greet(name: []const u8) []const u8 {\n    return name;\n}\n";
    const parsed = try fronts.parse(.of(.zig), source);
    const top = parsed.root_as(View);
    const function = parsed.view_as(View, parsed.nodes_of(.function)[0]).as_function().?;
    const name = top.token_at(function.name_token().?).text(source);

    try std.testing.expectEqual(Kind.root, top.kind());
    try std.testing.expectEqualStrings("greet", name);
}

const OperationCase = struct {
    kind: Kind,
    operands: u32,
    operators: u32,
    source: []const u8,
};

const operation_cases = [_]OperationCase{
    .{ .kind = .add, .operands = 2, .operators = 1, .source = "fn f() void { _ = a + b; }\n" },
    .{ .kind = .add_sat, .operands = 2, .operators = 1, .source = "fn f() void { _ = a +| b; }\n" },
    .{
        .kind = .add_wrap,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a +% b; }\n",
    },
    .{ .kind = .address_of, .operands = 1, .operators = 1, .source = "fn f() void { _ = &a; }\n" },
    .{
        .kind = .array_cat,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a ++ b; }\n",
    },
    .{
        .kind = .bang_equal_node,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a != b; }\n",
    },
    .{ .kind = .bit_and, .operands = 2, .operators = 1, .source = "fn f() void { _ = a & b; }\n" },
    .{ .kind = .bit_not, .operands = 1, .operators = 1, .source = "fn f() void { _ = ~a; }\n" },
    .{ .kind = .bit_or, .operands = 2, .operators = 1, .source = "fn f() void { _ = a | b; }\n" },
    .{ .kind = .bit_xor, .operands = 2, .operators = 1, .source = "fn f() void { _ = a ^ b; }\n" },
    .{
        .kind = .bool_and,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a and b; }\n",
    },
    .{ .kind = .bool_not, .operands = 1, .operators = 1, .source = "fn f() void { _ = !a; }\n" },
    .{ .kind = .bool_or, .operands = 2, .operators = 1, .source = "fn f() void { _ = a or b; }\n" },
    .{
        .kind = .@"catch",
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a catch b; }\n",
    },
    .{ .kind = .div, .operands = 2, .operators = 1, .source = "fn f() void { _ = a / b; }\n" },
    .{
        .kind = .equal_equal_node,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a == b; }\n",
    },
    .{
        .kind = .greater_or_equal,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a >= b; }\n",
    },
    .{
        .kind = .greater_than,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a > b; }\n",
    },
    .{
        .kind = .less_or_equal,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a <= b; }\n",
    },
    .{
        .kind = .less_than,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a < b; }\n",
    },
    .{
        .kind = .merge_error_sets,
        .operands = 2,
        .operators = 1,
        .source = "const E = A || B;\n",
    },
    .{ .kind = .mod, .operands = 2, .operators = 1, .source = "fn f() void { _ = a % b; }\n" },
    .{ .kind = .mul, .operands = 2, .operators = 1, .source = "fn f() void { _ = a * b; }\n" },
    .{ .kind = .mul_sat, .operands = 2, .operators = 1, .source = "fn f() void { _ = a *| b; }\n" },
    .{
        .kind = .mul_wrap,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a *% b; }\n",
    },
    .{ .kind = .negation, .operands = 1, .operators = 1, .source = "fn f() void { _ = -a; }\n" },
    .{
        .kind = .negation_wrap,
        .operands = 1,
        .operators = 1,
        .source = "fn f() void { _ = -%a; }\n",
    },
    .{
        .kind = .@"orelse",
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a orelse b; }\n",
    },
    .{ .kind = .shl, .operands = 2, .operators = 1, .source = "fn f() void { _ = a << b; }\n" },
    .{
        .kind = .shl_sat,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a <<| b; }\n",
    },
    .{ .kind = .shr, .operands = 2, .operators = 1, .source = "fn f() void { _ = a >> b; }\n" },
    .{ .kind = .sub, .operands = 2, .operators = 1, .source = "fn f() void { _ = a - b; }\n" },
    .{ .kind = .sub_sat, .operands = 2, .operators = 1, .source = "fn f() void { _ = a -| b; }\n" },
    .{
        .kind = .sub_wrap,
        .operands = 2,
        .operators = 1,
        .source = "fn f() void { _ = a -% b; }\n",
    },
    .{ .kind = .@"try", .operands = 1, .operators = 1, .source = "fn f() !void { _ = try a; }\n" },
    .{
        .kind = .unwrap_optional,
        .operands = 1,
        .operators = 2,
        .source = "fn f() void { _ = a.?; }\n",
    },
};

comptime {
    assert(operation_cases.len == operation_kinds.len);

    for (operation_cases, operation_kinds) |case, kind| {
        assert(case.kind == kind);
    }
}

const capacity_doctest: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 12,
    .node_count_max = 1 << 10,
    .semantic = null,
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 10,
};

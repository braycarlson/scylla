const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const Tree = TreeType(Kind);

pub const Instantiation = struct {
    end: u32 = 0,
    first: ?u32 = null,
    start: u32 = 0,

    pub fn holds(known: *Instantiation, node: u32, code: *const Code) bool {
        const tree = code.tree;

        assert(node < tree.count());
        assert(known.end <= code.tokens.len);

        const span = tree.at(node);
        const covered = known.start <= node and span.token_start < known.end;

        if (!covered) {
            const first = code.instantiated_first(node);
            const end = if (first) |held| tree.at(held).token_start else span.token_end;

            known.* = .{ .end = end, .first = first, .start = node };
        }

        const first = known.first orelse return false;

        return tree.at(first).token_start < span.token_end;
    }
};

const Code = struct {
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    fn body_of(code: *const Code, node: u32) ?u32 {
        assert(node < code.tree.count());
        assert(code.tokens.len == code.raw.len);

        var last = code.tree.child_first_of(node) orelse return null;

        for (0..code.tree.count()) |_| {
            last = code.tree.sibling_next_of(last) orelse break;
        }

        return if (code.tree.kind_at(last) == .statement_block) last else null;
    }

    fn instantiated_first(code: *const Code, node: u32) ?u32 {
        const tree = code.tree;

        assert(node < tree.count());
        assert(code.tokens.len == code.raw.len);

        const body = code.body_of(node) orelse return null;
        var statement = tree.child_first_of(body) orelse return null;

        for (0..tree.count()) |_| {
            const last = switch (code.step(statement)) {
                .instantiated => return statement,
                .nested_block => |inner| inner,
                .non_instantiated => statement,
            };

            const inside = if (last == statement) null else tree.child_first_of(last);

            statement = inside orelse code.statement_after(.{
                .body = body,
                .statement = last,
            }) orelse return null;
        }

        unreachable;
    }

    fn position_after_comments(code: *const Code, start: u32) u32 {
        assert(start <= code.raw.len);
        assert(code.tokens.len == code.raw.len);

        for (code.raw[start..], start..) |kind, position| {
            if (kind != .comment) return @intCast(position);
        }

        return @intCast(code.raw.len);
    }

    fn statement_after(
        code: *const Code,
        options: struct { body: u32, statement: u32 },
    ) ?u32 {
        const tree = code.tree;

        assert(options.statement > options.body);
        assert(options.statement < tree.count());

        var held = options.statement;

        for (0..tree.count()) |_| {
            if (held == options.body) return null;
            if (tree.sibling_next_of(held)) |sibling| return sibling;

            held = tree.parent_of(held).?;
        }

        unreachable;
    }

    fn step(code: *const Code, statement: u32) Step {
        const tree = code.tree;

        assert(statement < tree.count());
        assert(code.tokens.len == code.raw.len);

        var current = statement;
        var exported = false;

        for (0..4) |_| {
            const kind = tree.kind_at(current);

            if (kind == .export_statement) {
                if (code.types_only(current)) return .non_instantiated;

                exported = true;
                current = tree.child_first_of(current) orelse return .non_instantiated;

                continue;
            }

            if (kind == .ambient_declaration) {
                current = tree.child_first_of(current) orelse return .non_instantiated;

                continue;
            }

            if (kind == .expression_statement) {
                const child = tree.child_first_of(current) orelse break;

                switch (tree.kind_at(child)) {
                    .internal_module, .module => {
                        current = child;

                        continue;
                    },
                    else => {},
                }
            }

            break;
        }

        return switch (tree.kind_at(current)) {
            .empty_statement, .interface_declaration, .type_alias_declaration => .non_instantiated,
            .export_clause => .non_instantiated,
            .import_statement, .import_alias => if (exported) .instantiated else .non_instantiated,
            .internal_module, .module => blk: {
                const inner = code.body_of(current) orelse break :blk .non_instantiated;
                break :blk .{ .nested_block = inner };
            },
            else => .instantiated,
        };
    }

    fn types_only(code: *const Code, node: u32) bool {
        assert(node < code.tree.count());
        assert(code.tree.kind_at(node) == .export_statement);

        const held = code.tree.at(node);
        const keyword = code.position_after_comments(held.token_start);
        if (keyword >= held.token_end) return false;

        const next = code.position_after_comments(keyword + 1);
        if (next >= held.token_end) return false;

        return std.mem.eql(u8, code.tokens[next].text(code.source), "type");
    }
};

const Step = union(enum) {
    instantiated,
    nested_block: u32,
    non_instantiated,
};

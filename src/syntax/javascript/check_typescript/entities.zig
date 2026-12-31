const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Progress = @import("answers.zig").Progress;
const Scratch = @import("../scratch.zig");
const TreeType = @import("../../tree.zig").TreeType;
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

pub const Answer = struct {
    caller: u32,
    frame: Frame,
    progress: Progress,
    result: u32 = symbols.none,
};

const Frame = struct {
    meaning: u32,
    path: u32,
    root: u32,
};

const Search = struct {
    first: Frame,
    owner: ?u32 = null,
    table: *const Table,
    top: u32 = symbols.none,

    const Step = union(enum) {
        found: u32,
        lost,
        next,
    };

    fn run(search: *Search) ?u32 {
        const tree = search.table.tree;

        assert(!search.table.exhausted);
        assert(tree.count() > 0);

        for (0..tree.count() * 3) |_| {
            switch (search.step()) {
                .found => |symbol| return symbol,
                .lost => {
                    search.abandon();

                    return null;
                },
                .next => {},
            }
        }

        unreachable;
    }

    fn step(search: *Search) Step {
        const table = search.table;
        const frame = search.frame_open();
        const wanted = if (frame.path == frame.root) frame.meaning else flag.namespace;

        assert(wanted != 0);
        assert(frame.path >= frame.root);

        const symbol = path_symbol(table, search.owner, .{
            .path = frame.path,
            .wanted = wanted,
        }) orelse return .lost;

        if (table.symbol_at(symbol).flags & wanted != 0) return search.advance(symbol);

        return search.enter(.{ .meaning = wanted, .symbol = symbol });
    }

    fn enter(search: *Search, alias: struct { meaning: u32, symbol: u32 }) Step {
        const scratch = search.table.context.scratch;
        const table = search.table;

        assert(table.symbol_at(alias.symbol).flags & alias.meaning == 0);
        assert(alias.symbol % Scratch.alignment == 0);

        const aliases = &table.answers_of().aliases;
        const hash = @divExact(alias.symbol, Scratch.alignment);
        var matches = aliases.find(scratch, hash);

        for (0..table.tree.count()) |_| {
            const answer = matches.advance(scratch) orelse break;
            if (answer.frame.meaning != alias.meaning) continue;
            if (answer.progress == .open) return .lost;
            if (answer.result == symbols.none) return .lost;

            return search.advance(answer.result);
        }

        const target = alias_target(table, alias.symbol) orelse return .lost;

        const answer = aliases.insert_kept(scratch, hash, .{
            .caller = search.top,
            .frame = .{
                .meaning = alias.meaning,
                .path = path_start(table.tree, target),
                .root = target,
            },
            .progress = .open,
        }) orelse return .lost;

        search.owner = null;
        search.top = scratch.offset_of(answer);

        return .next;
    }

    fn advance(search: *Search, symbol: u32) Step {
        const scratch = search.table.context.scratch;
        const tree = search.table.tree;

        assert(symbol < scratch.used);
        assert(tree.count() > 0);

        for (0..tree.count() * 2) |_| {
            const frame = search.frame_open();

            if (frame.path != frame.root) {
                frame.path = tree.parent_of(frame.path).?;
                search.owner = symbol;

                return .next;
            }

            if (search.top == symbols.none) return .{ .found = symbol };

            search.close(symbol);
        }

        unreachable;
    }

    fn abandon(search: *Search) void {
        const tree = search.table.tree;

        assert(tree.count() > 0);

        for (0..tree.count() * 2) |_| {
            if (search.top == symbols.none) return;

            search.close(symbols.none);
        }

        unreachable;
    }

    fn close(search: *Search, result: u32) void {
        const answer = search.table.context.scratch.at(Answer, search.top);

        assert(answer.progress == .open);
        assert(answer.result == symbols.none);

        answer.progress = .closed;
        answer.result = result;
        search.top = answer.caller;
    }

    fn frame_open(search: *Search) *Frame {
        assert(search.first.meaning != 0);

        if (search.top == symbols.none) return &search.first;

        const answer = search.table.context.scratch.at(Answer, search.top);

        assert(answer.progress == .open);

        return &answer.frame;
    }
};

pub fn follow(table: *const Table, options: struct { meaning: u32, symbol: u32 }) ?u32 {
    assert(options.symbol < table.context.scratch.used);
    assert(options.meaning != 0);
    assert(!table.exhausted);

    if (table.symbol_at(options.symbol).flags & options.meaning != 0) return options.symbol;

    var search: Search = .{
        .first = .{ .meaning = options.meaning, .path = 0, .root = 0 },
        .table = table,
    };

    return switch (search.enter(.{ .meaning = options.meaning, .symbol = options.symbol })) {
        .found => |symbol| symbol,
        .lost => null,
        .next => search.run(),
    };
}

pub fn find(table: *const Table, options: struct { meaning: u32, root: u32 }) ?u32 {
    const tree = table.tree;

    assert(options.root < tree.count());
    assert(options.meaning != 0);

    if (table.exhausted) return null;

    var search: Search = .{
        .first = .{
            .meaning = options.meaning,
            .path = path_start(tree, options.root),
            .root = options.root,
        },
        .table = table,
    };

    return search.run();
}

fn path_symbol(table: *const Table, owner: ?u32, options: struct { path: u32, wanted: u32 }) ?u32 {
    const tree = table.tree;

    assert(options.path < tree.count());
    assert(owner == null or owner.? < table.context.scratch.used);
    assert(options.wanted != 0);

    const held = owner orelse {
        const local = options.wanted | if (is_expression(tree, options.path)) flag.value else 0;

        return switch (resolve.resolve(table, .{ .meaning = local, .node = options.path })) {
            .found => |found| found.symbol,
            .none, .refused, .reserved => null,
        };
    };

    const property = nodes.child_last_of(tree, options.path) orelse return null;
    const name = names.symbol_name(table.context, tree, property) orelse return null;

    return table.lookup(table.exports_of(held), name, options.wanted);
}

fn is_expression(tree: *const Tree, path: u32) bool {
    assert(path < tree.count());

    var inner = path;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return false;

        switch (tree.kind_at(parent)) {
            .member_expression => inner = parent,
            .import_alias, .nested_identifier, .nested_type_identifier => return false,
            else => return tree.kind_at(path) == .identifier_node,
        }
    }

    unreachable;
}

fn alias_target(table: *const Table, symbol: u32) ?u32 {
    const tree = table.tree;

    assert(symbol < table.context.scratch.used);
    assert(!table.exhausted);

    const declaration = table.declaration_of(.{
        .flags = flag.alias,
        .symbol = symbol,
    }) orelse return null;

    if (tree.kind_at(declaration.node) != .import_alias) return null;

    const name = tree.child_first_of(declaration.node).?;

    return tree.sibling_next_of(name);
}

pub fn path_start(tree: *const Tree, root: u32) u32 {
    assert(root < tree.count());

    var path = root;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(path)) {
            .member_expression,
            .nested_identifier,
            .nested_type_identifier,
            => path = tree.child_first_of(path) orelse return path,
            else => return path,
        }
    }

    unreachable;
}

pub fn import_is_type_only(context: *const Context, tree: *const Tree, statement: u32) bool {
    assert(statement < tree.count());
    assert(tree.kind_at(statement) == .import_statement);

    const span = tree.at(statement);
    if (span.token_start >= span.token_end) return false;

    const second = scan.significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse return false;

    if (!std.mem.eql(u8, context.token_text(second), "type")) return false;

    const third = scan.significant_next(context, .{
        .from = second + 1,
        .limit = span.token_end,
    }) orelse return false;

    return switch (context.raw[third]) {
        .brace_open, .star => true,
        else => blk: {
            const fourth = scan.significant_next(context, .{
                .from = third + 1,
                .limit = span.token_end,
            }) orelse break :blk false;

            const text = context.token_text(fourth);

            break :blk std.mem.eql(u8, text, "from") or context.raw[fourth] == .equal;
        },
    };
}

const std = @import("std");
const cpython = @import("../cpython.zig");
const assert = std.debug.assert;
const token = cpython.token;
const TokenKind = token.TokenKind;

pub const Rule = enum(u8) {
    single_input,
    file_input,
    eval_input,
    decorator,
    decorators,
    decorated,
    async_funcdef,
    funcdef,
    parameters,
    typedargslist,
    tfpdef,
    varargslist,
    vfpdef,
    stmt,
    simple_stmt,
    small_stmt,
    expr_stmt,
    annassign,
    testlist_star_expr,
    augassign,
    del_stmt,
    pass_stmt,
    flow_stmt,
    break_stmt,
    continue_stmt,
    return_stmt,
    yield_stmt,
    raise_stmt,
    import_stmt,
    import_name,
    import_from,
    import_as_name,
    dotted_as_name,
    import_as_names,
    dotted_as_names,
    dotted_name,
    global_stmt,
    nonlocal_stmt,
    assert_stmt,
    compound_stmt,
    async_stmt,
    if_stmt,
    while_stmt,
    for_stmt,
    try_stmt,
    with_stmt,
    with_item,
    except_clause,
    suite,
    namedexpr_test,
    @"test",
    test_nocond,
    lambdef,
    lambdef_nocond,
    or_test,
    and_test,
    not_test,
    comparison,
    comp_op,
    star_expr,
    expr,
    xor_expr,
    and_expr,
    shift_expr,
    arith_expr,
    term,
    factor,
    power,
    atom_expr,
    atom,
    testlist_comp,
    trailer,
    subscriptlist,
    subscript,
    sliceop,
    exprlist,
    testlist,
    dictorsetmaker,
    classdef,
    arglist,
    argument,
    comp_iter,
    sync_comp_for,
    comp_for,
    comp_if,
    encoding_decl,
    yield_expr,
    yield_arg,
    func_body_suite,
    func_type_input,
    func_type,
    typelist,
    token,

    pub const count: u32 = @backingInt(Rule.token);
};

pub const Arc = struct {
    rule: ?Rule,
    target: u16,
};

const Header = struct {
    rule_count: u32,
    state_count: u32,
    arc_count: u32,
    vocabulary_bytes: u32,
};

const arc_offset: u32 = state_offset + header.state_count + 1;
const set_offset: u32 = start_offset + Rule.count;
const set_words: u32 = 8;
const start_offset: u32 = 4;
const state_offset: u32 = set_offset + Rule.count * set_words;
const symbol_accept: u16 = 0xffff;
const symbol_rule: u16 = 0x100;
const table = @embedFile("grammar.bin");
const vocabulary_offset: u32 = (arc_offset + header.arc_count * 2) * 2;

const header: Header = .{
    .rule_count = std.mem.readInt(u16, table[0..2], .little),
    .state_count = std.mem.readInt(u16, table[2..4], .little),
    .arc_count = std.mem.readInt(u16, table[4..6], .little),
    .vocabulary_bytes = std.mem.readInt(u16, table[6..8], .little),
};

comptime {
    assert(header.rule_count == Rule.count);
    assert(vocabulary_offset + header.vocabulary_bytes == table.len);
}

pub fn arc_for(state: u16, kind: TokenKind) ?Arc {
    assert(state < header.state_count);
    assert(kind != .failed);

    for (word_at(state_offset + state)..word_at(state_offset + state + 1)) |index| {
        const offset = arc_offset + @as(u32, @intCast(index)) * 2;
        const symbol = word_at(offset);

        if (symbol == symbol_accept) continue;

        if (symbol < symbol_rule) {
            if (symbol != @backingInt(kind)) continue;

            return .{ .rule = null, .target = word_at(offset + 1) };
        }

        const rule: Rule = @fromBackingInt(@as(u8, @intCast(symbol - symbol_rule)));

        if (starts(rule, kind)) return .{ .rule = rule, .target = word_at(offset + 1) };
    }

    return null;
}

pub fn expected_in(state: u16) ?TokenKind {
    assert(state < header.state_count);

    var found: ?TokenKind = null;

    for (std.enums.values(TokenKind)) |kind| {
        if (kind == .failed) continue;
        if (arc_for(state, kind) == null) continue;
        if (found != null) return null;

        found = kind;
    }

    return found;
}

pub fn is_accepting(state: u16) bool {
    assert(state < header.state_count);

    for (word_at(state_offset + state)..word_at(state_offset + state + 1)) |index| {
        if (word_at(arc_offset + @as(u32, @intCast(index)) * 2) == symbol_accept) return true;
    }

    return false;
}

pub fn is_final(state: u16) bool {
    assert(state < header.state_count);

    const size = word_at(state_offset + state + 1) - word_at(state_offset + state);

    assert(size > 0);

    return size == 1 and is_accepting(state);
}

pub fn start_of(rule: Rule) u16 {
    assert(rule != .token);

    const state = word_at(start_offset + @backingInt(rule));

    assert(state < header.state_count);

    return state;
}

fn starts(rule: Rule, kind: TokenKind) bool {
    assert(rule != .token);
    assert(@backingInt(kind) < set_words * 16);

    const index: u32 = @backingInt(kind);
    const word = word_at(set_offset + @backingInt(rule) * set_words + index / 16);

    return word >> @intCast(index % 16) & 1 != 0;
}

fn word_at(index: u32) u16 {
    assert(index * 2 < vocabulary_offset);

    return std.mem.readInt(u16, table[index * 2 ..][0..2], .little);
}

test "the rules list the names that the table was written with" {
    var names = std.mem.splitScalar(u8, table[vocabulary_offset..], ' ');

    for (0..Rule.count) |index| {
        const name = names.next().?;
        const rule: Rule = @fromBackingInt(@as(u8, @intCast(index)));

        try std.testing.expectEqualStrings(name, @tagName(rule));
    }

    const extra = names.next();

    try std.testing.expectEqual(null, extra);
}

test "at most one arc of a state takes a token" {
    for (0..header.state_count) |state| {
        const first = word_at(state_offset + @as(u32, @intCast(state)));
        const end = word_at(state_offset + @as(u32, @intCast(state)) + 1);

        for (std.enums.values(TokenKind)) |kind| {
            if (kind == .failed) continue;

            var taken: u32 = 0;

            for (first..end) |index| {
                const symbol = word_at(arc_offset + @as(u32, @intCast(index)) * 2);

                if (symbol == symbol_accept) continue;

                taken += @intFromBool(if (symbol < symbol_rule)
                    symbol == @backingInt(kind)
                else
                    starts(@fromBackingInt(@as(u8, @intCast(symbol - symbol_rule))), kind));
            }

            try std.testing.expect(taken <= 1);
        }
    }
}

test "only an indent follows the line end of a suite" {
    const after = arc_for(start_of(.suite), .newline).?;

    try std.testing.expectEqual(null, after.rule);
    try std.testing.expectEqual(.indent, expected_in(after.target));

    const expected = expected_in(start_of(.file_input));

    try std.testing.expectEqual(null, expected);
}

const std = @import("std");
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const delimiter = @import("delimiter.zig");
const expression = @import("expression.zig");
const literal = @import("literal.zig");
const lookahead = @import("lookahead.zig");
const state_module = @import("parse_state.zig");
const FieldPattern = state_module.FieldPattern;
const Pattern = state_module.Pattern;
const PatternBinding = state_module.PatternBinding;
const PatternConst = state_module.PatternConst;
const PatternPath = state_module.PatternPath;
const PatternRange = state_module.PatternRange;
const PatternSingle = state_module.PatternSingle;
const PatternSlice = state_module.PatternSlice;
const PatternStruct = state_module.PatternStruct;
const PatternTuple = state_module.PatternTuple;
const Resumed = state_module.Resumed;
const Separator = state_module.Separator;
const Task = state_module.Task;
const assert = std.debug.assert;
const index_none = state_module.index_none;
const is_name = lookahead.is_name;
const opens_a_pattern = lookahead.opens_a_pattern;

pub fn pattern_resume(parser: *Parser, state: *Pattern) Resumed {
    assert(parser.task_count > 0);
    assert(state.iteration <= parser.steps());

    stage: switch (state.stage) {
        .start => {
            if (!parser.descend()) {
                parser.emit();

                return .returned;
            }

            state.checkpoint = parser.anchor();
            state.start = parser.significant(parser.position);
            state.alternated = pattern_separator(parser) == .parted;
            state.stage = .single;

            return parser.call(&.{ .pattern_single = .{} });
        },
        .single => {
            if (state.iteration == parser.steps()) continue :stage .closed;

            state.iteration += 1;

            const listed = state.sole and parser.at(.comma);
            if (listed) pattern_listed(parser, state);

            const separator = pattern_separator(parser);

            if (separator == .parted) {
                state.alternated = true;

                return parser.call(&.{ .pattern_single = .{} });
            }

            state.trailed = separator == .trailing;

            continue :stage .closed;
        },
        .closed => {
            const enclosed = state.alternated or state.trailed;

            if (enclosed) parser.enclose(state.checkpoint.?, .pat_or);

            state.stage = .finished;

            const guarded = state.guarded and parser.at(.if_keyword);

            if (guarded) {
                parser.pattern_guarded_start = state.start;
                parser.bump();

                return parser.call(&.{
                    .expression = .{ .required = true, .structures = true },
                });
            }

            continue :stage .finished;
        },
        .finished => {
            assert(parser.nesting > 0);

            parser.pattern_alternated = state.alternated and !state.trailed;
            parser.ascend();

            return .returned;
        },
    }
}

fn pattern_listed(parser: *Parser, state: *const Pattern) void {
    assert(state.sole);
    assert(parser.at(.comma));

    const never = parser.pattern_never_position;
    const explained = never != index_none and never >= state.start;
    if (explained) return;

    parser.record(.unexpected_token);

    for (0..parser.steps()) |_| {
        const kind = parser.current() orelse return;
        if (delimiter.is_closer(kind)) return;

        switch (kind) {
            .colon, .equal, .fat_arrow, .if_keyword, .in_keyword, .semicolon => return,
            else => {},
        }

        if (delimiter.is_opener(kind)) {
            parser.skip_group();
        } else {
            parser.bump();
        }
    }
}

fn pattern_separator(parser: *Parser) Separator {
    assert(parser.position <= parser.count());
    assert(parser.significant_next >= parser.position);

    const doubled = parser.at(.or_or);
    const absent = !doubled and !parser.at(.@"or");
    if (absent) return .none;

    const trailing = switch (parser.peek_ahead(1)) {
        .brace_close,
        .bracket_close,
        .colon,
        .comma,
        .equal,
        .fat_arrow,
        .if_keyword,
        .paren_close,
        .semicolon,
        => true,
        else => false,
    };

    const misplaced = doubled or trailing;
    if (misplaced) parser.record(.unexpected_token);

    parser.bump();

    return if (trailing) .trailing else .parted;
}

pub fn pattern_single_resume(parser: *Parser, state: *PatternSingle) Resumed {
    assert(parser.task_count > 0);
    assert(state.references <= parser.steps());

    switch (state.stage) {
        .start => {
            parser.pattern_range_start = index_none;
            state.stage = .closed;

            if (pattern_single_open(parser, state)) |task| return parser.call(&task);
        },
        .closed => {},
    }

    const ranged = parser.pattern_range_start == state.start;
    const ambiguous = state.references > 0 and ranged;
    if (ambiguous) parser.record_at(state.start, .unexpected_token);

    for (0..state.references) |_| {
        parser.events.finish();
    }

    state.references = 0;

    if (parser.at(.at)) {
        parser.record_at(state.start, .unexpected_token);
        parser.bump();

        return parser.call(&.{ .pattern_single = .{} });
    }

    return .returned;
}

fn pattern_single_open(parser: *Parser, state: *PatternSingle) ?Task {
    assert(state.references == 0);
    assert(state.stage == .closed);

    for (0..parser.steps()) |_| {
        if (parser.at(.box_keyword)) {
            if (box_pattern(parser)) continue;
            return if (parser.eat(.at)) .{ .pattern_single = .{} } else null;
        }

        if (!parser.at(.ampersand)) break;

        parser.open(.pat_reference);
        parser.bump();

        if (parser.at(.apostrophe)) {
            parser.record(.unexpected_token);
            parser.lifetime();
        }

        parser.eat_pin_qualifier();
        state.references += 1;
    }

    state.start = parser.significant(parser.position);

    if (parser.opens_a_builtin()) {
        const name = parser.ahead_position(2);

        if (!parser.word_at(name, "deref")) parser.record(.unexpected_token);

        parser.bump();
        parser.bump();

        return .{ .pattern_path = .{} };
    }

    return pattern_single_of(parser, state, parser.current() orelse {
        parser.record(.unexpected_token);

        return null;
    });
}

fn pattern_single_of(parser: *Parser, state: *const PatternSingle, kind: Kind) ?Task {
    assert(kind.is_token());
    assert(state.start >= parser.position);

    const ranged: PatternRange = .{ .checkpoint = parser.anchor(), .start = state.start };

    switch (kind) {
        .bang => {
            parser.pattern_never_position = state.start;
            parser.wrap(.pat_wild);
        },
        .bracket_open => return .{ .pattern_slice = .{} },
        .const_keyword => {
            if (parser.ahead(1) == .brace_open) {
                parser.record_at(parser.ahead_position(1), .unexpected_token);

                return .{
                    .pattern_const = .{ .checkpoint = ranged.checkpoint, .start = state.start },
                };
            }

            parser.record(.unexpected_token);
        },
        .dot_dot, .dot_dot_dot, .dot_dot_equal => {
            if (kind == .dot_dot_dot) parser.record(.unexpected_token);

            const bounded = kind == .dot_dot_equal or
                opens_a_range_bound(parser, parser.ahead_position(1));

            if (bounded) return .{ .pattern_range = ranged };

            parser.wrap(.pat_rest);
        },
        .mut_keyword, .ref_keyword => return .{ .pattern_binding = .{} },
        .paren_open => return .{ .pattern_tuple = .{ .checkpoint = null } },
        .underscore => parser.wrap(.pat_wild),
        else => {
            if (names_a_number(parser, kind)) {
                parser.record(.expected_identifier);
                parser.bump();

                return null;
            }

            const valued = expression.is_literal(kind) or kind == .minus;

            if (valued) {
                parser.literal_expression();

                return .{ .pattern_range = ranged };
            }

            const path = expression.opens_a_path(kind) or kind == .less;
            if (path) return .{ .pattern_path = .{} };

            parser.record(.unexpected_token);
        },
    }

    return null;
}

fn names_a_number(parser: *Parser, kind: Kind) bool {
    assert(kind.is_token());
    assert(parser.at(kind));

    if (kind != .number) return false;

    const position = parser.significant(parser.position);

    return literal.has_unknown_suffix(parser.tokens[position].text(parser.source));
}

fn box_pattern(parser: *Parser) bool {
    assert(parser.at(.box_keyword));
    assert(parser.position <= parser.count());

    const opened = opens_a_pattern(parser.peek_ahead(1));

    if (opened) {
        parser.record(.unexpected_token);
    } else {
        parser.record_at(parser.ahead_position(1), .unexpected_token);
    }

    parser.bump();

    return opened;
}

fn opens_a_range_bound(parser: *Parser, position: u32) bool {
    assert(position <= parser.count());
    assert(parser.position <= parser.count());

    const kind = parser.kind_at(position) orelse return false;
    const operand = expression.is_literal(kind) or expression.opens_a_path(kind);
    if (operand) return true;

    const signed = kind == .less or kind == .minus;
    if (signed) return true;
    if (kind != .const_keyword) return false;
    return parser.kind_at(parser.significant_scan(position + 1)) == .brace_open;
}

pub fn pattern_const_resume(parser: *Parser, state: *PatternConst) Resumed {
    assert(parser.task_count > 0);
    assert(state.checkpoint.index <= parser.events.count());

    switch (state.stage) {
        .start => {
            state.stage = .block;

            return parser.call(&.{ .block_expression = .{ .checkpoint = state.checkpoint } });
        },
        .block => {
            state.stage = .done;

            return parser.call(&.{
                .pattern_range = .{ .checkpoint = state.checkpoint, .start = state.start },
            });
        },
        .done => return .returned,
    }
}

pub fn pattern_range_resume(parser: *Parser, state: *PatternRange) Resumed {
    assert(parser.task_count > 0);
    assert(state.checkpoint.index <= parser.events.count());

    switch (state.stage) {
        .start => {
            const held = parser.significant(parser.position);
            const dotted = parser.at(.dot_dot_dot);
            const inclusive = parser.at(.dot_dot_equal) or dotted;
            const unranged = !inclusive and !parser.at(.dot_dot);
            if (unranged) return .returned;

            parser.bump();

            if (!dotted) parser.pattern_range_start = state.start;

            if (parser.at(.paren_open)) {
                parser.record(.unexpected_token);
                parser.skip_group();
                parser.enclose(state.checkpoint, .expr_range);

                return .returned;
            }

            if (opens_a_range_bound(parser, parser.significant(parser.position))) {
                if (pattern_range_end(parser, state)) |task| return parser.call(&task);
            } else if (inclusive) {
                if (state.start == held) {
                    parser.record(.expected_expression);
                } else {
                    parser.record_at(held, .expected_expression);
                }
            } else {}
        },
        .path => parser.enclose(state.held.?, .expr_path),
        .constant => {},
    }

    parser.enclose(state.checkpoint, .expr_range);

    return .returned;
}

fn pattern_range_end(parser: *Parser, state: *PatternRange) ?Task {
    assert(state.stage == .start);
    assert(parser.current() != null);

    state.held = parser.anchor();

    if (parser.at(.const_keyword)) {
        parser.record_at(parser.ahead_position(1), .unexpected_token);
        state.stage = .constant;

        return .{ .block_expression = .{ .checkpoint = state.held.? } };
    }

    if (parser.at(.less)) {
        state.stage = .path;

        return .{ .qualified_path = .{ .style = .expression } };
    }

    if (expression.opens_a_path(parser.peek())) {
        state.stage = .path;

        return .{ .path = .{ .style = .expression } };
    }

    parser.literal_expression();

    return null;
}

pub fn pattern_binding_resume(parser: *Parser, state: *PatternBinding) Resumed {
    assert(parser.task_count > 0);
    assert(parser.position <= parser.count());

    switch (state.stage) {
        .start => {
            const start = parser.significant(parser.position);

            state.checkpoint = parser.anchor();
            state.stage = .bound;

            const mutable = parser.eat(.mut_keyword);

            if (mutable) skip_repeated(parser, .mut_keyword);

            const referenced = parser.eat(.ref_keyword);

            if (referenced) parser.eat_pin_qualifier();

            const unnamed = mutable and !state.doubled and !binds_a_name(parser);
            const repeated = unnamed and opens_a_pattern(parser.peek());

            if (repeated) {
                parser.record_at(start, .unexpected_token);

                return parser.call(&.{ .pattern_single = .{} });
            }

            if (state.doubled) parser.open(.ident);

            parser.identifier();

            if (state.doubled) {
                parser.events.finish();
            } else if (parser.eat(.at)) {
                return parser.call(&.{ .pattern_single = .{} });
            } else {}
        },
        .bound => {},
    }

    parser.enclose(state.checkpoint.?, .pat_ident);

    return .returned;
}

fn binds_a_name(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.significant_next >= parser.position);

    if (!is_name(parser.peek())) return false;

    return switch (parser.peek_ahead(1)) {
        .bang,
        .brace_open,
        .colon_colon,
        .dot_dot,
        .dot_dot_dot,
        .dot_dot_equal,
        .paren_open,
        => false,
        else => true,
    };
}

fn skip_repeated(parser: *Parser, kind: Kind) void {
    assert(kind.is_token());
    assert(parser.position <= parser.count());

    for (0..parser.steps()) |_| {
        if (!parser.at(kind)) return;

        parser.record(.unexpected_token);
        parser.bump();
    }
}

pub fn pattern_slice_resume(parser: *Parser, state: *PatternSlice) Resumed {
    assert(parser.task_count > 0);
    assert(state.before <= parser.position);
    assert(state.iteration <= parser.steps());

    stage: switch (state.stage) {
        .start => {
            parser.open(.pat_slice);
            state.start = parser.position;
            parser.bump();

            continue :stage .next;
        },
        .next => {
            if (parser.list_closed(&state.iteration, .bracket_close)) continue :stage .closed;

            state.before = parser.position;
            state.stage = .element;

            return parser.call(&.{ .pattern = .{ .guarded = true } });
        },
        .element => {
            if (parser.list_continued(state.before)) continue :stage .next;

            continue :stage .closed;
        },
        .closed => {
            parser.close_list(state.start, .bracket_close);
            parser.events.finish();

            return .returned;
        },
    }
}

pub fn pattern_tuple_resume(parser: *Parser, state: *PatternTuple) Resumed {
    assert(parser.task_count > 0);
    if (state.checkpoint) |held| assert(held.index <= parser.events.count());
    assert(state.before <= parser.position);
    assert(state.iteration <= parser.steps());

    stage: switch (state.stage) {
        .start => {
            state.held = state.checkpoint orelse parser.anchor();
            state.start = parser.significant(parser.position);

            parser.bump();

            continue :stage .next;
        },
        .next => {
            if (parser.list_closed(&state.iteration, .paren_close)) continue :stage .closed;

            state.before = parser.position;
            state.stage = .element;
            state.rested = parser.at(.dot_dot) and parser.peek_ahead(1) == .paren_close;

            return parser.call(&.{ .pattern = .{ .guarded = true } });
        },
        .element => {
            state.elements += 1;

            if (!parser.list_continued(state.before)) continue :stage .closed;

            state.commas += 1;

            continue :stage .next;
        },
        .closed => {
            parser.close_list(state.start, .paren_close);

            const single = state.elements == 1 and state.commas == 0 and !state.rested;
            const element = parser.significant_scan(state.start + 1);
            const parenthesized = single and parser.pattern_guarded_start == element;

            if (parenthesized) {
                parser.pattern_guarded_start = state.start;
                parser.pattern_guarded_end = parser.position;
            }

            const tuple: Kind = if (single) .pat_paren else .pat_tuple;
            const kind: Kind = if (state.checkpoint == null) tuple else .pat_tuple_struct;

            parser.enclose(state.held.?, kind);

            const ranged = parser.at(.dot_dot) or parser.at(.dot_dot_equal) or
                parser.at(.dot_dot_dot);

            const plain = !single or !ranged or state.checkpoint != null;
            if (plain) return .returned;

            parser.record_at(state.start, .unexpected_token);
            state.stage = .done;

            return parser.call(&.{
                .pattern_range = .{ .checkpoint = state.held.?, .start = state.start },
            });
        },
        .done => return .returned,
    }
}

pub fn pattern_path_resume(parser: *Parser, state: *PatternPath) Resumed {
    assert(parser.task_count > 0);
    assert(parser.position <= parser.count());

    switch (state.stage) {
        .start => return pattern_path_open(parser, state),
        .path => {},
        .done => return .returned,
    }

    const checkpoint = state.checkpoint.?;

    state.stage = .done;

    const called = parser.at(.bang) and parser.raw[state.start] != .less;

    if (called) {
        parser.pattern_never_position = state.start;
        parser.bump();
        parser.skip_group();
        parser.enclose(checkpoint, .macro);
        parser.enclose(checkpoint, .expr_macro);

        return .returned;
    }

    if (parser.at(.paren_open)) {
        return parser.call(&.{ .pattern_tuple = .{ .checkpoint = checkpoint } });
    }

    if (parser.at(.brace_open)) {
        return parser.call(&.{ .pattern_struct = .{ .checkpoint = checkpoint } });
    }

    parser.enclose(checkpoint, .expr_path);

    return parser.call(&.{
        .pattern_range = .{ .checkpoint = checkpoint, .start = state.start },
    });
}

fn pattern_path_open(parser: *Parser, state: *PatternPath) Resumed {
    assert(state.stage == .start);
    assert(parser.position <= parser.count());

    state.checkpoint = parser.anchor();
    state.start = parser.significant(parser.position);

    if (binds_a_name(parser)) {
        state.stage = .done;

        return parser.call(&.{ .pattern_binding = .{} });
    }

    state.stage = .path;

    if (parser.at(.less)) {
        return parser.call(&.{ .qualified_path = .{ .style = .expression } });
    }

    return parser.call(&.{ .path = .{ .style = .expression } });
}

pub fn pattern_struct_resume(parser: *Parser, state: *PatternStruct) Resumed {
    assert(parser.task_count > 0);
    assert(state.checkpoint.index <= parser.events.count());
    assert(state.before <= parser.position);
    assert(state.iteration <= parser.steps());

    stage: switch (state.stage) {
        .start => {
            state.start = parser.significant(parser.position);
            parser.bump();

            continue :stage .next;
        },
        .next => {
            if (parser.list_closed(&state.iteration, .brace_close)) continue :stage .closed;

            state.before = parser.position;
            state.stage = .element;

            const dotted = parser.at(.dot_dot_dot) or parser.at(.underscore);

            state.rested = parser.at(.dot_dot) or dotted;

            if (!state.rested) return parser.call(&.{ .field_pattern = .{} });
            if (dotted) parser.record(.unexpected_token);

            parser.wrap(.pat_rest);

            return .called;
        },
        .element => {
            const misplaced = state.rested and !parser.at(.brace_close);

            if (misplaced) {
                parser.record_expected(.unexpected_token, .brace_close);
            }

            if (parser.list_continued(state.before)) continue :stage .next;

            continue :stage .closed;
        },
        .closed => {
            parser.close_list(state.start, .brace_close);
            parser.enclose(state.checkpoint, .pat_struct);

            return .returned;
        },
    }
}

pub fn field_pattern_resume(parser: *Parser, state: *FieldPattern) Resumed {
    assert(parser.task_count > 0);
    assert(parser.position <= parser.count());

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();
            state.stage = .attributes;

            return parser.call(&.{ .attributes = .{} });
        },
        .attributes => {
            state.start = parser.significant(parser.position);
            state.stage = .done;

            if (parser.at(.dot_dot)) {
                parser.record(.expected_identifier);
                parser.bump();
                parser.enclose(state.checkpoint.?, .pat_rest);

                return .returned;
            }

            if (parser.ahead(1) == .colon) {
                field_member(parser);
                parser.bump();

                return parser.call(&.{ .pattern = .{ .guarded = true } });
            }

            if (parser.at(.box_keyword)) {
                parser.record(.unexpected_token);
                parser.bump();
            }

            return parser.call(&.{ .pattern_binding = .{ .doubled = true } });
        },
        .done => {},
    }

    if (parser.at(.at)) {
        parser.record_at(state.start, .unexpected_token);
        parser.bump();

        return parser.call(&.{ .pattern_single = .{} });
    }

    parser.enclose(state.checkpoint.?, .field_pat);

    return .returned;
}

pub fn field_member(parser: *Parser) void {
    assert(parser.position <= parser.count());
    assert(parser.significant_next >= parser.position);

    if (parser.at(.number)) {
        const position = parser.significant(parser.position);
        const text = parser.tokens[position].text(parser.source);

        if (parser.literal_at(.number, position) == .lit_float) {
            parser.record(.expected_identifier);
        } else if (literal.has_number_suffix(text)) {
            parser.record(.invalid_literal);
        } else {}

        parser.wrap(.index);
    } else if (is_name(parser.peek())) {
        parser.wrap(.ident);
    } else {
        parser.record(.expected_identifier);
        parser.bump();
    }
}

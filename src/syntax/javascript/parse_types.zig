const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const expression = @import("expression.zig");
const lookahead = @import("lookahead.zig");
const parse_trial = @import("parse_trial.zig");
const state_module = @import("parse_state.zig");
const Asserts = state_module.Asserts;
const CallSignature = state_module.CallSignature;
const FunctionType = state_module.FunctionType;
const IndexSignature = state_module.IndexSignature;
const InferType = state_module.InferType;
const OptionalType = state_module.OptionalType;
const QueryTarget = state_module.QueryTarget;
const ReadonlyType = state_module.ReadonlyType;
const Resumed = state_module.Resumed;
const SignatureMember = state_module.SignatureMember;
const Task = state_module.Task;
const TemplateLiteralType = state_module.TemplateLiteralType;
const TypeConditional = state_module.TypeConditional;
const TypeExpression = state_module.TypeExpression;
const TypeImport = state_module.TypeImport;
const TypeIntersection = state_module.TypeIntersection;
const TypeParameter = state_module.TypeParameter;
const TypePostfix = state_module.TypePostfix;
const TypePredicate = state_module.TypePredicate;
const TypeQuery = state_module.TypeQuery;
const TypeReference = state_module.TypeReference;
const TypeTrailers = state_module.TypeTrailers;
const TypeUnion = state_module.TypeUnion;
const argument_list_of = state_module.argument_list_of;
const enclosed = state_module.enclosed;
const enclosed_closed = state_module.enclosed_closed;
const formal_parameters_of = state_module.formal_parameters_of;
const modifier_words = state_module.modifier_words;
const nest_depth_max = state_module.nest_depth_max;
const position_none = state_module.position_none;
const predefined_of = state_module.predefined_of;
const scan_step_max = state_module.scan_step_max;
const task_count_max = state_module.task_count_max;
const terminates_line = state_module.terminates_line;
const is_closer = expression.is_closer;
const is_layout = expression.is_layout;
const is_literal_type = expression.is_literal_type;
const is_name = expression.is_name;
const is_opener = expression.is_opener;
const is_property_name = expression.is_property_name;

const TestCase = struct {
    accepted: bool,
    dialect: @import("dialect.zig").Dialect = .typescript,
    source: []const u8,
};

pub fn type_expression_resume(parser: *Parser, state: *TypeExpression) Resumed {
    assert(parser.nesting <= nest_depth_max);
    if (state.stage == .done) assert(parser.nesting > 0);

    switch (state.stage) {
        .start => {
            if (parser.nesting >= nest_depth_max) {
                parser.outcome = .too_deep;

                parser.emit();

                return .returned;
            }

            type_alias_check(parser);

            parser.nesting += 1;
            state.stage = .done;

            return parser.call(&.{ .type_conditional = .{} });
        },
        .done => {
            parser.nesting -= 1;

            return .returned;
        },
    }
}

pub fn type_conditional_resume(parser: *Parser, state: *TypeConditional) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();
            state.stage = .checked;

            return parser.call(&.{ .type_union = .{} });
        },
        .checked => {
            if (parser.conditional_banned) return .returned;
            if (!parser.at(.extends_keyword)) return .returned;
            if (parser.breaks_line()) return .returned;

            parser.bump();
            parser.conditional_banned = true;
            state.stage = .extended;

            return parser.call(&.{ .type_expression = .{} });
        },
        .extended => {
            parser.conditional_banned = false;
            state.stage = .done;

            if (!parser.eat(.question)) {
                parser.record_expected(.unexpected_token, .question);

                return .called;
            }

            state.stage = .consequent;

            return parser.call(&.{ .type_expression = .{} });
        },
        .consequent => {
            parser.expect(.colon, .expected_colon);
            state.stage = .done;

            return parser.call(&.{ .type_expression = .{} });
        },
        .done => {
            parser.events.start_at(state.checkpoint.?, .conditional_type);
            parser.events.finish();

            return .returned;
        },
    }
}

pub fn type_union_resume(parser: *Parser, state: *TypeUnion) Resumed {
    assert(state.iteration <= parser.steps());
    if (state.stage == .member) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            const is_operator = parser.word("readonly") and !names_a_heritage(parser);

            if (is_operator) {
                state.stage = .done;

                return parser.call(&.{ .readonly_type = .{} });
            }

            state.checkpoint = parser.anchor();
            state.leading = parser.eat(.bar);
            state.stage = .first;

            return parser.call(&.{ .type_intersection = .{} });
        },
        .first => if (state.leading) parser.wrap_at(state.checkpoint.?, .union_type),
        .member => parser.wrap_at(state.checkpoint.?, .union_type),
        .readonly => {
            parser.wrap_at(state.checkpoint.?, .union_type);

            return .returned;
        },
        .done => return .returned,
    }

    if (state.iteration == parser.steps()) return .returned;

    state.iteration += 1;

    if (!parser.at(.bar)) return .returned;

    parser.bump();

    if (parser.word("readonly")) {
        state.stage = .readonly;

        return parser.call(&.{ .readonly_type = .{} });
    }

    state.stage = .member;

    return parser.call(&.{ .type_intersection = .{} });
}

pub fn readonly_type_resume(parser: *Parser, state: *ReadonlyType) Resumed {
    assert(parser.nesting <= nest_depth_max);
    if (state.stage == .done) assert(parser.nesting > 0);

    switch (state.stage) {
        .start => {
            if (parser.nesting >= nest_depth_max) {
                parser.outcome = .too_deep;

                parser.emit();

                return .returned;
            }

            state.checkpoint = parser.anchor();
            parser.nesting += 1;

            parser.bump();
            state.stage = .done;

            return parser.call(&.{ .type_union = .{} });
        },
        .done => {
            parser.nesting -= 1;

            parser.wrap_at(state.checkpoint.?, .readonly_type);

            return .returned;
        },
    }
}

pub fn type_intersection_resume(parser: *Parser, state: *TypeIntersection) Resumed {
    assert(state.iteration <= parser.steps());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();
            state.leading = parser.eat(.ampersand);
            state.stage = .first;

            return parser.invoke(&type_operand_task(parser));
        },
        .first => if (state.leading) parser.wrap_at(state.checkpoint.?, .intersection_type),
        .member => parser.wrap_at(state.checkpoint.?, .intersection_type),
    }

    if (state.iteration == parser.steps()) return .returned;

    state.iteration += 1;

    if (!parser.at(.ampersand)) return .returned;

    parser.bump();
    state.stage = .member;

    return parser.invoke(&type_operand_task(parser));
}

pub fn type_operand_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (names_a_heritage(parser)) return .{ .type_postfix = .{} };
    if (parser.word("keyof")) return enclosed(.index_type_query, .type_operand);
    if (parser.word("readonly")) return enclosed(.readonly_type, .type_operand);
    if (parser.word("infer")) return .{ .infer_type = .{} };
    if (parser.at(.typeof_keyword)) return .{ .type_query = .{} };

    if (parser.word("unique")) {
        const is_symbol = parser.word_at(parser.ahead_position(1), "symbol") and
            !extends_symbol(parser);

        if (is_symbol) {
            const checkpoint = parser.anchor();

            parser.bump();
            parser.bump();
            parser.wrap_at(checkpoint, .predefined_type);

            return null;
        }

        return enclosed(.readonly_type, .type_operand);
    }

    if (parser.at(.new_keyword)) {
        if (in_type_operator(parser)) parser.record(.expected_type);

        return .{ .function_type = .{
            .kind = .constructor_type,
            .bumped = true,
            .generic = true,
        } };
    }

    if (parser.word("abstract")) {
        if (parser.ahead(1) == .new_keyword) {
            if (in_type_operator(parser)) parser.record(.expected_type);

            return .{ .function_type = .{
                .kind = .constructor_type,
                .abstracted = true,
                .bumped = true,
                .generic = true,
            } };
        }
    }

    return .{ .type_postfix = .{} };
}

fn extends_symbol(parser: *Parser) bool {
    assert(parser.word("unique"));
    assert(parser.position < parser.count());

    const after = parser.ahead(2) orelse return false;
    if (after == .dot) return true;
    if (after != .bracket_open) return false;
    return !parser.starts_line(parser.ahead_position(2));
}

pub fn infer_type_resume(parser: *Parser, state: *InferType) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.nesting <= nest_depth_max);

    switch (state.stage) {
        .start => {
            parser.open(.infer_type);
            parser.bump();

            if (is_name(parser.current() orelse .error_token)) {
                parser.type_name();
            } else {
                parser.record(.expected_identifier);
            }

            state.banned_before = parser.conditional_banned;
            state.stage = .done;

            if (!parser.at(.extends_keyword)) return .called;
            return infer_constrain(parser, state);
        },
        .constrained => {
            parser.conditional_banned = state.banned_before;

            if (state.tried) {
                if (parser.at(.question)) {
                    parse_trial.fail(parser);

                    return .called;
                }

                parse_trial.commit(parser);
            }

            parser.events.finish();

            return .returned;
        },
        .done => {
            parser.events.finish();

            return .returned;
        },
    }
}

fn infer_constrain(parser: *Parser, state: *InferType) Resumed {
    assert(parser.at(.extends_keyword));
    assert(state.stage == .done);

    if (!state.banned_before) {
        const position = parser.significant(parser.position);
        if (parse_trial.refused(parser, position)) return .called;

        state.tried = parse_trial.attempt(parser, &.{
            .position = position,
            .strict = false,
            .task = .{ .infer_type = state.* },
        });
    }

    parser.bump();
    parser.conditional_banned = true;
    state.stage = .constrained;

    return parser.call(&.{ .type_expression = .{} });
}

pub fn type_query_resume(parser: *Parser, state: *TypeQuery) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.target != null);

    switch (state.stage) {
        .start => {
            state.banned_before = parser.conditional_banned;
            state.checkpoint = parser.anchor();
            parser.conditional_banned = false;

            parser.open(.type_query);
            parser.bump();
            state.target = parser.anchor();
            state.stage = .targeted;

            return parser.call(&.{ .query_target = .{} });
        },
        .targeted => {
            state.stage = .closed;

            if (!parser.at(.less)) return .called;
            if (parser.breaks_line()) return .called;

            state.stage = .instantiated;

            return parser.invoke(&type_arguments_task(parser));
        },
        .instantiated => {
            parser.wrap_at(state.target.?, .instantiation_expression);
            state.stage = .closed;

            return .called;
        },
        .closed => {
            parser.events.finish();
            state.stage = .done;

            return parser.call(&.{ .type_trailers = .{ .checkpoint = state.checkpoint.? } });
        },
        .done => {
            parser.conditional_banned = state.banned_before;

            return .returned;
        },
    }
}

pub fn function_type_resume(parser: *Parser, state: *FunctionType) Resumed {
    assert(state.kind == .function_type or state.kind == .constructor_type);
    assert(parser.position <= parser.count());

    switch (state.stage) {
        .start => {
            parser.open(state.kind);

            if (state.abstracted) parser.bump();
            if (state.bumped) parser.bump();

            state.stage = .typed;

            if (!state.generic) return .called;
            return parser.invoke(&type_parameters_task(parser));
        },
        .typed => {
            state.stage = .parameters;

            if (parser.trial_strict != position_none) {
                if (!parser.at(.paren_open)) {
                    parser.expect_kept(.paren_open, .unexpected_token);

                    return .called;
                }
            }

            return parser.call(&formal_parameters_of());
        },
        .parameters => {
            parser.expect_kept(.arrow, .unexpected_token);
            state.banned_before = parser.conditional_banned;
            state.stage = .done;

            parser.conditional_banned = false;

            return parser.invoke(&type_return_task(parser));
        },
        .done => {
            parser.conditional_banned = state.banned_before;

            parser.events.finish();

            return .returned;
        },
    }
}

pub fn type_postfix_resume(parser: *Parser, state: *TypePostfix) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.banned_before = parser.conditional_banned;
            state.checkpoint = parser.anchor();
            state.stage = .primary;

            const task = type_primary_task(parser);
            const function = if (task) |held| held == .function_type else false;

            if (!function) parser.conditional_banned = false;

            return parser.invoke(&task);
        },
        .primary => {
            state.stage = .done;

            return parser.call(&.{ .type_trailers = .{ .checkpoint = state.checkpoint.? } });
        },
        .done => {
            parser.conditional_banned = state.banned_before;

            return .returned;
        },
    }
}

pub fn type_trailers_resume(parser: *Parser, state: *TypeTrailers) Resumed {
    assert(state.iteration <= parser.steps());
    assert(parser.position <= parser.count());

    if (state.stage == .lookup) {
        parser.expect(.bracket_close, .unexpected_token);
        parser.wrap_at(state.checkpoint, .lookup_type);
    }

    for (0..parser.steps()) |_| {
        if (state.iteration == parser.steps()) return .returned;

        state.iteration += 1;

        if (parser.breaks_line()) return .returned;

        if (nullable_ahead(parser)) {
            parser.bump();
            parser.wrap_at(state.checkpoint, .flow_maybe_type);

            continue;
        }

        if (!parser.at(.bracket_open)) return .returned;

        parser.bump();

        if (!parser.eat(.bracket_close)) {
            state.stage = .lookup;

            return parser.call(&.{ .type_expression = .{} });
        }

        parser.wrap_at(state.checkpoint, .array_type);
    }

    return .returned;
}

fn nullable_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (parser.at(.bang)) return true;
    if (!parser.at(.question)) return false;
    if (type_starts_at(parser, parser.ahead_position(1))) return false;
    return !in_tuple_member(parser);
}

fn in_tuple_member(parser: *const Parser) bool {
    assert(parser.task_count > 0);
    assert(parser.task_count <= task_count_max);

    var index = parser.task_count;

    for (0..parser.task_count) |_| {
        index -= 1;

        switch (parser.tasks[index]) {
            .optional_type => return true,
            .type_conditional => |held| if (held.stage != .checked) return false,
            .type_expression, .type_postfix, .type_query, .type_trailers => {},
            .type_intersection => |held| {
                if (held.leading) return false;
                if (held.stage != .first) return false;
            },
            .type_union => |held| {
                if (held.leading) return false;
                if (held.stage != .first) return false;
            },
            else => return false,
        }
    }

    return false;
}

pub fn type_continues_at(parser: *Parser, position: u32) bool {
    assert(position <= parser.count() + 2);
    assert(parser.raw.len == parser.tokens.len);

    const kind = parser.kind_at(position) orelse return false;

    return switch (kind) {
        .ampersand, .bar, .dot => true,
        .bang, .bracket_open, .extends_keyword, .less => !parser.starts_line(position),
        .question => !parser.starts_line(position) and
            !type_starts_at(parser, parser.significant(position + 1)),
        else => false,
    };
}

fn type_starts_at(parser: *Parser, position: u32) bool {
    assert(position <= parser.count() + 3);
    assert(parser.raw.len == parser.tokens.len);

    const kind = parser.kind_at(position) orelse return false;
    if (is_name(kind)) return !parser.reserved_at(position);

    return switch (kind) {
        .ampersand, .bang, .bar, .brace_open, .bracket_open, .dot_dot_dot => true,
        .false_keyword, .function_keyword, .import_keyword, .less, .new_keyword => true,
        .null_keyword, .number, .question, .star, .string, .template_start => true,
        .this_keyword, .true_keyword, .typeof_keyword, .void_keyword => true,
        .jsx_tag_start => true,
        .minus => parser.kind_at(parser.significant(position + 1)) == .number,
        .paren_open => paren_type_starts_at(parser, parser.significant(position + 1)),
        else => false,
    };
}

fn paren_type_starts_at(parser: *Parser, position: u32) bool {
    assert(position <= parser.count() + 4);
    assert(parser.raw.len == parser.tokens.len);

    const kind = parser.kind_at(position) orelse return false;
    if (is_name(kind)) return !parser.reserved_at(position);

    return switch (kind) {
        .at, .paren_close, .paren_open => true,
        .ampersand, .bang, .bar, .brace_open, .bracket_open, .dot_dot_dot => true,
        .false_keyword, .function_keyword, .import_keyword, .less, .new_keyword => true,
        .null_keyword, .number, .question, .star, .string, .template_start => true,
        .this_keyword, .true_keyword, .typeof_keyword, .void_keyword => true,
        .jsx_tag_start => true,
        .minus => parser.kind_at(parser.significant(position + 1)) == .number,
        else => false,
    };
}

pub fn type_primary_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    const kind = parser.current() orelse {
        parser.record(.expected_type);

        return null;
    };

    switch (kind) {
        .paren_open => return type_paren_task(parser),
        .jsx_tag_start => {
            parser.jsx_misread();
            parser.record(.expected_type);
            parser.emit();

            return null;
        },
        .less => {
            if (in_type_operator(parser)) parser.record(.expected_type);

            return .{ .function_type = .{
                .kind = .function_type,
                .generic = true,
            } };
        },
        .brace_open => return .{ .list = .{
            .kind = .object_type,
            .opening = .bump,
            .closer = .brace_close,
            .item = .signature,
            .style = .separator_skips,
        } },
        .bracket_open => return .{ .list = .{
            .kind = .tuple_type,
            .opening = .bump,
            .closer = .bracket_close,
            .item = .tuple_member,
            .style = .comma_ends,
        } },
        else => {},
    }

    return type_leaf_task(parser, kind);
}

pub fn type_leaf_task(parser: *Parser, kind: Kind) ?Task {
    assert(kind.is_token());
    assert(parser.current() == kind);

    switch (kind) {
        .this_keyword => parser.wrap(.this_type),
        .star => parser.wrap(.existential_type),
        .template_start => return .{ .template_literal_type = .{} },
        .bang, .question => return enclosed(.flow_maybe_type, .type_operand),
        .minus => literal_signed(parser),
        .import_keyword => return .{ .type_import = .{} },
        else => return type_word_task(parser, kind),
    }

    return null;
}

pub fn type_word_task(parser: *Parser, kind: Kind) ?Task {
    assert(kind.is_token());
    assert(parser.current() == kind);

    if (is_literal_type(kind)) {
        const qualified = kind == .undefined_keyword and parser.ahead(1) == .dot;

        if (!qualified) {
            parser.open(.literal_type);
            parser.wrap(expression.literal_kind(kind));
            parser.events.finish();

            return null;
        }
    }

    const named = is_property_name(kind);
    if (named) return .{ .type_reference = .{ .leaf = .type_identifier } };

    if (parser.trial_strict != position_none) {
        parser.record_kept(.expected_type);

        return type_qualified_task(parser);
    }

    parser.record(.expected_type);
    parser.emit();

    return null;
}

fn type_qualified_task(parser: *Parser) ?Task {
    assert(parser.trial_strict != position_none);
    assert(parser.position <= parser.count());

    for (0..parser.steps()) |_| {
        if (!parser.at(.dot)) return null;
        if (!is_property_name(parser.ahead(1) orelse .error_token)) return null;

        parser.bump();

        if (parser.ahead(1) != .dot) break;

        parser.bump();
    }

    return .{ .type_reference = .{ .leaf = .type_identifier } };
}

pub fn type_refused(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    const position = parser.significant(parser.position);
    if (!is_property_name(parser.kind_at(position) orelse .error_token)) return false;
    return !type_starts_at(parser, position);
}

pub fn literal_signed(parser: *Parser) void {
    assert(parser.at(.minus));
    assert(parser.position <= parser.count());

    parser.open(.literal_type);
    parser.open(.unary_expression);
    parser.bump();

    if (parser.at(.number)) {
        parser.wrap(.number_node);
    } else {
        parser.record(.expected_type);
    }

    parser.events.finish();
    parser.events.finish();
}

pub fn type_paren_task(parser: *Parser) Task {
    assert(parser.at(.paren_open));
    assert(parser.position <= parser.count());

    if (lookahead.function_type_ahead(parser, parser.significant(parser.position))) {
        if (in_type_operator(parser)) parser.record(.expected_type);

        return .{ .function_type = .{ .kind = .function_type } };
    }

    return enclosed_closed(.{
        .kind = .parenthesized_type,
        .inner = .type_expression,
        .closer = .paren_close,
    });
}

pub fn type_import_resume(parser: *Parser, state: *TypeImport) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();
            state.stage = .targeted;

            return parser.call(&.{ .query_target = .{} });
        },
        .targeted => {
            if (!parser.at(.less)) return .returned;
            if (parser.breaks_line()) return .returned;

            state.stage = .done;

            return parser.invoke(&type_arguments_task(parser));
        },
        .done => {
            parser.wrap_at(state.checkpoint.?, .generic_type);

            return .returned;
        },
    }
}

pub fn type_reference_resume(parser: *Parser, state: *TypeReference) Resumed {
    assert(state.leaf == .type_identifier or state.leaf == .identifier_node);
    assert(parser.position <= parser.count());

    switch (state.stage) {
        .start => {
            if (state.leaf == .type_identifier) {
                const position = parser.significant(parser.position);
                const dot = parser.ahead(1) == .dot;

                const predefined = parser.at(.void_keyword) or
                    (!dot and predefined_of(parser.text_at(position)));

                if (predefined) {
                    parser.wrap(.predefined_type);

                    return .returned;
                }
            }

            state.checkpoint = parser.anchor();

            type_segments(parser, state.checkpoint.?, state.leaf);

            if (!parser.at(.less)) return .returned;

            if (parser.breaks_line()) {
                if (!direct_heritage_type(parser)) return .returned;
            }

            state.stage = .done;

            return parser.invoke(&type_arguments_task(parser));
        },
        .done => {
            parser.wrap_at(state.checkpoint.?, .generic_type);

            return .returned;
        },
    }
}

pub fn type_segments(parser: *Parser, checkpoint: Checkpoint, leaf: Kind) void {
    assert(leaf.is_node());
    assert(checkpoint.index <= parser.events.count());

    const segments = lookahead.segments_ahead(parser);
    const type_leaf = leaf == .type_identifier;

    parser.wrap(if (segments == 1) leaf else .identifier_node);

    var index: u32 = 1;

    while (index < segments) : (index += 1) {
        parser.bump();

        if (index + 1 == segments) {
            if (type_leaf) {
                parser.wrap(.type_identifier);
                parser.wrap_at(checkpoint, .nested_type_identifier);

                continue;
            }
        }

        parser.wrap(.property_identifier);

        const inner = if (type_leaf) index + 2 < segments else index + 1 < segments;

        parser.wrap_at(checkpoint, if (inner) .member_expression else .nested_identifier);
    }

    if (parser.at(.dot)) {
        parser.bump();
        parser.record(.expected_identifier);
        parser.wrap_at(checkpoint, if (type_leaf) .nested_type_identifier else .nested_identifier);
    }
}

pub fn query_target_resume(parser: *Parser, state: *QueryTarget) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();

            if (parser.at(.import_keyword)) {
                if (parser.ahead(1) == .paren_open) {
                    if (parser.ahead(2) == .paren_close) {
                        parser.record_at(.expected_type, parser.ahead_position(2));
                    }

                    parser.bump();
                    state.stage = .called;

                    return parser.call(&argument_list_of());
                }

                const heritage = parser.task_count >= 2 and
                    parser.tasks[parser.task_count - 2] == .heritage_item;

                parser.wrap(.import_node);

                if (!heritage) parser.record_expected(.unexpected_token, .paren_open);
                query_trailers(parser, state.checkpoint.?);

                return .returned;
            }

            if (parser.at(.this_keyword)) {
                parser.wrap(.this);
                query_trailers(parser, state.checkpoint.?);

                return .returned;
            }

            if (!is_property_name(parser.current() orelse .error_token)) {
                parser.record(.expected_identifier);

                return .returned;
            }

            parser.wrap(.identifier_node);
            query_trailers(parser, state.checkpoint.?);

            return .returned;
        },
        .called => {
            parser.wrap_at(state.checkpoint.?, .import_type);
            query_trailers(parser, state.checkpoint.?);

            return .returned;
        },
    }
}

pub fn type_parameter_resume(parser: *Parser, state: *TypeParameter) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.nesting <= nest_depth_max);

    switch (state.stage) {
        .start => {
            parser.open(.type_parameter);
            parser.type_parameter_modifiers();

            if (is_name(parser.current() orelse .error_token)) {
                parser.type_name();
            } else {
                parser.record_kept(.expected_identifier);
            }

            state.stage = .constrained;

            if (!parser.at(.extends_keyword)) return .called;
            return parser.call(&enclosed(.constraint, .type_expression));
        },
        .constrained => {
            state.stage = .done;

            if (!parser.at(.equal)) return .called;
            return parser.call(&enclosed(.default_type, .type_expression));
        },
        .done => {
            parser.events.finish();

            return .returned;
        },
    }
}

pub fn tuple_member_task(parser: *Parser) Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (tuple_label_ahead(parser)) return tuple_labelled_task(parser);
    if (parser.at(.dot_dot_dot)) return enclosed(.rest_type, .type_expression);
    if (type_refused(parser)) parser.record(.expected_type);
    return .{ .optional_type = .{} };
}

pub fn optional_type_resume(parser: *Parser, state: *OptionalType) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();
            state.stage = .typed;

            return parser.call(&.{ .type_expression = .{} });
        },
        .typed => {
            if (parser.at(.question)) {
                if (parser.breaks_line()) parser.record(.unexpected_token);

                parser.bump();
                parser.wrap_at(state.checkpoint.?, .optional_type);
            }

            return .returned;
        },
    }
}

pub fn signature_task(parser: *Parser) Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (mapped_index_ahead(parser)) return .{ .index_signature = .{} };

    const property: Task = .{ .signature_member = .{ .property = .property_signature } };

    if (parser.at(.new_keyword)) {
        const after = parser.ahead(1);

        if (after == .jsx_tag_start) {
            parser.jsx_misread_at(parser.ahead_position(1));

            return .{ .call_signature = .{ .kind = .construct_signature, .bumped = true } };
        }

        const called = after == .less or after == .paren_open;
        if (!called) return property;
        return .{ .call_signature = .{ .kind = .construct_signature, .bumped = true } };
    }

    if (parser.at(.paren_open)) return .{ .call_signature = .{ .kind = .call_signature } };
    if (parser.at(.less)) return .{ .call_signature = .{ .kind = .call_signature } };

    if (parser.at(.jsx_tag_start)) {
        parser.jsx_misread();

        return .{ .call_signature = .{ .kind = .call_signature } };
    }

    return property;
}

pub fn call_signature_resume(parser: *Parser, state: *CallSignature) Resumed {
    assert(state.kind == .call_signature or state.kind == .construct_signature);
    assert(parser.position <= parser.count());

    switch (state.stage) {
        .start => {
            parser.open(state.kind);

            if (state.bumped) parser.bump();

            state.stage = .typed;

            return parser.invoke(&type_parameters_task(parser));
        },
        .typed => {
            state.stage = .parameters;

            return parser.call(&formal_parameters_of());
        },
        .parameters => {
            state.stage = .done;

            return parser.invoke(&return_annotation_task(parser));
        },
        .done => {
            parser.events.finish();

            return .returned;
        },
    }
}

pub fn signature_member_resume(parser: *Parser, state: *SignatureMember) Resumed {
    assert(state.property.is_node());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();
            state.modified = parser.position;
            _ = parser.modifiers();
            state.keyed = parser.position;
            state.stage = .keyed;

            return parser.invoke(&parser.property_key_task());
        },
        .keyed => {
            _ = parser.eat(.question);

            if (parser.at(.jsx_tag_start)) parser.jsx_misread();

            const called = parser.at(.paren_open) or parser.at(.less);

            if (called) {
                state.stage = .typed;

                return parser.invoke(&type_parameters_task(parser));
            }

            if (state.keyed != position_none) {
                if (parser.modifiers_methodic(.{ .from = state.modified, .to = state.keyed })) {
                    parser.record(.unexpected_token);
                }

                if (computed_in_key_at(parser, state.keyed)) {
                    parser.record(.unexpected_token);
                }
            }

            state.stage = .annotated;

            return parser.invoke(&type_annotation_task(parser));
        },
        .typed => {
            state.stage = .parameters;

            return parser.call(&formal_parameters_of());
        },
        .parameters => {
            state.stage = .method;

            return parser.invoke(&return_annotation_task(parser));
        },
        .method => {
            parser.wrap_at(state.checkpoint.?, .method_signature);

            return .returned;
        },
        .annotated => {
            parser.wrap_at(state.checkpoint.?, state.property);

            return .returned;
        },
    }
}

pub fn index_signature_resume(parser: *Parser, state: *IndexSignature) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.nesting <= nest_depth_max);

    switch (state.stage) {
        .start => return index_signature_open(parser, state),
        .mapped => {
            state.stage = .remapped;

            if (!parser.eat_word("as")) return .called;
            return parser.call(&.{ .type_expression = .{} });
        },
        .remapped => {
            parser.events.finish();
            state.stage = .keyed;

            return .called;
        },
        .keyed => return index_signature_annotate(parser, state),
        .annotated => {
            parser.events.finish();
            parser.events.finish();

            if (parser.at(.comma)) {
                if (mapped_member_started(parser)) parser.record(.unexpected_token);
            }

            return .returned;
        },
        .done => {
            parser.events.finish();

            if (parser.at(.comma)) {
                if (mapped_member_started(parser)) parser.record(.unexpected_token);
            }

            return .returned;
        },
    }
}

pub fn index_signature_open(parser: *Parser, state: *IndexSignature) Resumed {
    assert(state.stage == .start);
    assert(parser.position <= parser.count());

    const signed = lookahead.mapped_modifier_ahead(parser);

    parser.open(.index_signature);

    if (signed) {
        parser.bump();
        parser.bump();
    } else {
        for (0..modifier_words.len) |_| {
            if (parser.at(.bracket_open)) break;
            if (!parser.modifier_at(parser.significant(parser.position))) break;

            parser.bump();
        }
    }

    parser.bump();

    if (lookahead.mapped_ahead(parser)) {
        if (!in_object_type_list(parser)) parser.record(.unexpected_token);

        parser.open(.mapped_type_clause);

        if (is_name(parser.current() orelse .error_token)) parser.type_name();

        _ = parser.eat(.in_keyword);
        state.stage = .mapped;

        return parser.call(&.{ .type_expression = .{} });
    }

    if (signed) parser.record(.expected_in);
    if (is_name(parser.current() orelse .error_token)) parser.wrap(.identifier_node);

    state.stage = .keyed;

    if (!parser.eat(.colon)) return .called;
    return parser.call(&.{ .type_expression = .{} });
}

pub fn index_signature_typed(parser: *Parser) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.nesting <= nest_depth_max);

    if (parser.eat(.colon)) return parser.call(&.{ .type_expression = .{} });

    const kind = parser.current() orelse return .called;
    const closed = kind == .brace_close or kind == .semicolon or kind == .comma;

    if (!closed) parser.record(.expected_colon);

    return .called;
}

pub fn index_signature_annotate(parser: *Parser, state: *IndexSignature) Resumed {
    assert(state.stage == .keyed);
    assert(parser.position <= parser.count());

    if (parser.at(.comma)) {
        if (parser.ahead(1) == .bracket_close) parser.bump();
    }

    if (lookahead.index_parameter_ahead(parser)) {
        parser.bump();
        parser.wrap(.identifier_node);
        parser.bump();

        return parser.call(&.{ .type_expression = .{} });
    }

    parser.expect(.bracket_close, .unexpected_token);

    const signed = parser.at(.minus) or parser.at(.plus);

    if (signed) {
        if (parser.ahead(1) == .question) {
            const kind: Kind = if (parser.at(.plus))
                .adding_type_annotation
            else
                .omitting_type_annotation;

            parser.open(kind);
            parser.bump();
            parser.bump();
            state.stage = .annotated;

            return index_signature_typed(parser);
        }
    }

    if (parser.at(.question)) {
        parser.open(.opting_type_annotation);
        parser.bump();
        state.stage = .annotated;

        return index_signature_typed(parser);
    }

    state.stage = .done;

    return parser.invoke(&type_annotation_task(parser));
}

pub fn template_literal_type_resume(parser: *Parser, state: *TemplateLiteralType) Resumed {
    assert(state.iteration <= parser.steps());
    assert(parser.position <= parser.count());

    if (state.stage == .start) {
        parser.open(.template_literal_type);
        parser.bump();
        state.stage = .chars;
    }

    for (0..parser.steps()) |_| {
        if (state.iteration == parser.steps()) break;

        state.iteration += 1;

        const kind = parser.current() orelse {
            parser.record_expected(.unexpected_token, .template_end);

            break;
        };

        if (kind == .template_end) {
            parser.bump();

            break;
        }

        if (kind == .substitution_start) {
            return parser.call(&enclosed_closed(.{
                .kind = .template_type,
                .inner = .type_expression,
                .closer = .brace_close,
            }));
        }

        parser.bump();
    }

    parser.events.finish();

    return .returned;
}

pub fn type_annotation_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (!parser.typed()) return null;

    if (parser.tasks[parser.task_count - 1] == .class_member) {
        if (computed_in_key_before(parser)) parser.record(.unexpected_token);
    }

    if (!parser.at(.colon)) return null;
    return enclosed(.type_annotation, .type_expression);
}

pub fn return_annotation_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (!parser.typed()) return null;
    if (!parser.at(.colon)) return null;

    const after = parser.ahead_position(1);

    if (parser.predicate_ahead(after)) {
        return enclosed(.type_predicate_annotation, .type_predicate);
    }

    if (parser.word_at(after, "asserts")) {
        if (parser.asserts_lined(parser.significant(after + 1))) {
            return .{ .asserts = .{ .annotated = true } };
        }
    }

    return type_annotation_task(parser);
}

pub fn type_return_task(parser: *Parser) Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (parser.predicate_ahead(parser.significant(parser.position))) {
        return .{ .type_predicate = .{} };
    }

    if (parser.word("asserts")) {
        if (parser.asserts_lined(parser.ahead_position(1))) return .{ .asserts = .{} };
    }

    return .{ .type_expression = .{} };
}

pub fn asserts_resume(parser: *Parser, state: *Asserts) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.nesting <= nest_depth_max);

    switch (state.stage) {
        .start => {
            if (state.annotated) {
                parser.open(.asserts_annotation);
                parser.bump();
            }

            parser.open(.asserts);
            parser.bump();
            state.stage = .done;

            if (parser.predicate_asserted(parser.significant(parser.position))) {
                return parser.call(&.{ .type_predicate = .{} });
            }

            const kind = parser.current() orelse .error_token;

            if (kind == .this_keyword) {
                if (state.annotated) parser.wrap(.this);
            }

            if (is_name(kind)) parser.wrap(.identifier_node);

            return .called;
        },
        .done => {
            parser.events.finish();

            if (state.annotated) parser.events.finish();

            return .returned;
        },
    }
}

pub fn type_predicate_resume(parser: *Parser, state: *TypePredicate) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.nesting <= nest_depth_max);

    switch (state.stage) {
        .start => {
            parser.open(.type_predicate);

            const kind = parser.current() orelse .error_token;

            if (kind == .this_keyword) parser.wrap(.this);
            if (is_name(kind)) parser.wrap(.identifier_node);

            _ = parser.eat_word("is");
            state.stage = .done;

            return parser.call(&.{ .type_expression = .{} });
        },
        .done => {
            parser.events.finish();

            return .returned;
        },
    }
}

pub fn type_arguments_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (!parser.at(.less)) return null;

    const top = parser.tasks[parser.task_count - 1];

    const rejects_joined = switch (top) {
        .expression, .heritage_item, .jsx_element, .type_query => true,
        .type_reference => direct_heritage_type(parser),
        else => false,
    };

    if (rejects_joined) {
        if (less_joined(parser)) parser.record(.unexpected_token);
    }

    if (top == .expression) {
        const const_type_argument = parser.ahead(1) == .const_keyword and
            parser.ahead(2) == .greater;

        if (const_type_argument) {
            parser.open(.type_arguments);
            parser.bump();
            parser.bump();
            parser.bump();
            parser.events.finish();

            return null;
        }

        return .{ .enclosed = .{
            .kind = .type_arguments,
            .inner = .type_expression,
            .closer = .greater,
        } };
    }

    if (parser.ahead(1) == .greater) {
        const empty_allowed = switch (top) {
            .type_import => true,
            .type_query => query_import_before(parser),
            else => false,
        };

        if (empty_allowed) {
            parser.open(.type_arguments);
            parser.bump();
            parser.bump();
            parser.events.finish();

            return null;
        }
    }

    return .{ .list = .{
        .kind = .type_arguments,
        .opening = .bump,
        .closer = .greater,
        .item = .type_listed,
        .style = .comma_ends,
    } };
}

pub fn type_parameters_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (!parser.typed()) return null;

    if (parser.at(.jsx_tag_start)) {
        parser.jsx_misread();

        return null;
    }

    if (!parser.at(.less)) return null;

    if (parser.ahead(1) == .greater) {
        const empty_allowed = switch (parser.tasks[parser.task_count - 1]) {
            .interface_declaration, .type_alias => true,
            else => false,
        };

        if (empty_allowed) {
            parser.open(.type_parameters);
            parser.bump();
            parser.bump();
            parser.events.finish();

            return null;
        }
    }

    return .{ .list = .{
        .kind = .type_parameters,
        .opening = .bump,
        .closer = .greater,
        .item = .type_parameter,
        .style = .comma_ends,
    } };
}

pub fn query_trailers(parser: *Parser, checkpoint: Checkpoint) void {
    assert(parser.position <= parser.count());
    assert(checkpoint.index <= parser.events.count());

    for (0..parser.steps()) |_| {
        if (!parser.at(.dot)) break;

        parser.bump();

        if (is_property_name(parser.current() orelse .error_token)) {
            parser.wrap(.property_identifier);
        } else {
            parser.record(.expected_identifier);
        }

        parser.wrap_at(checkpoint, .member_expression);
    }
}

fn type_alias_check(parser: *Parser) void {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (parser.task_count < 2) return;
    if (parser.tasks[parser.task_count - 2] != .type_alias) return;

    const before = significant_index_previous(parser, parser.position);
    const equalled = if (before) |index| parser.raw[index] == .equal else false;

    if (!equalled) parser.record_expected(.expected_equal, .equal);
    if (!parser.word("intrinsic")) return;

    const position = parser.significant(parser.position);
    const position_next = parser.ahead_position(1);
    const next = parser.kind_at(position_next) orelse return;

    const continued = switch (next) {
        .ampersand, .bar => true,
        .bracket_open, .extends_keyword, .less => !line_breaks_between(parser, .{
            .from_index = position,
            .to_index = position_next,
        }),
        else => false,
    };

    if (continued) parser.record(.unexpected_token);
}

fn line_breaks_between(
    parser: *const Parser,
    options: struct { from_index: u32, to_index: u32 },
) bool {
    assert(options.from_index < parser.count());
    assert(options.from_index < options.to_index);

    const from = parser.tokens[options.from_index].end();

    const stop: u32 = if (options.to_index < parser.tokens.len)
        parser.tokens[options.to_index].offset
    else
        @intCast(parser.source.len);

    if (stop <= from) return false;
    return terminates_line(parser.source[from..stop]);
}

fn in_type_operator(parser: *const Parser) bool {
    assert(parser.task_count > 0);
    assert(parser.task_count <= task_count_max);

    var index = parser.task_count;

    for (0..parser.task_count) |_| {
        index -= 1;

        switch (parser.tasks[index]) {
            .type_postfix => continue,
            .type_intersection => |held| {
                if (held.leading) return false;
                if (held.stage != .first) return false;

                continue;
            },
            .type_union => |held| {
                if (held.leading) return false;
                if (held.stage != .first) return false;

                continue;
            },
            .readonly_type => return true,
            .enclosed => |held| {
                return held.kind == .index_type_query or held.kind == .readonly_type;
            },
            else => return false,
        }
    }

    return false;
}

fn tuple_label_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());

    var position = parser.significant(parser.position);
    const rest = parser.kind_at(position) == .dot_dot_dot;

    if (rest) position = parser.significant(position + 1);

    const kind = parser.kind_at(position) orelse return false;

    if (rest) {
        if (!is_property_name(kind)) return false;
    } else {
        if (!is_tuple_label(parser, position, kind)) return false;
    }

    var after = parser.significant(position + 1);

    if (parser.kind_at(after) == .question) after = parser.significant(after + 1);

    return parser.kind_at(after) == .colon;
}

fn is_tuple_label(parser: *Parser, position: u32, kind: Kind) bool {
    assert(position < parser.count());
    assert(kind.is_token());

    if (is_name(kind)) return !parser.word_at(position, "enum");

    return switch (kind) {
        .false_keyword, .function_keyword, .import_keyword, .new_keyword => true,
        .null_keyword, .this_keyword, .true_keyword, .typeof_keyword, .void_keyword => true,
        else => false,
    };
}

fn tuple_labelled_task(parser: *Parser) Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    const checkpoint = parser.anchor();

    if (parser.at(.dot_dot_dot)) {
        parser.open(.rest_pattern);
        parser.bump();

        const leaf: Kind = if (parser.at(.undefined_keyword)) .undefined else .identifier_node;

        parser.wrap(leaf);
        parser.events.finish();
    } else {
        const leaf: Kind = if (parser.at(.undefined_keyword)) .undefined else .identifier_node;

        parser.wrap(leaf);
    }

    const optional = parser.eat(.question);
    const property: Kind = if (optional) .optional_parameter else .required_parameter;

    return .{ .signature_member = .{
        .stage = .keyed,
        .checkpoint = checkpoint,
        .property = property,
        .modified = position_none,
        .keyed = position_none,
    } };
}

fn mapped_index_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (in_mapped_position(parser)) {
        if (lookahead.mapped_modifier_ahead(parser)) return true;

        if (parser.at(.bracket_open)) {
            if (lookahead.index_signature_ahead(parser)) return true;
        }

        return lookahead.readonly_index_ahead(parser);
    }

    if (parser.at(.bracket_open)) {
        return lookahead.index_signature_at(parser, parser.significant(parser.position));
    }

    if (parser.word("readonly")) {
        if (parser.ahead(1) == .bracket_open) {
            return lookahead.index_signature_at(parser, parser.ahead_position(1));
        }
    }

    return false;
}

fn in_mapped_position(parser: *const Parser) bool {
    assert(parser.task_count > 0);
    assert(parser.task_count <= task_count_max);

    return switch (parser.tasks[parser.task_count - 1]) {
        .list => |held| held.kind == .object_type and held.items == 0,
        else => false,
    };
}

fn in_object_type_list(parser: *const Parser) bool {
    assert(parser.task_count > 0);
    assert(parser.task_count <= task_count_max);

    if (parser.task_count < 2) return false;

    return switch (parser.tasks[parser.task_count - 2]) {
        .list => |held| held.kind == .object_type,
        else => false,
    };
}

fn mapped_member_started(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    if (parser.task_count < 2) return false;

    const list = switch (parser.tasks[parser.task_count - 2]) {
        .list => |held| held,
        else => return false,
    };

    if (list.kind != .object_type) return false;

    var position = parser.significant(list.before);
    const first = parser.kind_at(position) orelse return false;
    const signed_modifier = first == .minus or first == .plus;

    if (signed_modifier) {
        const after = parser.significant(position + 1);
        if (!parser.word_at(after, "readonly")) return false;
        return parser.kind_at(parser.significant(after + 1)) == .bracket_open;
    }

    if (parser.word_at(position, "readonly")) position = parser.significant(position + 1);
    if (parser.kind_at(position) != .bracket_open) return false;

    const name = parser.significant(position + 1);
    if (!is_name(parser.kind_at(name) orelse .error_token)) return false;
    return parser.kind_at(parser.significant(name + 1)) == .in_keyword;
}

fn computed_in_key_at(parser: *Parser, start: u32) bool {
    assert(start <= parser.count());
    assert(parser.position <= parser.count());

    const open = parser.significant(start);
    if (parser.kind_at(open) != .bracket_open) return false;

    const end = parser.balanced_end(open);
    if (end <= open + 1) return false;

    const close = end - 1;
    if (parser.kind_at(close) != .bracket_close) return false;
    return brackets_hold_in(parser, .{ .close = close, .open = open });
}

fn computed_in_key_before(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.raw.len == parser.tokens.len);

    var index = parser.position;
    var close: u32 = position_none;

    for (0..scan_step_max) |_| {
        if (index == 0) return false;

        index -= 1;

        const kind = parser.raw[index];
        if (is_layout(kind)) continue;
        if (kind == .bang) continue;
        if (kind == .question) continue;
        if (kind != .bracket_close) return false;

        close = index;

        break;
    }

    if (close == position_none) return false;

    var depth: u32 = 0;
    var open = close;

    for (0..scan_step_max) |_| {
        if (open == 0) return false;

        open -= 1;

        const kind = parser.raw[open];

        if (is_closer(kind)) {
            depth += 1;

            continue;
        }

        if (is_opener(kind)) {
            if (depth == 0) {
                if (kind != .bracket_open) return false;
                return brackets_hold_in(parser, .{ .close = close, .open = open });
            }

            depth -= 1;
        }
    }

    return false;
}

fn brackets_hold_in(parser: *Parser, bounds: struct { close: u32, open: u32 }) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < parser.count());

    var depth: u32 = 0;
    var relational: ?Kind = null;

    for (bounds.open + 1..bounds.close) |position| {
        const index: u32 = @intCast(position);
        const kind = parser.raw[index];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) return false;

            depth -= 1;

            continue;
        }

        if (depth != 0) continue;
        if (kind == .arrow) return false;
        if (kind == .comma) return false;
        if (kind == .question) return false;

        if (expression.infix_of(kind)) |binding| {
            if (binding.left < expression.power_relational_left) return false;
            if (binding.left == expression.power_relational_left) relational = kind;

            continue;
        }

        const type_cast = parser.word_at(index, "as") or parser.word_at(index, "satisfies");
        if (type_cast) relational = .identifier;
    }

    return relational == .in_keyword;
}

fn less_joined(parser: *Parser) bool {
    assert(parser.at(.less));
    assert(parser.tokens.len == parser.raw.len);

    const position = parser.significant(parser.position);
    if (position + 1 >= parser.tokens.len) return false;

    const held = parser.tokens[position];
    const next = parser.tokens[position + 1];
    if (held.end() != next.offset) return false;
    return parser.raw[position + 1] == .less;
}

fn names_a_heritage(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    const operator = parser.word("infer") or
        parser.word("keyof") or
        parser.word("readonly") or
        parser.word("unique");

    if (!operator) return false;

    return switch (parser.ahead(1) orelse .error_token) {
        .brace_open, .comma, .dot, .less => direct_heritage_type(parser),
        else => false,
    };
}

fn direct_heritage_type(parser: *const Parser) bool {
    assert(parser.task_count > 0);
    assert(parser.task_count <= task_count_max);

    var index = parser.task_count;

    for (0..parser.task_count) |_| {
        index -= 1;

        switch (parser.tasks[index]) {
            .comma_list, .type_conditional, .type_expression => continue,
            .type_intersection, .type_postfix, .type_reference, .type_union => continue,
            .enclosed => |held| {
                return held.kind == .extends_type_clause or held.kind == .implements_clause;
            },
            else => return false,
        }
    }

    return false;
}

fn query_import_before(parser: *const Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.raw.len == parser.tokens.len);

    var index = parser.position;

    for (0..scan_step_max) |_| {
        const token = significant_index_previous(parser, index) orelse return false;
        const kind = parser.raw[token];

        if (kind == .paren_close) return paren_import_before(parser, token);
        if (!is_property_name(kind)) return false;

        const before = significant_index_previous(parser, token) orelse return false;
        if (parser.raw[before] != .dot) return false;

        index = before;
    }

    return false;
}

fn paren_import_before(parser: *const Parser, close: u32) bool {
    assert(close < parser.count());
    assert(parser.raw[close] == .paren_close);

    var depth: u32 = 0;
    var index = close;

    for (0..scan_step_max) |_| {
        if (index == 0) return false;

        index -= 1;

        const kind = parser.raw[index];

        if (is_closer(kind)) {
            depth += 1;

            continue;
        }

        if (is_opener(kind)) {
            if (depth == 0) {
                if (kind != .paren_open) return false;

                const before = significant_index_previous(parser, index) orelse return false;
                return parser.raw[before] == .import_keyword;
            }

            depth -= 1;
        }
    }

    return false;
}

fn significant_index_previous(parser: *const Parser, from: u32) ?u32 {
    assert(from <= parser.count());
    assert(parser.raw.len == parser.tokens.len);

    var index = from;

    for (0..scan_step_max) |_| {
        if (index == 0) return null;

        index -= 1;

        if (!is_layout(parser.raw[index])) {
            assert(index < from);

            return index;
        }
    }

    return null;
}

fn test_verdicts_hold(cases: []const TestCase) !void {
    assert(cases.len > 0);
    assert(cases.len <= 128);

    const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
    const EventsType = @import("../tree.zig").EventsType;
    const Tokens = @import("../tokens.zig");
    const TreeType = @import("../tree.zig").TreeType;
    const gpa = std.testing.allocator;
    const limit = 1 << 10;
    var events: EventsType(Kind) = undefined;

    try events.init(gpa, limit * 4);
    defer events.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, limit);
    defer raw.deinit(gpa);

    var tokens: Tokens = try .init(gpa, limit);
    defer tokens.deinit(gpa);

    var tree: TreeType(Kind) = try .init(gpa, .{
        .diagnostic_count_max = 64,
        .node_count_max = limit,
    });

    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    const lex = @import("lex.zig").lex;
    const raw_of = @import("../raw.zig").raw_of;
    const relex = @import("relex.zig");

    for (cases) |case| {
        tokens.clear();

        try lex(case.source, &tokens, case.dialect);
        try raw_of(Kind, tokens.slice(), &raw);

        const structure = relex.build(
            parser,
            case.source,
            .{ .raw = &raw, .tokens = &tokens },
            &events,
            &tree,
            .{ .dialect = case.dialect, .goal = .module },
        );

        try std.testing.expectEqual(.complete, structure);

        const accepted = tree.diagnostics.count() == 0;

        if (accepted != case.accepted) {
            std.debug.print("unexpected verdict for: {s}\n", .{case.source});
        }

        try std.testing.expectEqual(case.accepted, accepted);
    }
}

test "keyword types qualify with a dot and alias intrinsic rejects continuations" {
    const cases = [_]TestCase{
        .{ .source = "let x: string.X;", .accepted = true },
        .{ .source = "let x: undefined.X;", .accepted = true },
        .{ .source = "let x: unknown.X<T>;", .accepted = true },
        .{ .source = "let x: symbol.X;", .accepted = true },
        .{ .source = "let x: never.X;", .accepted = true },
        .{ .source = "let x: object.X;", .accepted = true },
        .{ .source = "var x: string.X;", .accepted = true },
        .{ .source = "let x: any.X;", .accepted = true },
        .{ .source = "let x: number.X;", .accepted = true },
        .{ .source = "let x: boolean.X;", .accepted = true },
        .{ .source = "let x: void[];", .accepted = true },
        .{ .source = "let x: never[K];", .accepted = true },
        .{ .source = "let x: void.X;", .accepted = false },
        .{ .source = "let x: string<T>;", .accepted = false },
        .{ .source = "let x: undefined<T>;", .accepted = false },
        .{ .source = "let x: string.;", .accepted = false },
        .{ .source = "let x: undefined.;", .accepted = false },
        .{ .source = "type T = intrinsic;", .accepted = false },
        .{ .source = "type Uppercase<S extends string> = intrinsic;", .accepted = true },
        .{ .source = "type T = intrinsic.X;", .accepted = true },
        .{ .source = "type T = intrinsic.X[\"foo\"];", .accepted = true },
        .{ .source = "type Uppercase<S extends string> = intrinsic\n[\"foo\"];", .accepted = true },
        .{ .source = "let x: intrinsic[\"foo\"];", .accepted = true },
        .{ .source = "type T = intrinsic[\"foo\"];", .accepted = false },
        .{ .source = "type T = intrinsic[];", .accepted = false },
        .{ .source = "type T = intrinsic<T>;", .accepted = false },
        .{ .source = "type T = intrinsic | string;", .accepted = false },
        .{ .source = "type T = intrinsic & string;", .accepted = false },
        .{ .source = "type T = intrinsic extends any ? 1 : 0;", .accepted = false },
    };

    try test_verdicts_hold(&cases);
}

test "tuple labels accept type-starting keywords and any rest keyword" {
    const cases = [_]TestCase{
        .{ .source = "type T = [function: F];", .accepted = true },
        .{ .source = "type T = [void?: number];", .accepted = true },
        .{ .source = "type T = [new: number];", .accepted = true },
        .{ .source = "type T = [typeof: number];", .accepted = true },
        .{ .source = "type T = [null: number];", .accepted = true },
        .{ .source = "type T = [this: number];", .accepted = true },
        .{ .source = "type T = [true: number];", .accepted = true },
        .{ .source = "type T = [false: number];", .accepted = true },
        .{ .source = "type T = [import: number];", .accepted = true },
        .{ .source = "type T = [undefined: number];", .accepted = true },
        .{ .source = "type T = [...in: number[]];", .accepted = true },
        .{ .source = "type T = [...class: number[]];", .accepted = true },
        .{ .source = "type T = [...default: number[]];", .accepted = true },
        .{ .source = "type T = [...enum: number[]];", .accepted = true },
        .{ .source = "type T = [...in?: number[]];", .accepted = false },
        .{ .source = "type T = [function: (...args: any[]) => any];", .accepted = true },
        .{ .source = "type T = [void?];", .accepted = true },
        .{ .source = "type T = [class: number];", .accepted = false },
        .{ .source = "type T = [default: number];", .accepted = false },
        .{ .source = "type T = [in: number];", .accepted = false },
        .{ .source = "type T = [enum: number];", .accepted = false },
        .{ .source = "type T = [x: number = 1];", .accepted = false },
    };

    try test_verdicts_hold(&cases);
}

test "type assertions take one type and forbid joined leading angles" {
    const cases = [_]TestCase{
        .{ .source = "v = <A>7;", .accepted = true },
        .{ .source = "v = <A<B, C>>7;", .accepted = true },
        .{ .source = "v = <A>f<B, C>(x);", .accepted = true },
        .{ .source = "v = <A>(<B>x);", .accepted = true },
        .{ .source = "< <T>(x: T) => T>f;", .accepted = true },
        .{ .source = "v = <A, B>7;", .accepted = false },
        .{ .source = "f( < A, B > 7);", .accepted = false },
        .{ .source = "v = <A, B>(x);", .accepted = false },
        .{ .source = "v = <A,>7;", .accepted = false },
        .{ .source = "v = <>7;", .accepted = false },
        .{ .source = "v = <A>(<B, C>x);", .accepted = false },
        .{ .source = "<<T>(x: T) => T>f;", .accepted = false },
        .{ .source = "v = <<T>(x: T) => T>f;", .accepted = false },
        .{ .source = "f<<T>(v: T) => void>();", .accepted = true },
        .{ .source = "let x: A<<T>() => T>;", .accepted = true },
        .{ .source = "class C extends f<<T>(v: T) => void> {}", .accepted = false },
        .{ .source = "class C extends f< <T>(v: T) => void> {}", .accepted = true },
        .{ .source = "class C implements I<<T>() => void> {}", .accepted = false },
        .{ .source = "class C implements I<A<<T>() => void>> {}", .accepted = true },
        .{ .source = "interface I extends J<<T>() => void> {}", .accepted = false },
        .{ .source = "interface I extends J<A<<T>() => void>> {}", .accepted = true },
        .{ .source = "let x: typeof y<<T>() => void>;", .accepted = false },
        .{ .source = "let x: typeof y< <T>() => void>;", .accepted = true },
        .{ .source = "class C extends f<T> {}", .accepted = true },
        .{ .source = "let x: typeof y<T>;", .accepted = true },
    };

    try test_verdicts_hold(&cases);
}

test "required punctuation in types and mapped type endings are enforced" {
    const cases = [_]TestCase{
        .{ .source = "let f: (x: string) number;", .accepted = false },
        .{ .source = "let f: () any;", .accepted = false },
        .{ .source = "type F = new () A;", .accepted = false },
        .{ .source = "type T = A extends B;", .accepted = false },
        .{ .source = "let x: A<T extends B>;", .accepted = false },
        .{ .source = "type T = A extends B ? C D;", .accepted = false },
        .{ .source = "type T = A extends B ? C\nD;", .accepted = false },
        .{ .source = "type T<U> U;", .accepted = false },
        .{ .source = "type T { a: 1 };", .accepted = false },
        .{ .source = "let x: { [K in T]: X, };", .accepted = false },
        .{ .source = "type M = { readonly [K in keyof T]?: T[K], };", .accepted = false },
        .{ .source = "type M = { -readonly [K in keyof T]+?: T[K], };", .accepted = false },
        .{ .source = "type M = { [K in T]: X\n, };", .accepted = false },
        .{ .source = "type M = { [K in T]: X; };", .accepted = true },
        .{ .source = "type M = { [K in T]: X\n};", .accepted = true },
        .{ .source = "type M = { [K in T]: X };", .accepted = true },
        .{ .source = "let x: { [k: string]: number, };", .accepted = true },
        .{ .source = "let f: (x: string) => number;", .accepted = true },
        .{ .source = "type T = A extends B ? C : D;", .accepted = true },
        .{ .source = "type T<U> = U;", .accepted = true },
    };

    try test_verdicts_hold(&cases);
}

test "missing type names and malformed type operators are rejected" {
    const cases = [_]TestCase{
        .{ .source = "let x: typeof ;", .accepted = false },
        .{ .source = "let x: typeof this.;", .accepted = false },
        .{ .source = "let x: typeof A.;", .accepted = false },
        .{ .source = "let x: typeof a..b;", .accepted = false },
        .{ .source = "type T = typeof | A;", .accepted = false },
        .{ .source = "type T = A extends () => infer ? 1 : 0;", .accepted = false },
        .{ .source = "type T = A extends `${infer }` ? 1 : 0;", .accepted = false },
        .{ .source = "type T = infer | A;", .accepted = false },
        .{ .source = "type T< extends U> = 1;", .accepted = false },
        .{ .source = "function f< extends U>() {}", .accepted = false },
        .{ .source = "function f<T = 1, = 2>() {}", .accepted = false },
        .{ .source = "let x: import(\"a\"). .B;", .accepted = false },
        .{ .source = "let x: typeof import(\"a\").;", .accepted = false },
        .{ .source = "let x: import();", .accepted = false },
        .{ .source = "let x: typeof import();", .accepted = false },
        .{ .source = "let x: import;", .accepted = false },
        .{ .source = "let x: typeof import;", .accepted = false },
        .{ .source = "let x: +1;", .accepted = false },
        .{ .source = "let x: +1n;", .accepted = false },
        .{ .source = "let x: -;", .accepted = false },
        .{ .source = "type T = - | 1;", .accepted = false },
        .{ .source = "let v: unique;", .accepted = false },
        .{ .source = "let v: unique | A;", .accepted = false },
        .{ .source = "let v: unique & A;", .accepted = false },
        .{ .source = "let v: keyof <T>(a: T) => T;", .accepted = false },
        .{ .source = "let v: readonly <T>(a: T) => T;", .accepted = false },
        .{ .source = "let v: keyof () => T;", .accepted = false },
        .{ .source = "let v: readonly new () => T;", .accepted = false },
        .{ .source = "let x: -1;", .accepted = true },
        .{ .source = "let x: - 1;", .accepted = true },
        .{ .source = "let x: -1n;", .accepted = true },
        .{ .source = "const v: unique symbol = Symbol();", .accepted = true },
        .{ .source = "let v: keyof (<T>(a: T) => T);", .accepted = true },
        .{ .source = "let v: readonly (<T>(a: T) => T)[];", .accepted = true },
        .{ .source = "class C extends import.meta<T> {}", .accepted = true },
        .{ .source = "let x: typeof import(\"a\").B;", .accepted = true },
    };

    try test_verdicts_hold(&cases);
}

test "empty type lists are accepted only on interfaces aliases and import types" {
    const cases = [_]TestCase{
        .{ .source = "type T<> = 1;", .accepted = true },
        .{ .source = "interface F<> {}", .accepted = true },
        .{ .source = "interface F< > {}", .accepted = true },
        .{ .source = "interface F</*c*/> {}", .accepted = true },
        .{ .source = "let a: import(\"\")<>;", .accepted = true },
        .{ .source = "let a: import(\"x\").Y<>;", .accepted = true },
        .{ .source = "let a: typeof import(\"x\").Y<>;", .accepted = true },
        .{ .source = "let a: typeof import(\"x\")<>;", .accepted = true },
        .{ .source = "let a: typeof x<>;", .accepted = false },
        .{ .source = "function f<>() {}", .accepted = false },
        .{ .source = "class C<> {}", .accepted = false },
        .{ .source = "let a: A<>;", .accepted = false },
        .{ .source = "f<>();", .accepted = false },
        .{ .source = "interface I { m<>(): void; }", .accepted = false },
        .{ .source = "type F = <>() => void;", .accepted = false },
        .{ .source = "interface F<,> {}", .accepted = false },
        .{ .source = "type T<,> = 1;", .accepted = false },
        .{ .source = "let a: import(\"x\").Y<,>;", .accepted = false },
    };

    try test_verdicts_hold(&cases);
}

test "mapped clauses stay out of classes and interfaces while computed methods pass" {
    const cases = [_]TestCase{
        .{ .source = "interface I { [k](): void }", .accepted = true },
        .{ .source = "interface I { [a in b](): void }", .accepted = false },
        .{ .source = "interface I { [a in b]?(): void }", .accepted = false },
        .{ .source = "interface I { [a in b]<T>(): void }", .accepted = false },
        .{ .source = "interface I { [(a in b)]: number }", .accepted = false },
        .{ .source = "class C { [a in b]() {} }", .accepted = true },
        .{ .source = "class C { [a in b]?(): void }", .accepted = false },
        .{ .source = "class C { get [a in b]() { return 1; } }", .accepted = true },
        .{ .source = "class C { [(a in b)]: number }", .accepted = false },
        .{ .source = "abstract class C { abstract [a in b](): void }", .accepted = false },
        .{ .source = "x = { [a in b]: 1 };", .accepted = true },
        .{ .source = "type T<U extends string> = { [K in U]: number };", .accepted = true },
        .{ .source = "type T = { -readonly [K in U]: V };", .accepted = true },
        .{ .source = "type T = { readonly [K in U]: V };", .accepted = true },
        .{ .source = "class C { [a in b]: number }", .accepted = false },
        .{ .source = "class C { [a in b]; }", .accepted = false },
        .{ .source = "class C { [a in b] }", .accepted = false },
        .{ .source = "class C { static [a in b]: number }", .accepted = false },
        .{ .source = "class C { declare [a in b]: number }", .accepted = false },
        .{ .source = "class C { readonly [a in b]: number }", .accepted = false },
        .{ .source = "interface I { [a in b]: number }", .accepted = false },
        .{ .source = "interface I { [a in b]?: number }", .accepted = false },
        .{ .source = "interface I { readonly [a in b]: number }", .accepted = false },
        .{ .source = "interface I { [a in b] }", .accepted = false },
        .{ .source = "type T = { -readonly [x: string]: number };", .accepted = false },
        .{ .source = "type T = { +readonly [x: string]: number };", .accepted = false },
        .{ .source = "interface I { -readonly [x: string]: number }", .accepted = false },
        .{ .source = "interface I { +readonly [K in U]: V }", .accepted = false },
        .{ .source = "interface I { -readonly [K in U]: V }", .accepted = false },
        .{ .source = "let x: { -readonly [x: string]: number };", .accepted = false },
        .{ .source = "type T = { a: number; [a in b]: number };", .accepted = false },
        .{ .source = "type T = { a: number; [a in b](): void };", .accepted = false },
        .{ .source = "type T = { a: number; [k](): void };", .accepted = true },
    };

    try test_verdicts_hold(&cases);
}

test "asserts parameter predicates and tsx element type arguments match typescript" {
    const cases = [_]TestCase{
        .{ .source = "function f(asserts): asserts is string { return true; }", .accepted = true },
        .{ .source = "let f = (asserts): asserts is string => true;", .accepted = true },
        .{
            .source = "class C { m(asserts): asserts is string { return true; } }",
            .accepted = true,
        },
        .{ .source = "declare function f(asserts: unknown): asserts is string;", .accepted = true },
        .{ .source = "x = { m(asserts): asserts is string { return true; } };", .accepted = true },
        .{ .source = "let x: (asserts) => asserts is string;", .accepted = true },
        .{
            .source = "function f(asserts: unknown): asserts asserts is string {}",
            .accepted = true,
        },
        .{ .source = "function f(asserts: unknown): asserts asserts {}", .accepted = true },
        .{ .source = "function f(x: unknown): asserts x is string {}", .accepted = true },
        .{ .source = "function f(asserts): asserts\nis string {}", .accepted = false },
        .{ .source = "x = <Foo<A | B> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<A & B> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<A[]> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<(A)> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<[A, B]> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<() => void> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<new () => A> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<typeof a> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<1> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<-1> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<`a${B}`> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<A[\"b\"]> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<T extends U ? 1 : 2> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<A extends B ? C : D>></Foo>;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<a-b> />;", .dialect = .tsx, .accepted = false },
        .{ .source = "x = <Foo<a.b-c> />;", .dialect = .tsx, .accepted = false },
        .{ .source = "x = <Foo<if> />;", .dialect = .tsx, .accepted = false },
        .{ .source = "x = <Foo<class> />;", .dialect = .tsx, .accepted = false },
        .{ .source = "x = <Foo<typeof> />;", .dialect = .tsx, .accepted = false },
        .{ .source = "x = <Foo<string> a=\"b\" />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<string>></Foo>;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo.Bar<T> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<A<B>> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<keyof A> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<\"a\"> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<A, B> />;", .dialect = .tsx, .accepted = true },
        .{ .source = "x = <Foo<{ a: 1 }> />;", .dialect = .tsx, .accepted = true },
    };

    try test_verdicts_hold(&cases);
}

test "corpus mutant regressions across type lists assertions and queries stay rejected" {
    const cases = [_]TestCase{
        .{ .source = "const r = new Map< <string, string>([]);", .accepted = false },
        .{
            .source = "Foo<T extends \"true\", B> = { \"true\": Foo<T, Foo<T, B>> }[T];",
            .accepted = false,
        },
        .{ .source = "export type Props<T, U = W> Omit<U, \"y\"> & T;", .accepted = false },
        .{ .source = "type FuncWithTypeParameter = <T, P>() {};", .accepted = false },
        .{
            .source = "export const a: import(\"./a\").T<typeof import(\"./b\"). .t> = 0;",
            .accepted = false,
        },
        .{
            .source = "export const b = (null as any as import(\"pkg\", { with: {} }).);",
            .accepted = false,
        },
        .{ .source = "export function f(x: typeof import(\"./b\").nsy.) {}", .accepted = false },
        .{ .source = "type T2 = typeof import().myFunction<any, { a: 'b' }>;", .accepted = false },
        .{ .source = "type F = <void>() => void;", .accepted = false },
        .{ .source = "new Promise< <void>() => void>(() => {});", .accepted = false },
        .{
            .source = "type H<S extends string> = S extends `${infer }H` ? H : never;",
            .accepted = false,
        },
        .{ .source = "interface I2<T, extends T> {}", .accepted = false },
        .{ .source = "export interface RootConfig<> {}", .accepted = true },
        .{ .source = "export type ConstructorT<> = new (...args: any[]) => T;", .accepted = true },
        .{
            .source = "type Compute<> = { [K in keyof A]: Compute<A[K]>; } & {};",
            .accepted = true,
        },
    };

    try test_verdicts_hold(&cases);
}

fn test_tree_contains_kind(source: []const u8, expected: Kind) !void {
    assert(source.len > 0);
    assert(expected.is_node());

    const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
    const EventsType = @import("../tree.zig").EventsType;
    const Tokens = @import("../tokens.zig");
    const TreeType = @import("../tree.zig").TreeType;
    const gpa = std.testing.allocator;
    const limit = 1 << 9;
    var events: EventsType(Kind) = undefined;

    try events.init(gpa, limit * 4);
    defer events.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, limit);
    defer raw.deinit(gpa);

    var tokens: Tokens = try .init(gpa, limit);
    defer tokens.deinit(gpa);

    var tree: TreeType(Kind) = try .init(gpa, .{
        .diagnostic_count_max = 32,
        .node_count_max = limit,
    });

    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    const lex = @import("lex.zig").lex;

    try lex(source, &tokens, .typescript);

    const raw_of = @import("../raw.zig").raw_of;

    try raw_of(Kind, tokens.slice(), &raw);

    const relex = @import("relex.zig");

    const structure = relex.build(
        parser,
        source,
        .{ .raw = &raw, .tokens = &tokens },
        &events,
        &tree,
        .{ .dialect = .typescript, .goal = .module },
    );

    try std.testing.expectEqual(.complete, structure);
    try std.testing.expectEqual(0, tree.diagnostics.count());

    var found = false;

    for (tree.slice()) |node| {
        if (node.kind == expected) found = true;
    }

    try std.testing.expect(found);
}

test "fixed type productions emit their expected syntax tree node kinds" {
    try test_tree_contains_kind("let x: string.X;", .nested_type_identifier);
    try test_tree_contains_kind("let x: undefined.X;", .nested_type_identifier);
    try test_tree_contains_kind("type T = [function: F];", .required_parameter);
    try test_tree_contains_kind("type T = [void?: number];", .optional_parameter);
    try test_tree_contains_kind("type T = [...in: number[]];", .rest_pattern);
    try test_tree_contains_kind("v = <A>7;", .type_assertion);
    try test_tree_contains_kind("interface I { [k](): void }", .method_signature);
    try test_tree_contains_kind(
        "function f(asserts): asserts is string { return true; }",
        .type_predicate_annotation,
    );
    try test_tree_contains_kind("interface F<> {}", .type_parameters);
    try test_tree_contains_kind("let a: import(\"x\").Y<>;", .type_arguments);
}

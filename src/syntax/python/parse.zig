const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const MalformedReason = @import("lex.zig").MalformedReason;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const confirm = @import("confirm.zig");
const encoding = @import("encoding.zig");
const expression = @import("expression.zig");
const identifier = @import("identifier.zig");
const parse_hint = @import("parse_hint.zig");
const parse_legacy = @import("parse_legacy.zig");
const parse_literals = @import("parse_literals.zig");
const recovery = @import("recovery.zig");
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const Events = EventsType(Kind);
const Frame = expression.Frame;
const Signature = expression.Signature;
const Tree = TreeType(Kind);
const Variant = expression.Variant;
const AliasForm = parse_hint.AliasForm;
const AnnotatedBadTarget = parse_hint.AnnotatedBadTarget;
const BadAssignTarget = parse_hint.BadAssignTarget;
const BinaryInfix = parse_hint.BinaryInfix;
const BinaryOperator = parse_hint.BinaryOperator;
const Block = parse_hint.Block;
const ClassClose = parse_hint.ClassClose;
const Compound = parse_hint.Compound;
const DeleteItem = parse_hint.DeleteItem;
const ElseClause = parse_hint.ElseClause;
const ExceptMix = parse_hint.ExceptMix;
const ExceptTupleAs = parse_hint.ExceptTupleAs;
const Extent = parse_hint.Extent;
const GroupContext = parse_hint.GroupContext;
const If = parse_hint.If;
const LambdaParameterFault = parse_hint.LambdaParameterFault;
const Match = parse_hint.Match;
const Options = expression.Options;
const ParameterFault = parse_hint.ParameterFault;
const Progress = parse_hint.Progress;
const Range = parse_hint.Range;
const Resumed = parse_hint.Resumed;
const StarAfterDoubleStar = parse_hint.StarAfterDoubleStar;
const Statements = parse_hint.Statements;
const Step = parse_hint.Step;
const StrayCase = parse_hint.StrayCase;
const Task = parse_hint.Task;
const Try = parse_hint.Try;
const TypeParamsResult = parse_hint.TypeParamsResult;
const WalrusAction = parse_hint.WalrusAction;
const options_as_target = expression.options_as_target;
const options_as_target_bracketed = expression.options_as_target_bracketed;
const options_assert = expression.options_assert;
const options_del_target = expression.options_del_target;
const options_expression_statement = expression.options_expression_statement;
const options_named = expression.options_named;
const options_named_bracketed = expression.options_named_bracketed;
const options_return = expression.options_return;
const options_single = expression.options_single;
const options_single_bracketed = expression.options_single_bracketed;
const options_starred = expression.options_starred;
const options_starred_bracketed = expression.options_starred_bracketed;
const options_starred_tuple = expression.options_starred_tuple;
const options_subject = expression.options_subject;
const options_target = expression.options_target;
const options_tuple = expression.options_tuple;
const options_valued = expression.options_valued;
const closes_operand = parse_hint.closes_operand;
const compound_of = parse_hint.compound_of;
const has_else = parse_hint.has_else;
const is_alias_follower = parse_hint.is_alias_follower;
const is_augmented = parse_hint.is_augmented;
const is_closer = parse_hint.is_closer;
const is_comma_hint_operand = parse_hint.is_comma_hint_operand;
const is_layout = parse_hint.is_layout;
const is_opener = parse_hint.is_opener;
const is_unary_kind = parse_hint.is_unary_kind;
const pattern_value_owed = parse_hint.pattern_value_owed;

pub const Parser = struct {
    barry_as_flufl: bool,
    confirmation: confirm.Confirmation,
    events: *Events,
    frame_count: u32,
    frames: [expression.depth_max]Frame,
    short_binary_operator_last: u32,
    nesting: u32,
    outcome: Structure,
    position: u32,
    raw: []const Kind,
    rule_error_count: u32,
    significant_next: u32,
    source: []const u8,
    task_count: u32,
    tasks: [task_count_max]Task,
    tokens: []const Token,
    tree: *Tree,
    value_count: u32,
    values: [expression.value_count_max]Checkpoint,
    version: PythonVersion,
    with_empty_comma_diag: u32,

    pub fn build(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        return parser.build_for(source, tokens, raw, events, tree, .py314);
    }

    pub fn build_for(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        version: PythonVersion,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        events.clear();
        tree.clear();
        parser.reset(source, tokens, raw, events, tree, version);

        if (encoding.null_at(source)) |offset| {
            parser.refuse(.{
                .expected = null,
                .found = null,
                .kind = .null_byte,
                .span = .{ .offset = offset, .length = 1 },
            });
        } else {
            parser.build_body();
        }

        assert(parser.task_count == 0);
        assert(parser.nesting == 0);
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        const recorded = parser.outcome;
        const buffered = events.outcome;
        const replayed = events.replay(tree);

        if (recorded != .complete) return recorded;
        if (buffered != .complete) return buffered;
        if (replayed != .complete) return replayed;

        parser.confirmation.confine(&parser.program(), tree);

        return .complete;
    }

    fn build_body(parser: *Parser) void {
        assert(parser.task_count == 0);
        assert(parser.frame_count == 0);

        parser.declaration();

        if (parser.encoding_reject()) |offset| {
            const version = parser.version;

            parser.refuse(parser.confirmation.reject(parser.source, offset, version));

            return;
        }

        parser.run();

        if (!parser.exhausted()) {
            parse_literals.check(
                parser.source,
                parser.tokens,
                parser.raw,
                parser.version,
                parser.tree,
                &parser.outcome,
            );
        }

        if (parser.version == .py38) {
            const kept = parse_hint.filter_ast_38_slice(
                parser.tokens,
                parser.raw,
                parser.tree.diagnostics.slice(),
                detail_ast_38,
            );

            parser.tree.diagnostics.truncate(kept);
        }

        parser.confirmation.settle(&parser.program(), &parser.tree.diagnostics);
    }

    fn program(parser: *const Parser) confirm.Program {
        return .{
            .raw = parser.raw,
            .source = parser.source,
            .tokens = parser.tokens,
            .version = parser.version,
        };
    }

    fn reset(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        version: PythonVersion,
    ) void {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        parser.barry_as_flufl = false;
        parser.confirmation.fault = null;
        parser.events = events;
        parser.frame_count = 0;
        parser.short_binary_operator_last = position_none;
        parser.nesting = 0;
        parser.outcome = .complete;
        parser.position = 0;
        parser.raw = raw;
        parser.rule_error_count = 0;
        parser.source = source;
        parser.task_count = 0;
        parser.tokens = tokens;
        parser.tree = tree;
        parser.value_count = 0;
        parser.version = version;
        parser.with_empty_comma_diag = position_none;
        parser.significant_next = parser.significant_scan(0);
    }

    fn declaration(parser: *Parser) void {
        assert(parser.position == 0);
        assert(parser.outcome == .complete);

        const declared = encoding.declaration_for(parser.source, parser.version);

        const kind: Diagnostic.Kind = switch (declared.codec) {
            .ascii,
            .charmap,
            .chinese,
            .japanese,
            .korean,
            .single_byte,
            .special,
            .utf_8,
            => return,
            .invalid => .encoding_invalid,
            .unsupported => .encoding_unsupported,
        };

        assert(declared.name.length > 0);

        parser.diagnostic_push(.{
            .expected = null,
            .found = null,
            .kind = kind,
            .span = declared.name,
        });
    }

    fn encoding_reject(parser: *const Parser) ?u32 {
        assert(parser.position == 0);
        assert(parser.source.len <= std.math.maxInt(u32));

        const strict = encoding.decodes_strictly(parser.source, parser.version);

        if (!strict) {
            if (!parser.version.at_least(.py314)) return null;
        }

        return encoding.rejected_for(parser.source, parser.version);
    }

    fn refuse(parser: *Parser, diagnostic: Diagnostic) void {
        assert(parser.position == 0);
        assert(diagnostic.span.end() <= parser.source.len);

        parser.diagnostic_push(diagnostic);

        parser.events.start(.module);

        for (0..parser.count()) |_| parser.emit();

        assert(parser.position == parser.count());

        parser.events.finish();
    }

    fn run(parser: *Parser) void {
        assert(parser.position == 0);
        assert(parser.task_count == 0);

        parser.events.start(.module);

        for (0..parser.steps()) |_| {
            if (parser.position >= parser.count()) break;

            const before = parser.position;

            parser.drive(.{ .statements = .{} });

            if (parser.position == before) parser.emit();

            assert(parser.position > before);
            assert(parser.nesting == 0);
        }

        assert(parser.position == parser.count());

        parser.events.finish();
    }

    fn drive(parser: *Parser, task: Task) void {
        assert(parser.task_count == 0);
        assert(task == .statements);

        _ = parser.call(task);

        var resumes: u64 = 0;

        while (parser.task_count > 0) {
            resumes += 1;

            assert(resumes <= resume_count_max);

            const depth = parser.task_count;

            switch (parser.task_resume(&parser.tasks[depth - 1])) {
                .called => assert(parser.task_count == depth + 1),
                .returned => {
                    assert(parser.task_count == depth);

                    parser.task_count -= 1;
                },
            }
        }
    }

    fn call(parser: *Parser, task: Task) Resumed {
        assert(parser.task_count < task_count_max);
        assert(parser.nesting <= nest_depth_max);

        parser.tasks[parser.task_count] = task;
        parser.task_count += 1;

        return .called;
    }

    fn task_resume(parser: *Parser, task: *Task) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());
        assert(task == &parser.tasks[parser.task_count - 1]);

        return switch (task.*) {
            .block => |*state| parser.block_resume(state),
            .compound => |*state| parser.compound_resume(state),
            .else_clause => |*state| parser.else_clause_resume(state),
            .if_statement => |*state| parser.if_resume(state),
            .match_statement => |*state| parser.match_resume(state),
            .statements => |*state| parser.statements_resume(state),
            .stray_case => |*state| parser.stray_case_resume(state),
            .try_statement => |*state| parser.try_resume(state),
        };
    }

    fn statements_resume(parser: *Parser, state: *Statements) Resumed {
        if (state.stage == .statement) assert(state.before <= parser.position);

        if (state.stage == .statement) {
            if (parser.position == state.before) parser.emit();

            state.stage = .loop;
        }

        while (parser.position < parser.count()) {
            state.iteration += 1;

            assert(state.iteration <= parser.steps());

            const before = parser.position;

            parser.skip_trivia();

            const kind = parser.current() orelse break;
            if (kind == .dedent) break;

            if (kind == .newline) {
                parser.bump();

                continue;
            }

            if (parser.statement_open(kind)) |task| {
                state.before = before;
                state.stage = .statement;

                return parser.call(task);
            }

            if (parser.position == before) parser.emit();
        }

        return .returned;
    }

    fn statement_open(parser: *Parser, kind: Kind) ?Task {
        assert(kind.is_token());
        assert(parser.current() == kind);

        switch (kind) {
            .at => return parser.decorated(),
            .async_keyword => return parser.asynchronous(),
            .class_keyword => return compound_of(.class_def),
            .def_keyword => return compound_of(.function_def),
            .for_keyword => return compound_of(.@"for"),
            .if_keyword => return .{ .if_statement = .{} },
            .indent => {
                parser.record(.unexpected_indent);
                parser.recover();

                return null;
            },
            .try_keyword => return .{ .try_statement = .{} },
            .while_keyword => return compound_of(.@"while"),
            .with_keyword => return compound_of(.with),
            else => {},
        }

        if (parser.is_match_header()) return .{ .match_statement = .{} };

        if (parser.version.at_least(.py310)) {
            if (parser.word_at("match")) {
                if (parse_hint.is_failed_match_line(
                    parser.raw,
                    parser.significant(parser.position),
                )) {
                    parser.failed_match_line();

                    return null;
                }
            }
        }

        if (parser.version.at_least(.py315)) {
            if (parser.word_at("case")) {
                switch (parse_hint.validate_case_header_315(
                    parser.source,
                    parser.tokens,
                    parser.raw,
                    parser.significant(parser.position),
                )) {
                    .stray_case => return .{ .stray_case = .{} },
                    .pattern_error => |span| {
                        parser.rule_error_count += 1;
                        parser.record_literal_span(.identifier, span);
                        parser.match_recover();

                        return null;
                    },
                    .not_case => {},
                }
            }
        }

        parser.simple_line();

        return null;
    }

    fn decorated(parser: *Parser) ?Task {
        assert(parser.at(.at));
        assert(parser.frame_count == 0);

        var expression_failed = false;

        for (0..parser.steps()) |_| {
            if (!parser.at(.at)) break;

            parser.events.start(.decorator);
            parser.bump();

            const before_expression = parser.tree.diagnostics.count();

            parser.expression_with(options_named);

            if (parser.tree.diagnostics.count() > before_expression) expression_failed = true;

            parser.expect(.newline, .unexpected_token);

            parser.events.finish();
            parser.skip_trivia();
        }

        const kind = parser.current() orelse .error_token;

        switch (kind) {
            .async_keyword => {
                if (parser.ahead(1) == .def_keyword) return compound_of(.async_function_def);

                parser.stray_async();

                return null;
            },
            .class_keyword => return compound_of(.class_def),
            .def_keyword => return compound_of(.function_def),
            else => {},
        }

        const eof_recent = kind == .error_token and parser.version.at_least(.py310);

        if (eof_recent) {
            if (!expression_failed) {
                const eof = recovery.eof_span(parser.source, parser.version);
                const line_start = recovery.line_start_of(parser.source, eof.offset);

                parser.diagnostic_push(.{
                    .expected = null,
                    .found = null,
                    .kind = .unexpected_token,
                    .span = .{ .offset = line_start, .length = 0 },
                });
            }
        } else {
            parser.record(.unexpected_token);
        }

        parser.recover();

        return null;
    }

    fn asynchronous(parser: *Parser) ?Task {
        assert(parser.at(.async_keyword));
        assert(parser.frame_count == 0);

        const next = parser.ahead(1) orelse .error_token;

        switch (next) {
            .def_keyword => return compound_of(.async_function_def),
            .for_keyword => return compound_of(.async_for),
            .with_keyword => return compound_of(.async_with),
            else => {
                parser.stray_async();

                return null;
            },
        }
    }

    fn stray_async(parser: *Parser) void {
        assert(parser.at(.async_keyword));
        assert(parser.frame_count == 0);

        parser.events.start(.error_node);
        parser.bump();
        parser.record(.unexpected_token);

        while (parser.position < parser.count()) {
            const kind = parser.raw[parser.position];
            if (kind == .dedent) break;

            parser.emit();

            if (kind == .newline) break;
        }

        parser.events.finish();
    }

    fn compound_resume(parser: *Parser, state: *Compound) Resumed {
        assert(state.kind.is_node());
        assert(parser.frame_count == 0);

        switch (state.stage) {
            .start => {
                parser.events.start(state.kind);
                parser.compound_header(state.kind);
                state.stage = .body;

                return parser.call(.{ .block = .{} });
            },
            .body => {
                if (has_else(state.kind)) {
                    state.stage = .alternate;

                    return parser.call(.{ .else_clause = .{} });
                }
            },
            .alternate => assert(has_else(state.kind)),
        }

        parser.events.finish();

        return .returned;
    }

    fn compound_header(parser: *Parser, kind: Kind) void {
        assert(kind.is_node());
        assert(parser.frame_count == 0);

        switch (kind) {
            .async_for, .async_function_def, .async_with => parser.bump(),
            else => {},
        }

        switch (kind) {
            .class_def => parser.class_header(),
            .async_function_def, .function_def => parser.definition_header(),
            .async_for, .@"for" => parser.for_header(),
            .async_with, .with => parser.with_header(),
            .@"while" => {
                parser.bump();
                parser.expression_with(options_named);
            },
            else => unreachable,
        }
    }

    fn class_header(parser: *Parser) void {
        assert(parser.at(.class_keyword));
        assert(parser.frame_count == 0);

        parser.bump();
        parser.expect(.identifier, .expected_identifier);
        _ = parser.type_parameters();

        if (parser.at(.paren_open)) parser.argument_list();
    }

    fn definition_header(parser: *Parser) void {
        assert(parser.at(.def_keyword));
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        parser.bump();
        parser.expect(.identifier, .expected_identifier);

        const bracket_position = parser.significant(parser.position);
        const diag_before_parameters = parser.tree.diagnostics.count();
        const rule_before_parameters = parser.rule_error_count;
        const parameters_result = parser.type_parameters();
        if (parameters_result.had_error) {
            const keep_parameter_rule = parser.version.at_least(.py313) and
                parser.rule_error_count > rule_before_parameters;

            if (!keep_parameter_rule) {
                parser.tree.diagnostics.truncate(diag_before_parameters);
                parser.record_literal_span(
                    .bracket_open,
                    parser.tokens[bracket_position].span(),
                );
            }
        }

        parser.parameters();

        const arrow_position = parser.significant(parser.position);

        if (parser.eat(.arrow)) {
            const diag_before = parser.tree.diagnostics.count();
            const rule_before = parser.rule_error_count;

            parser.expression_with(options_return);

            const keep_rule = parser.version.at_least(.py313) and
                parser.rule_error_count > rule_before;
            const keep_short = parser.short_binary_operator_last != position_none;
            const replace_arrow = parser.version.at_least(.py310) and
                parser.tree.diagnostics.count() > diag_before and !keep_rule and !keep_short;

            if (replace_arrow) {
                parser.tree.diagnostics.truncate(diag_before);
                parser.record_literal_span(.arrow, parser.tokens[arrow_position].span());
            }
        }
    }

    fn stray_case_resume(parser: *Parser, state: *StrayCase) Resumed {
        assert(parser.frame_count == 0);
        assert(parser.version.at_least(.py315));

        switch (state.stage) {
            .start => {
                assert(parser.word_at("case"));

                const case_position = parser.significant(parser.position);
                const colon_position = parser.soft_header("case") orelse return .returned;
                const has_block = parse_hint.block_follows_colon(parser.raw, colon_position);

                parser.events.start(.error_node);

                if (!has_block) {
                    while (parser.position <= colon_position) parser.emit();

                    if (parser.at(.newline)) parser.bump() else parser.skip_trivia();

                    parser.rule_error_count += 1;
                    parser.record(.expected_block);
                    parser.events.finish();

                    return .returned;
                }

                state.diag_before = parser.tree.diagnostics.count();
                state.pattern_position = parser.significant_scan(case_position + 1);
                state.rule_before = parser.rule_error_count;
                state.span = .between(.{
                    .start = parser.tokens[case_position].offset,
                    .stop = parser.tokens[colon_position].end(),
                });

                while (parser.position <= colon_position) parser.emit();

                if (parser.eat(.newline)) {
                    if (parser.eat(.indent)) {
                        state.indented = true;
                        state.stage = .body;

                        return parser.call(.{ .statements = .{} });
                    }
                } else {
                    parser.simple_statement();
                    _ = parser.eat(.newline);
                }

                parser.stray_case_finish(state);

                return .returned;
            },
            .body => {
                if (state.indented) _ = parser.eat(.dedent);

                parser.stray_case_finish(state);

                return .returned;
            },
        }
    }

    fn stray_case_finish(parser: *Parser, state: *const StrayCase) void {
        assert(parser.frame_count == 0);
        assert(state.diag_before <= parser.tree.diagnostics.count());

        parser.events.finish();

        if (parser.tree.diagnostics.count() == state.diag_before) {
            parser.rule_error_count += 1;
            parser.record_literal_span(.identifier, state.span);
        } else if (parser.rule_error_count == state.rule_before) {
            parser.tree.diagnostics.truncate(state.diag_before);

            if (state.pattern_position < parser.count()) {
                parser.record_token(state.pattern_position);
            } else {
                parser.record(.unexpected_token);
            }
        } else {}
    }

    fn for_header(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        parser.bump();

        const target_start = parser.significant(parser.position);
        const diag_before = parser.tree.diagnostics.count();
        const rule_before = parser.rule_error_count;

        parser.expression_with(options_target);

        const target_end = parser.position;

        if (!parser.eat(.in_keyword)) {
            if (parser.short_binary_operator_last != position_none) {
                parser.expression_with(options_tuple);

                return;
            }

            switch (parse_hint.for_header_missing_in_action(&.{
                .diag_before = diag_before,
                .diagnostics = parser.tree.diagnostics.const_slice(),
                .exhausted = parser.exhausted(),
                .raw = parser.raw,
                .rule_changed = parser.rule_error_count > rule_before,
                .significant_next = parser.significant_next,
                .target_end = target_end,
                .target_start = target_start,
                .tokens = parser.tokens,
                .version = parser.version,
            })) {
                .expected_in => parser.record_expected(.expected_in, .in_keyword),
                .invalid_target => |span| parser.record_literal_span(.identifier, span),
                .py39_hit => |hit| {
                    parser.record_literal_span(hit.kind, hit.span);
                    parser.skip_to_colon();

                    return;
                },
            }
        }

        parser.expression_with(options_tuple);
    }

    fn with_header(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        parser.bump();

        const parenthesized = parser.at(.paren_open) and
            parse_hint.with_is_parenthesized(parser.raw, parser.significant(parser.position));

        parser.with_empty_comma_diag = position_none;

        if (parenthesized) parser.bump();

        const item_options = if (parenthesized) options_single_bracketed else options_single;
        const as_options = if (parenthesized) options_as_target_bracketed else options_as_target;

        for (0..parser.steps()) |_| {
            const record_empty_comma = parenthesized and parser.at(.comma) and
                parser.with_empty_comma_diag == position_none;

            if (record_empty_comma) parser.with_empty_comma_diag = parser.tree.diagnostics.count();

            parser.events.start(.with_item);
            parser.expression_with(item_options);

            if (parser.eat(.as_keyword)) parser.expression_with(as_options);

            parser.events.finish();

            const comma_position = parser.significant(parser.position);
            if (!parser.eat(.comma)) break;

            const trailing_colon = parser.version.at_least(.py315) and parser.at(.colon);

            if (parenthesized) {
                if (parser.at(.paren_close)) break;
            } else if (trailing_colon) {
                parser.record_literal_span(.comma, parser.tokens[comma_position].span());

                break;
            } else {}
        }

        if (parenthesized) parser.expect(.paren_close, .unexpected_token);
    }

    fn block_resume(parser: *Parser, state: *Block) Resumed {
        assert(parser.frame_count == 0);
        if (state.stage == .statements) assert(parser.nesting > 0);

        switch (state.stage) {
            .start => {
                const empty_comma_diag = parser.with_empty_comma_diag;

                parser.with_empty_comma_diag = position_none;
                parser.expect(.colon, .expected_colon);

                if (parser.current() == null) {
                    parser.record(.expected_block);

                    return .returned;
                }

                if (!parser.at(.newline)) {
                    parser.events.start(.block);
                    parser.simple_line();
                    parser.events.finish();

                    return .returned;
                }

                parser.bump();

                if (!parser.at(.indent)) {
                    if (empty_comma_diag != position_none) {
                        if (parser.version.at_least(.py310)) {
                            parser.tree.diagnostics.truncate(empty_comma_diag);
                        }
                    }

                    parser.record(.expected_block);

                    return .returned;
                }

                if (empty_comma_diag != position_none) {
                    if (parser.version == .py310) {
                        parser.tree.diagnostics.truncate(empty_comma_diag);
                        parser.record(.unexpected_indent);
                    }
                }

                parser.events.start(.block);
                parser.bump();

                if (parser.descend()) {
                    state.stage = .statements;

                    return parser.call(.{ .statements = .{} });
                }
            },
            .statements => parser.ascend(),
        }

        if (!parser.eat(.dedent)) parser.record(.unexpected_dedent);

        parser.events.finish();

        return .returned;
    }

    fn else_clause_resume(parser: *Parser, state: *ElseClause) Resumed {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        switch (state.stage) {
            .start => {
                parser.skip_trivia();

                if (!parser.at(.else_keyword)) return .returned;

                parser.events.start(.else_clause);
                parser.bump();
                state.stage = .body;

                return parser.call(.{ .block = .{} });
            },
            .body => parser.events.finish(),
        }

        return .returned;
    }

    fn if_resume(parser: *Parser, state: *If) Resumed {
        assert(state.opened <= parser.steps());
        assert(parser.frame_count == 0);

        switch (state.stage) {
            .start => {
                parser.events.start(.@"if");
                parser.bump();
                parser.expression_with(options_named);
                state.stage = .branch;

                return parser.call(.{ .block = .{} });
            },
            .branch => {
                parser.skip_trivia();

                const elif = parser.at(.elif_keyword) and state.opened < parser.steps();

                if (elif) {
                    parser.events.start(.else_clause);
                    parser.events.start(.@"if");
                    parser.bump();
                    parser.expression_with(options_named);
                    state.opened += 1;

                    return parser.call(.{ .block = .{} });
                }

                state.stage = .alternate;

                return parser.call(.{ .else_clause = .{} });
            },
            .alternate => {
                for (0..state.opened) |_| {
                    parser.events.finish();
                    parser.events.finish();
                }

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn try_resume(parser: *Parser, state: *Try) Resumed {
        assert(parser.frame_count == 0);

        stage: switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();

                parser.bump();
                state.stage = .handlers;

                if (parser.version.at_least(.py311)) {
                    if (parser.try_inline_except()) continue :stage .handlers;
                }

                return parser.call(.{ .block = .{} });
            },
            .handler => {
                parser.events.finish();

                continue :stage .handlers;
            },
            .handlers => {
                parser.skip_trivia();

                if (parser.at(.except_keyword)) {
                    state.iteration += 1;

                    assert(state.iteration <= parser.steps());

                    parser.except_header(state);
                    state.stage = .handler;

                    return parser.call(.{ .block = .{} });
                }

                if (state.iteration == 0) {
                    if (parser.at(.else_keyword)) parser.record(.unexpected_token);
                }

                state.stage = .alternate;

                return parser.call(.{ .else_clause = .{} });
            },
            .alternate => {
                parser.skip_trivia();

                if (parser.at(.finally_keyword)) {
                    parser.events.start(.finally_clause);
                    parser.bump();
                    state.stage = .finally;

                    return parser.call(.{ .block = .{} });
                }

                if (state.iteration == 0) parser.record(.expected_block);
            },
            .finally => parser.events.finish(),
        }

        const kind: Kind = if (state.starred) .try_star else .@"try";

        parser.enclose(state.checkpoint.?, kind);

        return .returned;
    }

    fn try_inline_except(parser: *Parser) bool {
        assert(parser.frame_count == 0);
        assert(parser.version.at_least(.py311));

        if (!parser.at(.colon)) return false;
        if (parser.ahead(1) != .except_keyword) return false;

        const colon_position = parser.significant(parser.position);
        var scan = parser.significant_scan(colon_position + 1);
        var depth: u32 = 0;

        while (scan < parser.count()) : (scan += 1) {
            const kind = parser.raw[scan];

            if (is_opener(kind)) {
                depth += 1;

                continue;
            }

            if (is_closer(kind)) {
                depth -|= 1;

                continue;
            }

            if (kind == .newline) break;
            if (kind == .dedent) break;

            if (depth == 0) {
                if (kind == .colon) return false;
            }
        }

        parser.bump();
        parser.events.start(.block);
        parser.events.start(.error_node);
        parser.bump();
        _ = parser.eat(.star);

        if (parser.continues_line()) {
            parser.expression_with(options_tuple);

            if (parser.eat(.as_keyword)) _ = parser.eat(.identifier);
        }

        const newline_position = parser.significant(parser.position);
        const newline_311 = parser.version == .py311 and parser.at(.newline);

        if (newline_311) {
            parser.record_literal_span(
                .newline,
                .{ .offset = parser.tokens[newline_position].offset, .length = 0 },
            );
        } else {
            parser.expect(.colon, .expected_colon);
        }

        parser.skip_line_remainder();
        _ = parser.eat(.newline);
        parser.events.finish();
        parser.events.finish();

        return true;
    }

    fn except_header(parser: *Parser, state: *Try) void {
        assert(parser.at(.except_keyword));
        assert(state.checkpoint != null);

        const except_position = parser.significant(parser.position);

        parser.events.start(.except_handler);
        parser.bump();

        const star_position = parser.significant(parser.position);
        const starred = parser.eat(.star);

        if (starred) state.starred = true else state.plain = true;

        const mix: ExceptMix = .{
            .except_position = except_position,
            .star_position = star_position,
            .starred = starred,
        };
        const mixed = state.starred and state.plain;
        const defer_mix = mixed and parser.version.at_least(.py311);
        const diag_before = parser.tree.diagnostics.count();

        if (mixed) {
            if (!defer_mix) parser.except_mix_record(mix);
        }

        if (parser.at(.colon)) {
            if (defer_mix) {
                parser.except_mix_finish(mix, diag_before, .{
                    .bare_star = starred,
                    .has_colon = true,
                    .header_error = false,
                    .listed = false,
                    .span_first = null,
                });
            } else if (starred) {
                parser.record(.unexpected_token);
            } else {}

            return;
        }

        parser.except_header_body(mix, defer_mix, diag_before);
    }

    fn except_header_body(
        parser: *Parser,
        mix: ExceptMix,
        defer_mix: bool,
        diag_before: u32,
    ) void {
        assert(mix.except_position < parser.count());
        assert(diag_before <= parser.tree.diagnostics.count());

        const held = parser.anchor();

        parser.expression_with(options_single);

        const span_first = parser.checkpoint_unwrapped_span(held);
        const comma_position = parser.significant(parser.position);
        const listed = parser.at(.comma);
        const extras = parser.except_tuple(held);
        const had_as = parser.at(.as_keyword);
        var as_position = position_none;
        var diag_before_as = parser.tree.diagnostics.count();

        if (had_as) {
            as_position = parser.significant(parser.position);
            diag_before_as = parser.tree.diagnostics.count();

            parser.bump();
            parser.except_as_target();
        }

        if (defer_mix) {
            parser.except_mix_finish(mix, diag_before, .{
                .bare_star = false,
                .has_colon = parser.at(.colon),
                .header_error = parser.tree.diagnostics.count() > diag_before,
                .listed = listed,
                .span_first = span_first,
            });

            return;
        }

        if (!had_as) return;
        if (!listed) return;

        const has_colon = parser.tree.diagnostics.count() == diag_before_as and parser.at(.colon);
        const hit = parse_hint.except_tuple_as_hit(
            parser.tokens,
            .{
                .as_position = as_position,
                .comma_position = comma_position,
                .extras = extras,
                .has_colon = has_colon,
                .span_first = span_first,
            },
            parser.emitted_end_last(),
            parser.version,
        );

        parser.record_literal_span(hit.kind, hit.span);
    }

    fn except_mix_finish(
        parser: *Parser,
        mix: ExceptMix,
        diag_before: u32,
        state: parse_hint.ExceptMixState,
    ) void {
        assert(parser.version.at_least(.py311));
        assert(mix.except_position < parser.count());
        assert(diag_before <= parser.tree.diagnostics.count());
        if (state.span_first) |span| assert(span.end() <= parser.source.len);

        switch (parse_hint.except_mix_outcome(state, parser.version)) {
            .mix => parser.except_mix_record(mix),
            .bare_star => parser.record(.unexpected_token),
            .keep => {},
            .star_position => {
                parser.tree.diagnostics.truncate(diag_before);

                if (mix.star_position < parser.count()) {
                    parser.record_token(mix.star_position);
                } else {
                    parser.record(.unexpected_token);
                }
            },
            .expression_first => {
                parser.tree.diagnostics.truncate(diag_before);

                if (state.span_first) |span| {
                    parser.record_literal_span(.comma, span);
                } else {
                    parser.record(.unexpected_token);
                }
            },
        }
    }

    fn except_mix_record(parser: *Parser, mix: ExceptMix) void {
        assert(mix.except_position < parser.count());
        assert(parser.raw[mix.except_position] == .except_keyword);

        if (parse_hint.except_mix_hit(parser.tokens, parser.raw, mix, parser.version)) |hit| {
            parser.record_literal_span(hit.kind, hit.span);
        } else {
            parser.record(.unexpected_token);
        }
    }

    fn except_as_target(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        if (!parser.version.at_least(.py314)) {
            parser.expect(.identifier, .expected_identifier);

            return;
        }

        if (parser.at(.identifier)) {
            const next = parser.ahead(1);
            const simple_name = next == .colon or !parse_hint.is_except_target_continuation(next);

            if (simple_name) {
                parser.bump();

                return;
            }
        }

        const missing = parser.at(.colon) or !parser.continues_line();

        if (missing) {
            parser.record_expected(.expected_identifier, .identifier);

            return;
        }

        const started_name = parser.at(.identifier);
        const start_position = parser.significant(parser.position);
        const target_cp = parser.anchor();

        parser.expression_with(options_single);

        switch (parse_hint.except_as_after_expression(
            parser.raw,
            .{ .at_colon = parser.at(.colon), .started_name = started_name },
            start_position,
            parser.checkpoint_unwrapped_span(target_cp),
        )) {
            .expected_identifier => parser.record_expected(.expected_identifier, .identifier),
            .literal => |span| parser.record_literal_span(.identifier, span),
            .token => |position| parser.record_token(position),
        }
    }

    fn except_tuple(parser: *Parser, checkpoint: Checkpoint) u32 {
        assert(parser.frame_count == 0);
        assert(checkpoint.index <= parser.events.count());

        if (!parser.at(.comma)) return 0;

        var extras: u32 = 0;

        for (0..parser.steps()) |_| {
            if (!parser.eat(.comma)) break;
            if (parser.at(.as_keyword)) break;
            if (parser.at(.colon)) break;

            const before = parser.position;

            parser.expression_with(options_single);

            if (parser.position == before) break;

            extras += 1;
        }

        parser.enclose(checkpoint, .tuple);

        assert(extras <= parser.count());

        return extras;
    }

    fn match_resume(parser: *Parser, state: *Match) Resumed {
        assert(state.iteration <= parser.steps());
        assert(parser.frame_count == 0);

        switch (state.stage) {
            .start => {
                parser.events.start(.match);
                parser.bump();
                parser.expression_with(options_subject);
                parser.expect(.colon, .expected_colon);

                if (!parser.at(.newline)) {
                    parser.record(.expected_block);
                    parser.events.finish();

                    return .returned;
                }

                parser.bump();

                if (!parser.eat(.indent)) {
                    parser.record(.expected_block);
                    parser.events.finish();

                    return .returned;
                }
            },
            .case => {
                parser.events.finish();
                state.cases += 1;
            },
        }

        if (parser.match_case_open(state)) {
            state.stage = .case;

            return parser.call(.{ .block = .{} });
        }

        const caseless = state.cases == 0 and !state.strayed;

        if (caseless) parser.record(.expected_block);
        if (!parser.eat(.dedent)) parser.record(.unexpected_dedent);

        parser.events.finish();

        return .returned;
    }

    fn match_case_open(parser: *Parser, state: *Match) bool {
        assert(parser.frame_count == 0);

        while (parser.position < parser.count()) {
            state.iteration += 1;

            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse return false;
            if (kind == .dedent) return false;

            if (kind == .newline) {
                parser.bump();

                continue;
            }

            const stray = !parser.word_at("case");

            if (stray) {
                parser.record(.unexpected_token);
                parser.match_recover();
                state.strayed = true;

                continue;
            }

            parser.events.start(.match_case);
            parser.bump();
            parser.pattern();

            return true;
        }

        return false;
    }

    fn match_recover(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.position < parser.count());

        const before = parser.position;
        var depth: u32 = 0;

        parser.events.start(.error_node);

        while (parser.position < parser.count()) {
            const kind = parser.raw[parser.position];

            if (kind == .dedent) {
                if (depth == 0) break;
            }

            parser.emit();

            switch (kind) {
                .indent => depth += 1,
                .dedent => {
                    depth -= 1;

                    if (depth == 0) break;
                },
                .newline => if (depth == 0) break,
                else => {},
            }
        }

        parser.events.finish();

        assert(parser.position > before);
    }

    fn simple_line(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        for (0..parser.steps()) |_| {
            const before = parser.position;

            parser.simple_statement();

            if (parser.position == before) parser.record(.unexpected_token);

            if (!parser.eat(.semicolon)) break;

            parser.skip_trivia();

            if (!parser.continues_line()) break;
            if (parser.position == before) break;
        }

        parser.line_terminator();
        _ = parser.eat(.newline);
    }

    fn line_terminator(parser: *Parser) void {
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse return;

        assert(kind.is_token());

        switch (kind) {
            .dedent, .newline => {},
            else => {
                parser.record(.unexpected_token);
                parser.skip_line_remainder();
            },
        }
    }

    fn skip_line_remainder(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.frame_count == 0);

        const kind = parser.current() orelse return;
        if (kind == .dedent) return;
        if (kind == .newline) return;

        parser.events.start(.error_node);

        while (parser.position < parser.count()) {
            const next = parser.raw[parser.position];
            if (next == .dedent) break;
            if (next == .newline) break;

            parser.emit();
        }

        parser.events.finish();
    }

    fn simple_statement(parser: *Parser) void {
        assert(parser.frame_count == 0);

        const kind = parser.current() orelse return;

        assert(kind.is_token());

        switch (kind) {
            .assert_keyword => parser.assert_statement(),
            .break_keyword => parser.wrap(.@"break"),
            .continue_keyword => parser.wrap(.@"continue"),
            .del_keyword => parser.delete_statement(),
            .from_keyword => parser.import_from(),
            .global_keyword => parser.names_statement(.global),
            .import_keyword => parser.import_statement(),
            .nonlocal_keyword => parser.names_statement(.nonlocal),
            .pass_keyword => parser.wrap(.pass),
            .raise_keyword => parser.raise_statement(),
            .return_keyword => parser.return_statement(),
            else => {
                if (parser.is_lazy_import()) return parser.lazy_import();
                if (parser.is_type_alias()) return parser.type_alias();

                parser.assignment();
            },
        }
    }

    fn assert_statement(parser: *Parser) void {
        assert(parser.at(.assert_keyword));
        assert(parser.frame_count == 0);

        parser.events.start(.assert);
        parser.bump();
        parser.expression_with(options_assert);

        if (parser.eat(.comma)) parser.expression_with(options_assert);

        parser.events.finish();
    }

    fn delete_statement(parser: *Parser) void {
        assert(parser.at(.del_keyword));
        assert(parser.frame_count == 0);

        const diag_before = parser.tree.diagnostics.count();
        var items: [target_extent_max]Extent = undefined;
        var item_count: u32 = 0;
        var item_broken = false;
        var short_op = false;

        parser.events.start(.delete);
        parser.bump();

        for (0..parser.steps()) |_| {
            const item_start = parser.significant(parser.position);
            const diag_before_item = parser.tree.diagnostics.count();
            const rule_before_item = parser.rule_error_count;

            parser.expression_with(options_del_target);

            const item_failed = parser.tree.diagnostics.count() > diag_before_item;

            if (item_failed) {
                const trailing_dot = parse_hint.is_trailing_dot_error(
                    parser.raw,
                    parser.tree.diagnostics.const_slice(),
                    .{
                        .diag_before = diag_before_item,
                        .item_start = item_start,
                        .position = parser.position,
                    },
                );

                if (!trailing_dot) item_broken = true;
            }

            if (parser.delete_star_check(.{
                .diag_before = diag_before_item,
                .item_start = item_start,
                .rule_before = rule_before_item,
            })) short_op = true;

            if (item_failed) {
                const found = parser.tree.diagnostics.get(diag_before_item).found;

                if (found == Kind.not_keyword.to_u16()) short_op = true;
            }

            if (parser.short_binary_operator_last != position_none) short_op = true;

            if (!item_broken) {
                if (item_count < target_extent_max) {
                    const item_end = parser.position;

                    items[item_count] = .{ .first = item_start, .last = item_end };
                    item_count += 1;
                }
            }

            if (!parser.eat(.comma)) break;
            if (parser.ends_statement()) break;
        }

        const check_targets = parser.version.at_least(.py39) and !parser.exhausted() and
            !short_op and parser.tree.diagnostics.count() > diag_before;

        if (check_targets) parser.delete_check_targets(items[0..item_count], diag_before);

        parser.events.finish();
    }

    fn delete_check_targets(parser: *Parser, items: []const Extent, diag_before: u32) void {
        assert(items.len <= target_extent_max);
        assert(parser.version.at_least(.py39));
        assert(diag_before < parser.tree.diagnostics.count());

        if (parse_hint.delete_invalid_target_span(
            parser.tokens,
            parser.raw,
            items,
            parser.tree.diagnostics.get(diag_before),
            parser.exhausted(),
            parser.version,
        )) |span| {
            parser.record_literal_span(.identifier, span);
        }
    }

    fn delete_star_check(parser: *Parser, item: DeleteItem) bool {
        assert(item.item_start <= parser.count());
        assert(item.diag_before <= parser.tree.diagnostics.count());
        assert(item.rule_before <= parser.rule_error_count);

        switch (parse_hint.delete_star_action(
            parser.tokens,
            parser.raw,
            item,
            .{
                .diag_count = parser.tree.diagnostics.count(),
                .rule_count = parser.rule_error_count,
            },
            parser.emitted_end_last(),
            parser.version,
        )) {
            .none => return false,
            .record => |span| {
                parser.record_literal_span(.star, span);

                return true;
            },
            .truncate => |span| {
                parser.tree.diagnostics.truncate(item.diag_before);
                parser.record_literal_span(.star, span);

                return true;
            },
        }
    }

    fn ends_statement(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return !parser.continues_line();
    }

    fn names_statement(parser: *Parser, kind: Kind) void {
        assert(kind == .global or kind == .nonlocal);
        assert(parser.frame_count == 0);

        parser.events.start(kind);
        parser.bump();

        for (0..parser.steps()) |_| {
            parser.expect(.identifier, .expected_identifier);

            if (!parser.eat(.comma)) break;
        }

        parser.events.finish();
    }

    fn lazy_import(parser: *Parser) void {
        assert(parser.word_at("lazy"));
        assert(parser.frame_count == 0);

        const after = parser.significant(parser.significant(parser.position) + 1);
        const next = parser.kind_at(after) orelse unreachable;

        switch (next) {
            .import_keyword => parser.import_statement(),
            .from_keyword => parser.import_from(),
            else => unreachable,
        }
    }

    fn import_statement(parser: *Parser) void {
        assert(parser.at(.import_keyword) or parser.word_at("lazy"));
        assert(parser.frame_count == 0);

        const lazy = parser.word_at("lazy");
        const import_position = parser.significant(parser.position);
        const diag_before = parser.tree.diagnostics.count();

        parser.events.start(.import);

        if (lazy) parser.bump();

        parser.bump();

        const has_as = parser.alias_list(.dotted, false);
        const check_from_hint = !lazy and !has_as and parser.version.at_least(.py312) and
            parser.tree.diagnostics.count() == diag_before and parser.at(.from_keyword);

        if (check_from_hint) parser.import_from_hint(import_position);

        parser.events.finish();
    }

    fn import_from_hint(parser: *Parser, import_position: u32) void {
        assert(parser.at(.from_keyword));
        assert(import_position < parser.count());

        if (parser.ahead(1) != .identifier) return;

        parser.bump();
        parser.bump();

        for (0..parser.steps()) |_| {
            if (!parser.at(.dot)) break;
            if (parser.ahead(1) != .identifier) break;

            parser.bump();
            parser.bump();
        }

        var end = parser.emitted_end_last() orelse parser.tokens[import_position].end();

        if (parser.current()) |next| {
            switch (next) {
                .comma, .dedent, .newline, .semicolon => {},
                else => {
                    const position_next = parser.significant(parser.position);
                    const end_next = parser.tokens[position_next].end();

                    if (end_next > 0) end = @max(end, end_next - 1);
                },
            }
        }

        parser.rule_error_count += 1;
        parser.record_literal_span(
            .import_keyword,
            .between(.{ .start = parser.tokens[import_position].offset, .stop = end }),
        );

        while (parser.position < parser.count()) {
            const next = parser.raw[parser.position];
            const ends = next == .dedent or next == .newline or next == .semicolon;
            if (ends) break;

            parser.emit();
        }
    }

    fn import_from(parser: *Parser) void {
        assert(parser.at(.from_keyword) or parser.word_at("lazy"));
        assert(parser.frame_count == 0);

        parser.events.start(.import_from);

        const lazy = parser.word_at("lazy");

        if (lazy) parser.bump();

        parser.bump();

        const future_module = parser.module_path();
        const future = !lazy and future_module and parser.at(.import_keyword);

        parser.expect(.import_keyword, .expected_import);

        const parenthesized = parser.eat(.paren_open);

        _ = parser.alias_list(if (parenthesized) .enclosed else .bare, future);

        if (parenthesized) parser.expect(.paren_close, .unexpected_token);

        parser.events.finish();
    }

    fn module_path(parser: *Parser) bool {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        var relative = false;

        for (0..parser.steps()) |_| {
            const kind = parser.current() orelse break;

            switch (kind) {
                .dot, .ellipsis => {},
                else => break,
            }

            parser.bump();
            relative = true;
        }

        if (!parser.at(.identifier)) {
            if (!relative) parser.record(.expected_identifier);

            return false;
        }

        const future_root = !relative and parser.identifier_at("__future__");

        parser.bump();

        var dotted_path = false;

        for (0..parser.steps()) |_| {
            if (!parser.eat(.dot)) break;

            dotted_path = true;
            parser.expect(.identifier, .expected_identifier);
        }

        return future_root and !dotted_path;
    }

    fn alias_list(parser: *Parser, form: AliasForm, future: bool) bool {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        var produced = false;
        var has_as = false;
        defer if (!produced) parser.record(.expected_identifier);

        for (0..parser.steps()) |index| {
            parser.skip_trivia();

            const kind = parser.current() orelse break;

            if (kind != .identifier) {
                if (kind != .star) break;

                const lone = form == .bare and index == 0;

                if (!lone) parser.record(.unexpected_token);
            }

            const flufl = future and parser.version.at_least(.py312) and kind == .identifier and
                parser.identifier_at("barry_as_FLUFL");

            produced = true;

            parser.events.start(.alias);
            parser.bump();

            const alias_dotted = parser.alias_dotted_tail(form);
            const activates_flufl = flufl and !alias_dotted;

            if (activates_flufl) parser.barry_as_flufl = true;

            if (parser.at(.as_keyword)) {
                if (kind == .star) parser.record(.unexpected_token);

                has_as = true;
                parser.bump();
                parser.alias_as_target(form);
            }

            parser.events.finish();

            if (kind == .star) {
                if (parser.at(.comma)) parser.record(.unexpected_token);
            }

            if (!parser.eat(.comma)) break;

            if (form != .enclosed) {
                if (parser.ends_statement()) {
                    parser.record(.unexpected_token);

                    break;
                }
            }
        }

        return has_as;
    }

    fn alias_dotted_tail(parser: *Parser, form: AliasForm) bool {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        var has_dot = false;

        for (0..parser.steps()) |_| {
            if (!parser.at(.dot)) break;
            if (form != .dotted) parser.record(.unexpected_token);

            has_dot = true;
            parser.bump();
            parser.expect(.identifier, .expected_identifier);
        }

        return has_dot;
    }

    fn alias_as_target(parser: *Parser, form: AliasForm) void {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        if (!parser.version.at_least(.py314)) {
            parser.expect(.identifier, .expected_identifier);

            return;
        }

        if (parser.at(.identifier)) {
            if (is_alias_follower(parser.ahead(1), form)) {
                parser.bump();

                return;
            }
        }

        const empty = !parser.continues_line() or parser.at(.comma) or
            (form == .enclosed and parser.at(.paren_close));

        if (empty) {
            parser.record_expected(.expected_identifier, .identifier);

            return;
        }

        const target_cp = parser.anchor();

        parser.expression_with(options_single);

        const first = parser.checkpoint_unwrapped_span(target_cp);

        if (form == .enclosed) {
            const comma_operand = if (parser.current()) |kind|
                is_comma_hint_operand(kind)
            else
                false;

            if (comma_operand) {
                if (first) |span| {
                    const second_end = parser.scan_expression_end(
                        parser.significant(parser.position),
                    );

                    parser.record_literal_span(
                        .identifier,
                        .between(
                            .{
                                .start = span.offset,
                                .stop = second_end,
                            },
                        ),
                    );

                    return;
                }
            }
        }

        if (first) |span| {
            parser.record_literal_span(.identifier, span);
        } else {
            parser.record_expected(.expected_identifier, .identifier);
        }
    }

    fn raise_statement(parser: *Parser) void {
        assert(parser.at(.raise_keyword));
        assert(parser.frame_count == 0);

        const raise_position = parser.significant(parser.position);

        parser.events.start(.raise);
        parser.bump();

        if (parser.version.at_least(.py315)) {
            if (parser.at(.from_keyword)) {
                const from_position = parser.significant(parser.position);
                const span: Span = .between(.{
                    .start = parser.tokens[raise_position].offset,
                    .stop = parser.tokens[from_position].end(),
                });

                parser.record_literal_span(.from_keyword, span);
                parser.bump();

                if (parser.continues_line()) parser.expression_with(options_single);

                parser.events.finish();

                return;
            }
        }

        if (parser.continues_line()) {
            parser.expression_with(options_single);

            const from_position = parser.significant(parser.position);

            if (parser.eat(.from_keyword)) {
                const missing_315 = parser.version.at_least(.py315) and
                    (!parser.continues_line() or parser.at(.star) or parser.at(.star_star));

                if (missing_315) {
                    parser.record_literal_span(.from_keyword, parser.tokens[from_position].span());

                    if (parser.continues_line()) parser.expression_with(options_starred);
                } else {
                    parser.expression_with(options_single);
                }
            }
        }

        parser.events.finish();
    }

    fn return_statement(parser: *Parser) void {
        assert(parser.at(.return_keyword));
        assert(parser.frame_count == 0);

        parser.events.start(.@"return");
        parser.bump();

        if (parser.continues_line()) parser.expression_with(options_tuple);

        parser.events.finish();
    }

    fn continues_line(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse return false;

        assert(kind.is_token());

        return switch (kind) {
            .dedent, .newline, .semicolon => false,
            else => true,
        };
    }

    fn assignment(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        const outline = parser.shape();

        if (!parser.at(.yield_keyword)) {
            const assign = outline.assign orelse position_none;

            if (outline.annotation) |annotation| {
                const augmented_position = outline.augmented orelse position_none;
                const before_operations = annotation < assign and annotation < augmented_position;

                if (before_operations) {
                    const start = parser.significant(parser.position);
                    return parser.annotated(.{ .end = annotation, .start = start });
                }
            }

            if (outline.augmented) |augmented| {
                if (assign > augmented) return parser.augmented_assign(augmented);
            }
        }

        if (outline.assign != null) {
            parser.assign_chain();

            return;
        }

        const statement_start = parser.significant(parser.position);
        const diag_before = parser.tree.diagnostics.count();

        parser.events.start(.expr);
        parser.expression_with(options_expression_statement);

        if (parser.version == .py39) {
            parser.tuple_juxta_39(
                .{ .diag_before = diag_before, .start = statement_start },
                .newline,
            );
        }

        if (parser.version.at_least(.py310)) {
            parser.expression_statement_juxtaposed_310(.{
                .diag_before = diag_before,
                .statement_start = statement_start,
            });
        }

        parser.events.finish();
    }

    fn expression_statement_juxtaposed_310(
        parser: *Parser,
        options: struct { diag_before: u32, statement_start: u32 },
    ) void {
        assert(parser.version.at_least(.py310));
        assert(options.statement_start <= parser.position);
        assert(options.diag_before <= parser.tree.diagnostics.count());

        if (parser.tree.diagnostics.count() > options.diag_before) return;
        if (parser.ends_statement()) return;

        const gap_position = parser.significant(parser.position);
        const gap_kind = parser.kind_at(gap_position) orelse return;
        if (!parse_hint.is_juxta_tail_start(gap_kind)) return;

        const soft_lead = parse_hint.is_soft_juxta_lead(
            parser.source,
            parser.tokens,
            parser.raw,
            .{ .gap_position = gap_position, .start = options.statement_start },
            parser.version,
        );

        const diag_tail = parser.tree.diagnostics.count();
        const rule_tail = parser.rule_error_count;

        parser.expression_with(options_starred_tuple);

        switch (parse_hint.juxta_310_action(&.{
            .diag_tail = diag_tail,
            .diagnostics = parser.tree.diagnostics.const_slice(),
            .gap_position = gap_position,
            .raw = parser.raw,
            .rule_changed = parser.rule_error_count > rule_tail,
            .soft_lead = soft_lead,
            .source = parser.source,
            .tail_end = parser.position,
            .tokens = parser.tokens,
            .version = parser.version,
        })) {
            .none => {},
            .record_span_314 => |hit| {
                if (hit.truncate) {
                    parser.tree.diagnostics.truncate(diag_tail);
                    parser.rule_error_count = rule_tail;
                }

                const juxtaposed = recovery.detail_juxta_314;

                parser.record_literal_span_detail(.string_plain, hit.span, juxtaposed);
            },
            .record_gap => |hit| {
                if (hit.truncate) {
                    parser.tree.diagnostics.truncate(diag_tail);
                    parser.rule_error_count = rule_tail;
                }

                parser.record_token(gap_position);
            },
        }
    }

    fn augmented_assign(parser: *Parser, augmented: u32) void {
        assert(parser.frame_count == 0);
        assert(augmented < parser.count());

        const start = parser.significant(parser.position);
        const target_cp = parser.anchor();
        const diag_before_target = parser.tree.diagnostics.count();
        var target_options = options_starred_tuple;

        target_options.expression_statement = true;

        parser.events.start(.aug_assign);
        parser.expression_with(target_options);

        const target_ok = parser.tree.diagnostics.count() == diag_before_target;
        const target_span_full = parser.checkpoint_span(target_cp);
        const target_span_unwrapped = parser.checkpoint_unwrapped_span(target_cp);
        const operator_position = parser.significant(parser.position);
        const at_aug = operator_position < parser.count() and
            is_augmented(parser.raw[operator_position]);
        const target_valid = !at_aug or
            parse_hint.single_target(parser.raw, .{ .end = operator_position, .start = start });

        if (at_aug) parser.bump() else parser.record(.unexpected_token);

        const diag_before_rhs = parser.tree.diagnostics.count();
        const rule_before_rhs = parser.rule_error_count;

        parser.expression_with(options_valued);

        const bad_target = target_ok and at_aug and !target_valid;

        if (bad_target) {
            const rhs_failed = parser.tree.diagnostics.count() > diag_before_rhs;
            const tail_ok = parser.version.at_least(.py39) or parser.ends_statement();
            const chosen = if (parser.version.at_least(.py39))
                target_span_unwrapped
            else
                target_span_full;

            parser.record_bad_assign_target(.{
                .diag_before_rhs = diag_before_rhs,
                .operator_position = operator_position,
                .rhs_failed = rhs_failed,
                .rule_before_rhs = rule_before_rhs,
                .tail_ok = tail_ok,
                .target_span = chosen,
            });

            const skip_tail = parser.version.at_least(.py39) and
                !rhs_failed and !parser.ends_statement();

            if (skip_tail) parser.skip_line_remainder();
        }

        parser.events.finish();
    }

    fn assign_chain(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        const statement_start = parser.significant(parser.position);
        const diag_before = parser.tree.diagnostics.count();
        const rule_before = parser.rule_error_count;
        var targets: [target_extent_max]Extent = undefined;
        var target_count: u32 = 0;
        var chain_broken = false;
        var rhs_start = statement_start;

        parser.events.start(.assign);

        for (0..parser.steps()) |_| {
            const lhs_start = parser.significant(parser.position);
            const diag_before_lhs = parser.tree.diagnostics.count();

            const lhs_options = if (target_count == 0)
                options_expression_statement
            else
                options_valued;

            rhs_start = lhs_start;
            parser.expression_with(lhs_options);

            const lhs_end = parser.position;
            if (!parser.at(.equal)) break;

            if (parser.tree.diagnostics.count() > diag_before_lhs) chain_broken = true;

            const yield_38 = parser.version == .py38 and target_count == 0 and
                lhs_start < lhs_end and parser.raw[lhs_start] == .yield_keyword;

            if (yield_38) parser.record(.unexpected_token);

            if (!chain_broken) {
                if (target_count < target_extent_max) {
                    targets[target_count] = .{ .first = lhs_start, .last = lhs_end };
                    target_count += 1;
                }
            }

            parser.bump();
        }

        if (parser.version == .py39) {
            if (target_count == 0) parser.tuple_juxta_39(
                .{ .diag_before = diag_before, .start = statement_start },
                .equal,
            );
        }

        if (parser.version.at_least(.py39)) {
            if (!parser.exhausted()) {
                parser.assign_chain_hints(
                    targets[0..target_count],
                    .{ .end = parser.position, .start = statement_start },
                    .{
                        .diag_before = diag_before,
                        .rhs_start = rhs_start,
                        .rule_before = rule_before,
                    },
                    chain_broken,
                );
            }
        }

        parser.events.finish();
    }

    fn assign_chain_hints(
        parser: *Parser,
        targets: []const Extent,
        range: Range,
        options: struct { diag_before: u32, rhs_start: u32, rule_before: u32 },
        chain_broken: bool,
    ) void {
        assert(targets.len <= target_extent_max);
        assert(range.start <= range.end);
        assert(range.end <= parser.count());
        assert(options.rhs_start <= parser.count());
        assert(options.diag_before <= parser.tree.diagnostics.count());
        assert(options.rule_before <= parser.rule_error_count);

        switch (parse_hint.assign_chain_action(&.{
            .chain_broken = chain_broken,
            .diag_before = options.diag_before,
            .diagnostics = parser.tree.diagnostics.const_slice(),
            .exhausted = parser.exhausted(),
            .range = range,
            .raw = parser.raw,
            .rhs_start = options.rhs_start,
            .rule_changed = parser.rule_error_count > options.rule_before,
            .targets = targets,
            .tokens = parser.tokens,
            .version = parser.version,
        })) {
            .none => {},
            .bad => |span| parser.record_literal_span(.identifier, span),
            .hint => |span| {
                parser.rule_error_count += 1;
                parser.record_literal_span(.equal, span);
            },
        }
    }

    fn annotated(parser: *Parser, range: Range) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);
        assert(range.start <= range.end);
        assert(range.end <= parser.count());

        const start = range.start;
        const comma_position = parse_hint.outer_comma_first(parser.raw, range);
        const bare_star = comma_position == null and start < parser.count() and
            parser.raw[start] == .star;
        const target_cp = parser.anchor();
        const diag_before_target = parser.tree.diagnostics.count();

        parser.events.start(.ann_assign);
        parser.expression_with(.{
            .expression_statement = true,
            .no_in = false,
            .tuple = comma_position != null,
            .unpacks = comma_position != null or bare_star,
        });

        const target_ok = parser.tree.diagnostics.count() == diag_before_target;
        const target_span = if (parser.version.at_least(.py39))
            parser.checkpoint_unwrapped_span(target_cp)
        else
            parser.checkpoint_span(target_cp);
        const extra_start = parser.annotated_juxta(target_ok, comma_position);
        const colon_position = parser.significant(parser.position);
        const at_colon = parser.at(.colon);

        if (parser.annotated_juxta_abort(extra_start, .{
            .at_colon = at_colon,
            .colon_position = colon_position,
            .diag_before = diag_before_target,
            .start = start,
            .target_ok = target_ok,
        })) return;

        parser.expect(.colon, .expected_colon);

        const after_colon_position = parser.position;
        const diag_before_ann = parser.tree.diagnostics.count();
        const rule_before_ann = parser.rule_error_count;

        parser.expression_with(options_single);

        const ann_failed = parser.tree.diagnostics.count() > diag_before_ann;

        if (parser.annotated_empty_juxta(extra_start, ann_failed, .{
            .after_colon_position = after_colon_position,
            .diag_before_ann = diag_before_ann,
        })) return;

        parser.annotated_tail(target_ok and at_colon, &.{
            .ann_failed = ann_failed and extra_start == null,
            .bare_star = bare_star,
            .colon_position = colon_position,
            .comma_position = comma_position,
            .diag_before_ann = diag_before_ann,
            .rule_before_ann = rule_before_ann,
            .start = start,
            .target_span = target_span,
            .value_failed = false,
        });
    }

    fn annotated_tail(parser: *Parser, check_target: bool, target: *const AnnotatedBadTarget) void {
        assert(target.start <= target.colon_position);
        assert(parser.frame_count == 0);

        const diag_before_value = parser.tree.diagnostics.count();

        if (parser.eat(.equal)) parser.expression_with(options_valued);

        if (check_target) {
            const valid = !target.bare_star and target.comma_position == null and
                parse_hint.annotation_target(
                    parser.raw,
                    .{ .end = target.colon_position, .start = target.start },
                    parser.version,
                );

            if (!valid) {
                var information = target.*;

                information.value_failed = parser.tree.diagnostics.count() > diag_before_value;
                parser.annotated_bad_target(&information);
            }
        }

        parser.events.finish();
    }

    fn annotated_empty_juxta(
        parser: *Parser,
        extra_start: ?u32,
        ann_failed: bool,
        options: struct { after_colon_position: u32, diag_before_ann: u32 },
    ) bool {
        assert(options.after_colon_position <= parser.position);
        assert(options.diag_before_ann <= parser.tree.diagnostics.count());
        if (extra_start) |juxta_check| assert(juxta_check < parser.count());

        if (extra_start == null) return false;
        if (!ann_failed) return false;

        const ann_start = parser.significant_scan(options.after_colon_position);
        const diag_first = parser.tree.diagnostics.get(options.diag_before_ann);
        const failed_at_start = ann_start >= parser.count() or
            diag_first.span.offset <= parser.tokens[ann_start].offset;
        if (!failed_at_start) return false;

        if (parser.version.at_least(.py310)) {
            parser.tree.diagnostics.truncate(options.diag_before_ann);
            parser.record_token(extra_start.?);
        }

        parser.events.finish();

        return true;
    }

    fn annotated_juxta_abort(parser: *Parser, extra_start: ?u32, options: struct {
        at_colon: bool,
        colon_position: u32,
        diag_before: u32,
        start: u32,
        target_ok: bool,
    }) bool {
        assert(options.diag_before <= parser.tree.diagnostics.count());
        assert(parser.frame_count == 0);
        assert(options.start <= options.colon_position);
        if (extra_start) |juxta_check| assert(juxta_check < parser.count());

        if (options.at_colon) return false;

        if (extra_start) |juxta_position| {
            if (parser.version.at_least(.py310)) {
                parser.tree.diagnostics.truncate(options.diag_before);
                parser.record_token(juxta_position);
            }

            parser.skip_line_remainder();
            parser.events.finish();

            return true;
        }

        const soft_juxta = options.target_ok and parser.version.at_least(.py310) and
            parse_hint.is_soft_juxta_lead(
                parser.source,
                parser.tokens,
                parser.raw,
                .{ .gap_position = options.colon_position, .start = options.start },
                parser.version,
            );
        if (!soft_juxta) return false;

        parser.expression_statement_juxtaposed_310(.{
            .diag_before = options.diag_before,
            .statement_start = options.start,
        });

        parser.events.finish();

        return true;
    }

    fn annotated_bad_target(parser: *Parser, target: *const AnnotatedBadTarget) void {
        assert(target.start <= target.colon_position);
        assert(target.colon_position < parser.count());

        parser.apply_bad_assign_action(parse_hint.annotated_bad_target_action(
            parser.tokens,
            parser.raw,
            target,
            parser.rule_error_count,
            parser.version,
        ));
    }

    fn record_bad_assign_target(parser: *Parser, target: BadAssignTarget) void {
        assert(target.operator_position < parser.count());
        assert(target.diag_before_rhs <= parser.tree.diagnostics.count());

        parser.apply_bad_assign_action(parse_hint.bad_assign_target_action(
            parser.tokens,
            parser.raw,
            target,
            parser.rule_error_count,
            parser.version,
        ));
    }

    fn apply_bad_assign_action(parser: *Parser, action: parse_hint.BadAssignAction) void {
        assert(parser.tokens.len == parser.raw.len);
        assert(parser.position <= parser.count());

        switch (action) {
            .none => {},
            .ast_38 => |hit| parser.record_ast_38_span(hit.kind, hit.span),
            .truncate => |cut| {
                parser.tree.diagnostics.truncate(cut.diag_cut);
                parser.record_literal_span(cut.hit.kind, cut.hit.span);
            },
        }
    }

    fn type_alias(parser: *Parser) void {
        assert(parser.at(.identifier));
        assert(parser.frame_count == 0);

        parser.events.start(.type_alias);
        parser.bump();
        parser.wrap(.name_node);

        const diag_before_parameters = parser.tree.diagnostics.count();
        const parameters_result = parser.type_parameters();

        if (parser.version.at_least(.py312)) {
            const alias_failed = parameters_result.had_error or
                (parser.version.at_least(.py314) and parameters_result.had_star_bound);

            if (alias_failed) {
                if (parameters_result.subscript_equal_first) |span| {
                    parser.tree.diagnostics.truncate(diag_before_parameters);
                    parser.rule_error_count += 1;
                    parser.record_literal_span(.equal, span);
                } else if (parser.version == .py312) {
                    if (parameters_result.default_equal_first) |span| {
                        parser.tree.diagnostics.truncate(diag_before_parameters);
                        parser.record_literal_span(.equal, span);
                    }
                } else {}
            }
        }

        if (parser.eat(.equal)) {
            parser.expression_with(options_single);
        } else {
            if (!parameters_result.had_error) parser.type_alias_missing_equal();

            parser.skip_line_remainder();
        }

        parser.events.finish();
    }

    fn type_alias_missing_equal(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(!parser.at(.equal));

        const try_tail = parser.version.at_least(.py312) and
            (parser.at(.paren_open) or parser.at(.comma));

        if (try_tail) {
            const error_position = parser.significant(parser.position);
            const diag_before = parser.tree.diagnostics.count();
            const rule_before = parser.rule_error_count;

            if (parser.eat(.comma)) {
                parser.expression_with(options_starred_tuple);
            } else {
                parser.expression_with(options_single);
            }

            if (parser.rule_error_count > rule_before) return;

            parser.tree.diagnostics.truncate(diag_before);
            parser.record_literal_span(.equal, parser.tokens[error_position].span());

            return;
        }

        parser.record_expected(.expected_equal, .equal);
    }

    fn recover(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        parser.events.start(.error_node);

        const before = parser.position;

        while (parser.position < parser.count()) {
            const kind = parser.raw[parser.position];
            if (kind == .dedent) break;

            parser.emit();

            if (kind == .newline) break;
        }

        if (parser.position == before) parser.emit();

        parser.events.finish();
    }

    fn argument_list(parser: *Parser) void {
        assert(parser.at(.paren_open));
        assert(parser.frame_count == 0);

        parser.bump();

        const position_first = parser.significant(parser.position);
        const offset_first = if (position_first < parser.count())
            parser.tokens[position_first].offset
        else
            @as(u32, @intCast(parser.source.len));
        var close: ClassClose = .{
            .argument_count = 0,
            .offset_last = offset_first,
            .positional = false,
        };
        var state: ArgumentListState = .{ .position_first = position_first };

        for (0..parser.steps()) |_| {
            parser.skip_trivia();

            if (parser.at(.paren_close)) break;

            const kind = parser.current() orelse break;

            parser.argument_list_step(kind, &close, &state);

            const comma_next = parser.significant(parser.position);
            if (!parser.eat(.comma)) break;

            close.argument_count += 1;
            state.comma_position = comma_next;
        }

        if (!parser.eat(.paren_close)) parser.argument_list_close(close);
    }

    fn argument_list_step(
        parser: *Parser,
        kind: Kind,
        close: *ClassClose,
        state: *ArgumentListState,
    ) void {
        assert(kind.is_token());
        assert(parser.frame_count == 0);

        const argument_position = parser.significant(parser.position);
        const named = kind == .identifier and parser.ahead(1) == .equal;
        const positional = kind != .star and kind != .star_star and !named;
        const follows = positional and (state.keywords or state.unpacked);
        const star_after = kind == .star and state.unpacked;

        const track_position = follows and parser.version.at_least(.py310) and
            !state.positional_seen;

        const diag_before_position = parser.tree.diagnostics.count();
        const rule_before_position = parser.rule_error_count;

        close.offset_last = parser.tokens[argument_position].offset;
        close.positional = positional;

        if (follows) {
            if (!parser.version.at_least(.py310)) parser.record_positional_after_keyword();
        } else if (star_after) {
            parser.record_star_after_double_star(.{
                .comma_position = state.comma_position,
                .keyword_position_first = state.keyword_position_first,
                .star_position = argument_position,
            });
        } else {}

        const is_keyword = named or kind == .star_star;

        if (is_keyword) {
            if (state.keyword_position_first == position_none) {
                state.keyword_position_first = argument_position;
            }
        }

        state.keywords = state.keywords or named;
        state.unpacked = state.unpacked or kind == .star_star;

        parser.argument_item(
            kind,
            .{
                .argument_count = close.argument_count,
                .position_first = state.position_first,
                .star_position = argument_position,
            },
            follows and !state.positional_seen,
        );

        if (track_position) {
            parser.finish_class_positional(
                .{
                    .argument_start = argument_position,
                    .diag_before = diag_before_position,
                    .rule_before = rule_before_position,
                },
                &state.positional_seen,
            );
        }
    }

    fn finish_class_positional(
        parser: *Parser,
        options: struct { argument_start: u32, diag_before: u32, rule_before: u32 },
        positional_seen: *bool,
    ) void {
        assert(parser.version.at_least(.py310));
        assert(options.argument_start < parser.count());
        assert(options.diag_before <= parser.tree.diagnostics.count());

        if (parser.rule_error_count > options.rule_before) {
            positional_seen.* = true;

            return;
        }

        if (parser.tree.diagnostics.count() <= options.diag_before) {
            positional_seen.* = true;
            parser.record_positional_after_keyword();

            return;
        }

        const diag_first = parser.tree.diagnostics.get(options.diag_before);

        if (parse_hint.bad_positional_target(
            parser.tokens,
            parser.raw,
            options.argument_start,
            false,
            diag_first,
        )) |target_position| {
            parser.tree.diagnostics.truncate(options.diag_before);
            parser.record_token(target_position);

            return;
        }

        positional_seen.* = true;
    }

    fn argument_item(
        parser: *Parser,
        kind: Kind,
        options: struct { argument_count: u32, position_first: u32, star_position: u32 },
        after_keyword: bool,
    ) void {
        assert(kind.is_token());
        assert(options.star_position < parser.count());
        assert(options.position_first <= parser.count());

        const diag_before = parser.tree.diagnostics.count();
        const rule_before = parser.rule_error_count;

        parser.argument(after_keyword);

        if (kind != .star) return;
        if (parser.version != .py310) return;
        if (options.argument_count == 0) return;
        if (parser.rule_error_count > rule_before) return;
        if (parser.tree.diagnostics.count() <= diag_before) return;

        const after_star = parser.significant_scan(options.star_position + 1);
        const diag_first = parser.tree.diagnostics.get(diag_before);

        const failed_direct = after_star >= parser.count() or
            !parse_hint.has_valid_expression_prefix(parser.tokens, parser.raw, .{
                .limit_offset = diag_first.span.offset,
                .start = after_star,
            });

        if (failed_direct) {
            parser.tree.diagnostics.truncate(diag_before);
            parser.record_token(options.position_first);
        }
    }

    fn argument_list_close(parser: *Parser, close: ClassClose) void {
        assert(close.offset_last <= parser.source.len);
        assert(parser.frame_count == 0);

        const has_for = parser.at(.for_keyword) or
            (parser.at(.async_keyword) and parser.ahead(1) == .for_keyword);

        if (has_for) {
            if (parser.argument_list_close_for(close)) return;
        }

        parser.record_expected(.unexpected_token, .paren_close);
    }

    fn argument_list_close_for(parser: *Parser, close: ClassClose) bool {
        assert(close.offset_last <= parser.source.len);
        assert(parser.frame_count == 0);

        const hit = parse_hint.argument_list_close_for_hit(
            parser.source,
            parser.tokens,
            parser.raw,
            .{ .for_position = parser.significant(parser.position), .position = parser.position },
            close,
            parser.version,
        ) orelse return false;

        if (hit.ast_38) {
            parser.record_ast_38_span(hit.kind, hit.span);
        } else {
            parser.record_literal_span(hit.kind, hit.span);
        }

        parser.skip_past_closer(.paren_close);

        return true;
    }

    fn record_positional_after_keyword(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        if (parser.version == .py38) {
            parser.record_ast_38_here();

            return;
        }

        if (parse_hint.positional_after_keyword_span(
            parser.tokens,
            parser.raw,
            .{
                .significant_next = parser.significant_next,
                .source_length = @intCast(parser.source.len),
            },
            parser.version,
        )) |span| {
            parser.rule_error_count += 1;
            parser.record_literal_span(.paren_close, span);
        }
    }

    fn record_star_after_double_star(parser: *Parser, fault: StarAfterDoubleStar) void {
        assert(fault.star_position < parser.count());
        assert(parser.raw[fault.star_position] == .star);

        const next = parser.ahead(1);
        const bare_star = next == null or next == .paren_close or next == .comma;
        const skip_bare = bare_star and
            (parser.version == .py38 or parser.version.at_least(.py311));
        if (skip_bare) return;

        if (parse_hint.star_after_double_star_hit(
            parser.source,
            parser.tokens,
            parser.raw,
            fault,
            parser.version,
        )) |hit| {
            parser.record_literal_span(hit.kind, hit.span);

            return;
        }

        if (parser.version == .py38) {
            parser.record_ast_38_here();

            return;
        }

        parser.record(.unexpected_token);
    }

    fn argument(parser: *Parser, after_keyword: bool) void {
        assert(parser.frame_count == 0);
        assert(parser.current() != null);

        const checkpoint = parser.anchor();
        const kind = parser.current().?;

        if (kind == .star_star) {
            parser.bump();
            parser.expression_with(options_single_bracketed);
            parser.enclose(checkpoint, .keyword);

            return;
        }

        if (kind == .star) {
            parser.bump();
            parser.expression_with(options_single_bracketed);
            parser.enclose(checkpoint, .starred);

            return;
        }

        const named = kind == .identifier and parser.ahead(1) == .equal;

        if (named) {
            const name_position = parser.significant(parser.position);

            parser.bump();

            const equal_position = parser.significant(parser.position);

            parser.bump();

            const empty_keyword = parser.version.at_least(.py312) and
                (parser.at(.comma) or parser.at(.paren_close));

            if (empty_keyword) {
                parser.rule_error_count += 1;
                parser.record_literal_span(
                    .equal,
                    .between(.{
                        .start = parser.tokens[name_position].offset,
                        .stop = parser.tokens[equal_position].end(),
                    }),
                );
            } else {
                parser.expression_with(options_single_bracketed);
            }

            parser.enclose(checkpoint, .keyword);

            return;
        }

        var options = options_named_bracketed;

        options.keywords = after_keyword;
        parser.expression_with(options);
    }

    fn parameters(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        if (!parser.at(.paren_open)) {
            parser.record_expected(.unexpected_token, .paren_open);

            return;
        }

        parser.events.start(.arguments);
        parser.bump();

        const position_first = parser.significant(parser.position);
        const offset_first = if (position_first < parser.count())
            parser.tokens[position_first].offset
        else
            @as(u32, @intCast(parser.source.len));
        var signature: Signature = .empty;

        for (0..parser.steps()) |_| {
            parser.skip_trivia();

            if (parser.at(.paren_close)) break;
            if (parser.current() == null) break;

            parser.parameter(&signature, offset_first);

            if (!parser.eat(.comma)) break;
        }

        if (signature.bare) {
            if (parser.at(.paren_close)) {
                const generic_bare = parser.version == .py39 or
                    signature.bare_position >= parser.count();

                if (generic_bare) {
                    parser.record(.unexpected_token);
                } else {
                    parser.record_literal_span(
                        .star,
                        parser.tokens[signature.bare_position].span(),
                    );
                }
            }
        }

        parser.expect(.paren_close, .unexpected_token);

        parser.events.finish();
    }

    fn parameter(parser: *Parser, signature: *Signature, offset_first: u32) void {
        assert(parser.frame_count == 0);
        assert(parser.current() != null);
        assert(offset_first <= parser.source.len);

        const parameter_position = parser.significant(parser.position);
        const parameter_span = parser.tokens[parameter_position].span();
        const lead = parser.current().?;

        if (lead == .slash) {
            parser.bump();

            if (signature.check(.slash, .{ .defaulted = false, .named = false }) != .ok) {
                parser.record_literal_span(.slash, parameter_span);
            }

            return;
        }

        const bad_lead = lead != .identifier and lead != .star and lead != .star_star;

        if (bad_lead) {
            parser.parameter_bad_lead(signature, lead, parameter_span);

            return;
        }

        const bare_position = signature.bare_position;
        const starred = lead == .star or lead == .star_star;

        if (starred) parser.bump();

        const named = parser.at(.identifier);

        if (named) {
            parser.events.start(.arg);
            parser.bump();

            if (parser.eat(.colon)) {
                parser.expression_with(
                    if (lead == .star) options_starred_bracketed else options_single_bracketed,
                );
            }

            parser.events.finish();
        } else if (lead == .star) {
            signature.bare_position = parameter_position;
        } else {}

        const equal_position = parser.significant(parser.position);
        const defaulted = if (named) parser.parameter_default(equal_position) else false;

        parser.parameter_record(.{
            .bare_position = bare_position,
            .equal_position = equal_position,
            .lead = lead,
            .offset_first = offset_first,
            .reason = signature.check(lead, .{ .defaulted = defaulted, .named = named }),
            .span = parameter_span,
        });
    }

    fn parameter_bad_lead(
        parser: *Parser,
        signature: *Signature,
        lead: Kind,
        parameter_span: Span,
    ) void {
        assert(lead.is_token());
        assert(parameter_span.end() <= parser.source.len);

        signature.bare = false;

        parser.record_literal_span(lead, parameter_span);

        if (lead == .equal) {
            parser.bump();

            const has_default = !parser.at(.comma) and !parser.at(.paren_close) and
                parser.continues_line();

            if (has_default) parser.expression_with(options_single);
        }
    }

    fn parameter_default(parser: *Parser, equal_position: u32) bool {
        assert(parser.frame_count == 0);
        assert(equal_position <= parser.count());

        if (!parser.eat(.equal)) return false;

        const empty_default = parser.version.at_least(.py311) and
            (parser.at(.comma) or parser.at(.paren_close));

        if (empty_default) {
            parser.rule_error_count += 1;
            parser.record_literal_span(.equal, parser.tokens[equal_position].span());
        } else {
            parser.expression_with(options_single_bracketed);
        }

        return true;
    }

    fn parameter_record(parser: *Parser, fault: ParameterFault) void {
        assert(fault.lead.is_token());
        assert(fault.span.end() <= parser.source.len);

        if (fault.reason == .ok) return;

        if (parse_hint.parameter_fault_hit(
            parser.tokens,
            parser.raw,
            fault,
            parser.position,
            parser.version,
        )) |hit| {
            if (hit.ast_38) {
                parser.record_ast_38_span(hit.kind, hit.span);
            } else {
                parser.record_literal_span(hit.kind, hit.span);
            }

            return;
        }

        parser.record(.unexpected_token);
    }

    fn type_parameters(parser: *Parser) TypeParamsResult {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        var result: TypeParamsResult = .{};
        if (!parser.at(.bracket_open)) return result;

        const diag_before = parser.tree.diagnostics.count();

        parser.events.start(.type_params);
        parser.bump();

        for (0..parser.steps()) |_| {
            parser.skip_trivia();

            if (parser.at(.bracket_close)) break;
            if (parser.current() == null) break;

            const parameter_start = parser.significant(parser.position);

            parser.type_parameter(&result);

            if (!parser.eat(.comma)) {
                if (parse_hint.type_parameter_comma_hint(
                    parser.tokens,
                    parser.raw,
                    .{
                        .parameter_start = parameter_start,
                        .position_next = parser.significant(parser.position),
                    },
                    parser.tree.diagnostics.count() == diag_before,
                )) |hit| {
                    parser.rule_error_count += 1;
                    parser.record_literal_span(hit.kind, hit.span);
                }

                break;
            }
        }

        if (!parser.eat(.bracket_close)) {
            parser.record_expected(.unexpected_token, .bracket_close);
            parser.skip_to_bracket_close();
        }

        result.had_error = parser.tree.diagnostics.count() > diag_before;

        parser.events.finish();

        return result;
    }

    fn skip_to_bracket_close(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.position <= parser.count());

        var depth: u32 = 0;

        while (parser.position < parser.count()) {
            const kind = parser.raw[parser.position];

            switch (kind) {
                .dedent, .newline, .semicolon => break,
                .bracket_open, .brace_open, .paren_open => {
                    depth += 1;
                    parser.emit();
                },
                .bracket_close => {
                    parser.emit();

                    if (depth == 0) break;

                    depth -= 1;
                },
                .brace_close, .paren_close => {
                    depth -|= 1;
                    parser.emit();
                },
                else => parser.emit(),
            }
        }
    }

    fn type_parameter(parser: *Parser, result: *TypeParamsResult) void {
        assert(parser.frame_count == 0);
        assert(parser.current() != null);

        const parameter_start = parser.significant(parser.position);
        const checkpoint = parser.anchor();

        const kind: Kind = switch (parser.current().?) {
            .star_star => .param_spec,
            .star => .type_var_tuple,
            else => .type_var,
        };

        if (kind != .type_var) parser.bump();

        if (!parser.at(.identifier)) {
            parser.record(.expected_identifier);

            return;
        }

        parser.bump();

        const has_bound = parser.eat(.colon);

        if (has_bound) {
            if (kind != .type_var) result.had_star_bound = true;

            parser.expression_with(options_single);
        }

        const equal_position = parser.significant(parser.position);

        if (parser.eat(.equal)) {
            const default = if (kind == .type_var_tuple) options_starred else options_single;
            const value_position = parser.significant(parser.position);
            const value_is_star = parser.kind_at(value_position) == .star;
            const diag_before_value = parser.tree.diagnostics.count();

            parser.expression_with(default);
            parse_hint.type_parameter_record_default(parser.tokens, result, &.{
                .emitted_end = parser.emitted_end_last(),
                .equal_position = equal_position,
                .has_bound = has_bound,
                .kind = kind,
                .parameter_start = parameter_start,
                .value_is_star = value_is_star,
                .value_ok = parser.tree.diagnostics.count() == diag_before_value,
            });
        }

        parser.enclose(checkpoint, kind);
    }

    fn is_match_header(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.frame_count == 0);

        const separator = parser.soft_header("match") orelse return false;
        const start = parser.significant(parser.significant(parser.position) + 1);
        const range: parse_hint.Range = .{ .end = separator, .start = start };
        if (!parse_hint.is_match_header_body(parser.raw, range, parser.version)) return false;

        const kind = parser.kind_at(parser.significant(separator + 1)) orelse return true;
        return kind == .newline;
    }

    fn failed_match_line(parser: *Parser) void {
        assert(parser.word_at("match"));
        assert(parser.frame_count == 0);

        parser.events.start(.error_node);
        parser.bump();
        parser.expression_with(options_subject);

        if (parser.eat(.colon)) {
            parser.record(.unexpected_token);
        } else {
            parser.record_expected(.expected_colon, .colon);
        }

        parser.skip_line_remainder();
        _ = parser.eat(.newline);
        parser.events.finish();
    }

    fn soft_header(parser: *Parser, word: []const u8) ?u32 {
        assert(word.len > 0);
        assert(parser.frame_count == 0);

        if (!parser.word_at(word)) return null;

        const separator = parse_hint.header_colon(
            parser.raw,
            parser.significant(parser.position),
        ) orelse return null;
        const after = parser.significant(parser.significant(parser.position) + 1);
        if (after >= separator) return null;

        assert(parser.raw[separator] == .colon);

        return separator;
    }

    fn is_lazy_import(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.frame_count == 0);

        if (!parser.word_at("lazy")) return false;

        const after = parser.significant(parser.significant(parser.position) + 1);
        const next = parser.kind_at(after) orelse return false;
        return next == .import_keyword or next == .from_keyword;
    }

    fn is_type_alias(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.frame_count == 0);

        if (!parser.word_at("type")) return false;

        const after = parser.significant(parser.significant(parser.position) + 1);
        if (parser.kind_at(after) != .identifier) return false;
        if (parser.version.at_least(.py312)) return true;
        return parser.shape().assign != null;
    }

    fn identifier_at(parser: *Parser, word: []const u8) bool {
        assert(word.len > 0);
        assert(parser.tokens.len == parser.raw.len);

        const position = parser.significant(parser.position);
        if (parser.kind_at(position) != .identifier) return false;
        return identifier.equal(parser.tokens[position].text(parser.source), word);
    }

    fn word_at(parser: *Parser, word: []const u8) bool {
        assert(word.len > 0);
        assert(parser.tokens.len == parser.raw.len);

        const position = parser.significant(parser.position);
        if (parser.kind_at(position) != .identifier) return false;
        return std.mem.eql(u8, parser.tokens[position].text(parser.source), word);
    }

    pub fn line_end(parser: *Parser) u32 {
        assert(parser.position <= parser.count());

        return parse_hint.line_end(parser.raw, parser.significant(parser.position));
    }

    fn shape(parser: *Parser) parse_hint.Shape {
        assert(parser.position <= parser.count());

        return parse_hint.shape(parser.raw, .{
            .end = parser.line_end(),
            .start = parser.significant(parser.position),
        });
    }

    fn expression_with(parser: *Parser, options: Options) void {
        assert(parser.frame_count <= expression.depth_max);
        assert(parser.value_count <= expression.value_count_max);

        const frames_base = parser.frame_count;
        const values_base = parser.value_count;
        const diag_before = parser.tree.diagnostics.count();
        const rule_before = parser.rule_error_count;
        const checkpoint = parser.anchor();
        var frame: Frame = .empty;

        parser.short_binary_operator_last = position_none;

        frame.assert_expression = options.assert_expression;
        frame.checkpoint = checkpoint;
        frame.content = checkpoint;
        frame.element = checkpoint;
        frame.element_values = parser.value_count;
        frame.keywords = options.keywords;
        frame.named = options.named;
        frame.no_in = options.no_in;
        frame.plain = options.bracketed;
        frame.target_op = options.target_op;
        frame.tuple = options.tuple;
        frame.unpacked = options.expression_statement;
        frame.unpacks = options.unpacks;
        frame.values = parser.value_count;
        frame.variant = .top;
        frame.yields = options.yields;

        if (!parser.push_frame(frame)) return;

        parser.machine(frames_base);

        if (parse_hint.unclosed_above(parser.frames[0..parser.frame_count], frames_base + 1)) {
            const group = parser.innermost_group(frames_base);
            const brace_comp = parser.current() != null and
                parser.brace_star_comp_record(&parser.frames[group]);

            if (!brace_comp) parser.record(.unexpected_token);
        }

        parser.reduce_above(frames_base + 1);

        const top = parser.frames[frames_base];
        const produced = top.elements > 0 or parser.value_count > values_base;
        const lone = top.elements == 0 and top.starred;
        const lone_refused = lone and !options.lone;

        parser.frame_count = frames_base;

        if (!produced) parser.record(.expected_expression);
        if (lone_refused) parser.record(.unexpected_token);

        if (top.dictionary) {
            if (top.unpacked) parser.finish_expression_walrus(top, .{
                .diag_before = diag_before,
                .rule_before = rule_before,
            });
        }

        if (top.elements > 0) parser.enclose(top.checkpoint.?, .tuple);

        parser.value_count = values_base;
    }

    fn finish_expression_walrus(
        parser: *Parser,
        top: Frame,
        options: struct { diag_before: u32, rule_before: u32 },
    ) void {
        assert(top.dictionary);
        assert(top.unpacked);
        assert(options.diag_before <= parser.tree.diagnostics.count());
        assert(options.rule_before <= parser.rule_error_count);

        if (parser.version == .py39) {
            if (parser.tree.diagnostics.count() == options.diag_before) {
                parser.record(.unexpected_token);
            }

            return;
        }

        if (parser.rule_error_count == options.rule_before) {
            parser.tree.diagnostics.truncate(options.diag_before);
            parser.record_token(top.operator_position);
        }
    }

    fn machine(parser: *Parser, base: u32) void {
        assert(base < parser.frame_count);
        assert(parser.frames[base].variant == .top);

        var operand = true;

        for (0..machine_step_max) |_| {
            const before = parser.progress();
            const step = if (operand) parser.operand_step(base) else parser.operator_step(base);

            switch (step) {
                .operand => operand = true,
                .operator => operand = false,
                .done => {
                    if (!operand) return;

                    switch (parser.operator_step(base)) {
                        .done => return,
                        .operand => operand = true,
                        .operator => operand = false,
                    }
                },
            }

            const now = parser.progress();
            if (std.meta.eql(now, before)) return;
        }
    }

    fn operand_step(parser: *Parser, base: u32) Step {
        assert(base < parser.frame_count);

        parser.skip_trivia();

        const kind = parser.current() orelse return .done;
        const group = parser.innermost_group(base);
        const frame = parser.frames[group];

        assert(frame.is_group());

        if (frame.variant == .joined) return parser.joined_piece(group, kind);

        if (frame.variant == .lambda) {
            if (frame.stage == 0) return parser.lambda_parameter(group, kind);
        }

        const keyword = kind == .identifier and frame.variant == .call and
            !frame.comprehension and
            group + 1 == parser.frame_count and parser.value_count == frame.element_values and
            parser.ahead(1) == .equal;

        if (keyword) return parser.keyword_argument(group);

        const leading = group + 1 == parser.frame_count and
            parser.value_count == frame.element_values;

        const opens = kind != .star and kind != .star_star and kind != .paren_close;
        const positional = frame.variant == .call and !frame.comprehension and leading and opens;
        const misplaced = positional and (frame.keywords or frame.unpacked);

        if (misplaced) {
            const track_310 = parser.version.at_least(.py310) and !frame.positional_seen and
                frame.positional_position == position_none;

            if (!parser.version.at_least(.py310)) {
                parser.record_positional_after_keyword();
            } else if (track_310) {
                parser.frames[group].positional_position = parser.significant(parser.position);
                parser.frames[group].positional_diag = parser.tree.diagnostics.count();
                parser.frames[group].positional_rule = parser.rule_error_count;
            } else {}
        }

        return parser.operand_of(kind, group);
    }

    fn prefix_check(parser: *Parser, kind: Kind) void {
        assert(kind.is_token());
        assert(parser.frame_count > 0);

        switch (kind) {
            .await_keyword, .lambda_keyword, .minus, .not_keyword, .plus, .tilde => {
                const loose = kind == .lambda_keyword or kind == .not_keyword;

                if (loose) {
                    if (parser.defer_loose()) |owner| {
                        parser.frames[owner].loose = true;

                        if (parser.frames[owner].colon_position == position_none) {
                            const colon_position = parser.significant(parser.position);

                            parser.frames[owner].colon_position = colon_position;
                        }
                    }
                }

                const allowed = parse_hint.prefix_allowed(
                    parser.frames[0..parser.frame_count],
                    kind,
                    parser.version,
                );

                if (!allowed) {
                    if (kind == .not_keyword) {
                        if (parser.prefix_not_rejected()) return;
                    }

                    parser.record(.unexpected_token);
                }
            },
            else => {},
        }
    }

    fn prefix_not_rejected(parser: *Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.at(.not_keyword));

        const hit = parse_hint.prefix_not_rejected_hit(
            parser.tokens,
            parser.raw,
            parser.frames[0..parser.frame_count],
            parser.significant(parser.position),
            parser.version,
        ) orelse return false;

        if (hit.bump_rule) parser.rule_error_count += 1;
        if (hit.short_op) |operator| parser.short_binary_operator_last = operator;

        parser.record_literal_span(hit.kind, hit.span);

        return true;
    }

    fn operand_of(parser: *Parser, kind: Kind, group: u32) Step {
        assert(kind.is_token());
        assert(group < parser.frame_count);

        parser.prefix_check(kind);

        switch (kind) {
            .await_keyword => return parser.unary(.await, expression.power_await),
            .lambda_keyword => return parser.open_lambda(),
            .minus, .plus, .tilde => return parser.unary(.unary_op, expression.power_sign),
            .not_keyword => return parser.unary(.unary_op, expression.power_not),
            .star => return parser.single_star(group),
            .star_star => return parser.double_star(group),
            .yield_keyword => return parser.open_yield(),
            .brace_open, .bracket_open, .paren_open => {
                const checkpoint = parser.anchor();

                const variant: Variant = switch (kind) {
                    .brace_open => .brace,
                    .bracket_open => .bracket,
                    else => .paren,
                };

                return parser.open_group(variant, checkpoint);
            },
            .identifier => {
                const checkpoint = parser.anchor();

                parser.wrap(.name_node);
                parser.push_value(checkpoint);

                return .operator;
            },
            else => {},
        }

        const joined = kind == .f_string_start or
            (expression.is_string(kind) and parser.run_has_format());

        if (joined) return parser.open_joined(false);

        if (expression.is_literal(kind)) {
            const checkpoint = parser.anchor();

            parser.constant(kind);
            parser.push_value(checkpoint);

            return .operator;
        }

        return .done;
    }

    fn run_has_format(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parse_hint.run_has_format(parser.raw, parser.significant(parser.position));
    }

    fn open_joined(parser: *Parser, specification: bool) Step {
        assert(parser.frame_count > 0);
        if (specification) assert(parser.at(.colon));

        const checkpoint = parser.anchor();

        if (specification) parser.bump();

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.dictionary = specification;
        frame.kind = .joined_str;
        frame.power = expression.power_barrier;
        frame.values = parser.value_count;
        frame.variant = .joined;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn close_literal(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .joined);

        if (!parser.frames[group].slice) return;

        parser.enclose(parser.frames[group].element.?, .constant);
        parser.frames[group].slice = false;
    }

    fn close_joined(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .joined);

        parser.close_literal(group);

        const frame = parser.frames[group];

        parser.frame_count = group;

        parser.enclose(frame.checkpoint.?, .joined_str);
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn joined_piece(parser: *Parser, group: u32, kind: Kind) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .joined);
        assert(kind.is_token());

        switch (kind) {
            .f_string_end => {
                if (parser.frames[group].dictionary) {
                    parser.close_joined(group);

                    return .operator;
                }

                parser.bump();

                return .operand;
            },
            .f_string_start => {
                parser.bump();

                return .operand;
            },
            .brace_open => {
                if (parse_hint.field_opens(parser.raw, parser.significant(parser.position))) {
                    return parser.open_formatted(group);
                }
            },
            .error_token => return parser.joined_error_token(group),
            else => {},
        }

        if (!expression.is_contributor(kind)) return .done;

        if (!parser.frames[group].slice) {
            parser.frames[group].element = parser.anchor();
            parser.frames[group].slice = true;
        }

        parser.bump();
        parser.frames[group].stage = 0;

        if (!parse_hint.literal_continues(parser.raw, parser.significant(parser.position))) {
            parser.close_literal(group);
        }

        return .operand;
    }

    fn joined_error_token(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .joined);
        assert(parser.at(.error_token));

        const position = parser.significant(parser.position);
        const token = parser.tokens[position];

        if (token.length == 1) {
            const byte = parser.source[token.offset];

            if (byte == '}') {
                parser.record(.unexpected_token);
                parser.bump();

                return .operand;
            }

            if (byte == '{') {
                parser.record(.unexpected_token);

                return parser.open_formatted(group);
            }
        }

        return .done;
    }

    fn open_formatted(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.brace_open) or parser.at(.error_token));

        parser.close_literal(group);

        const checkpoint = parser.anchor();

        parser.bump();

        const element = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.content = element;
        frame.element = element;
        frame.element_values = parser.value_count;
        frame.kind = .formatted_value;
        frame.power = expression.power_barrier;
        frame.values = parser.value_count;
        frame.variant = .formatted;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn formatted_step(parser: *Parser, context: GroupContext, kind: Kind) Step {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);
        assert(parser.frames[context.group].variant == .formatted);
        assert(kind.is_token());

        const group = context.group;

        switch (kind) {
            .bang, .brace_close, .colon, .equal => {},
            else => return .done,
        }

        parser.reduce_above(group + 1);

        const frame = parser.frames[group];
        const stage = if (frame.comprehension) field_stage_expression else frame.stage;

        const empty = !frame.comprehension and frame.elements == 0 and
            parser.value_count == frame.values;

        const missing = stage == field_stage_expression and empty;

        if (missing) parser.record(.expected_expression);
        if (stage == field_stage_expression) parser.close_field_expression(group);

        switch (kind) {
            .equal => {
                if (stage != field_stage_expression) {
                    parser.record(.unexpected_token);
                    parser.bump();

                    return .operator;
                }

                parser.frames[group].stage = field_stage_debug;

                parser.bump();
                parser.enclose(frame.content.?, .constant);

                return .operator;
            },
            .bang => {
                if (stage > field_stage_debug) parser.record(.unexpected_token);

                parser.frames[group].stage = field_stage_converted;

                const bang_position = parser.significant(parser.position);
                const bang_span = parser.tokens[bang_position].span();

                parser.bump();
                parser.check_conversion(bang_span);

                return .operator;
            },
            .colon => {
                parser.frames[group].stage = field_stage_specification;

                return parser.open_joined(true);
            },
            else => {},
        }

        parser.close_formatted(context);

        return .operator;
    }

    fn check_conversion(parser: *Parser, bang: Span) void {
        assert(parser.position <= parser.count());
        assert(bang.end() <= parser.source.len);

        switch (parse_hint.conversion_action(
            parser.source,
            parser.tokens,
            parser.raw,
            bang,
            parser.significant(parser.position),
            parser.version,
        )) {
            .none => {},
            .bump_and_ok => parser.bump(),
            .unexpected_token => parser.record(.unexpected_token),
            .record_literal => |hit| parser.record_literal_span(hit.kind, hit.span),
            .record_between => |hit| {
                if (hit.bump) parser.bump();

                parser.record_literal_span(hit.kind, hit.span);
            },
        }
    }

    fn close_field_expression(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .formatted);
        assert(
            parser.frames[group].comprehension or
                parser.frames[group].stage == field_stage_expression,
        );

        if (parser.frames[group].comprehension) {
            parser.clause_check(group);
            parser.close_clause(group);
            parser.enclose(parser.frames[group].content.?, .generator_exp);
            parser.frames[group].comprehension = false;
            parser.frames[group].stage = field_stage_expression;

            return;
        }

        parser.close_element(group);

        const frame = parser.frames[group];

        if (frame.elements > 0) return parser.enclose(frame.content.?, .tuple);
        if (!frame.starred) return;
        if (parser.version == .py38) return;
        if (!parser.version.at_least(.py312)) parser.record(.unexpected_token);
    }

    fn close_formatted(parser: *Parser, context: GroupContext) void {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);
        assert(parser.at(.brace_close));

        const frame = parser.frames[context.group];

        parser.frame_count = context.group;

        parser.events.start_at(frame.checkpoint.?, .formatted_value);
        parser.bump();
        parser.events.finish();
        parser.value_count = frame.values;

        const outer = parser.innermost_group(context.base);

        if (parser.frames[outer].variant == .joined) parser.frames[outer].stage = 1;
    }

    fn constant(parser: *Parser, kind: Kind) void {
        assert(kind.is_token());
        assert(parser.current() == kind);

        parser.events.start(.constant);
        parser.bump();

        if (expression.is_string(kind)) {
            for (0..parser.steps()) |_| {
                const next = parser.current() orelse break;
                if (!expression.is_string(next)) break;

                parser.bump();
            }
        }

        parser.events.finish();
    }

    fn single_star(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.star));

        const star_position = parser.significant(parser.position);
        const frame = parser.frames[group];

        if (frame.variant == .call) {
            if (frame.unpacked) {
                parser.record_star_after_double_star(.{
                    .comma_position = frame.comma_position,
                    .keyword_position_first = frame.keyword_position_first,
                    .star_position = star_position,
                });
            }
        }

        const can_star = parse_hint.starrable(parser.frames[0..parser.frame_count], .{
            .group = group,
            .value_count = parser.value_count,
        });

        if (!can_star) parser.record(.unexpected_token);

        parser.frames[group].starred = true;
        parser.frames[group].star_position = star_position;

        if (parser.frames[group].star_position_first == position_none) {
            parser.frames[group].star_position_first = star_position;
        }

        const step = parser.unary(.starred, expression.power_starred);

        if (step == .operand) {
            parser.frames[parser.frame_count - 1].elements = parser.rule_error_count;
        }

        return step;
    }

    fn double_star(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.star_star));

        const star_position = parser.significant(parser.position);
        const frame = parser.frames[group];

        const leading = group + 1 == parser.frame_count and
            parser.value_count == frame.element_values;

        const variant = frame.variant;

        parser.frames[group].starred = true;
        parser.frames[group].star_position = star_position;

        if (parser.frames[group].star_position_first == position_none) {
            parser.frames[group].star_position_first = star_position;
        }

        if (variant == .call) {
            const misplaced = !leading or frame.comprehension;

            if (misplaced) parser.record(.unexpected_token);

            parser.frames[group].unpacked = true;

            if (parser.frames[group].keyword_position_first == position_none) {
                parser.frames[group].keyword_position_first = star_position;
            }

            return parser.unary(.keyword, expression.power_starred);
        }

        const displayed = frame.keyed or frame.plain or frame.comprehension;
        const unpacks = variant == .brace and leading and !displayed;

        if (!unpacks) parser.record(.unexpected_token);

        if (variant == .brace) {
            parser.frames[group].dictionary = true;
            parser.frames[group].keyed = true;
        }

        parser.bump();

        if (variant == .brace) {
            if (!parser.version.at_least(.py315)) {
                const next = parser.current();
                const bad_unpack = next == .not_keyword or next == .lambda_keyword;

                if (bad_unpack) parser.record(.unexpected_token);
            }
        }

        return .operand;
    }

    fn keyword_argument(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.identifier));

        const name_position = parser.significant(parser.position);

        parser.frames[group].keywords = true;
        parser.frames[group].element_kw = true;

        if (parser.frames[group].keyword_position_first == position_none) {
            parser.frames[group].keyword_position_first = name_position;
        }

        var frame: Frame = .empty;

        frame.checkpoint = parser.frames[group].element;
        frame.kind = .keyword;
        frame.power = expression.power_barrier;
        frame.star_position = name_position;
        frame.values = parser.value_count;
        frame.variant = .keyword;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        const operator_position = parser.significant(parser.position);

        parser.frames[parser.frame_count - 1].operator_position = operator_position;

        parser.bump();

        return .operand;
    }

    fn open_lambda(parser: *Parser) Step {
        assert(parser.at(.lambda_keyword));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.element = checkpoint;
        frame.for_diag = parser.tree.diagnostics.count();
        frame.for_position = parser.significant(parser.position);
        frame.for_rule = parser.rule_error_count;
        frame.kind = .lambda;
        frame.power = expression.power_barrier;
        frame.values = parser.value_count;
        frame.variant = .lambda;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        parser.frames[parser.frame_count - 1].signature.position_first = parser.significant(
            parser.position,
        );

        return .operand;
    }

    fn open_yield(parser: *Parser) Step {
        assert(parser.at(.yield_keyword));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();
        const from = parser.ahead(1) == .from_keyword;

        if (!parser.yields()) parser.record(.unexpected_token);

        parser.bump();

        var from_position = position_none;

        if (from) {
            from_position = parser.significant(parser.position);
            parser.bump();
        }

        const content = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.content = content;
        frame.element = content;
        frame.element_values = parser.value_count;
        frame.kind = if (from) .yield_from else .yield;
        frame.operator_position = from_position;
        frame.power = expression.power_starred;
        frame.values = parser.value_count;
        frame.variant = .yield;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn yields(parser: *Parser) bool {
        assert(parser.frame_count > 0);

        const group = parser.innermost_group(0);
        const frame = parser.frames[group];
        const base = if (frame.variant == .formatted) frame.values else frame.element_values;
        const leading = frame.elements == 0 and parser.value_count == base;

        if (group + 1 != parser.frame_count) return false;
        if (!leading) return false;

        return switch (frame.variant) {
            .top => frame.yields,
            .formatted, .paren => !frame.comprehension,
            else => false,
        };
    }

    fn lambda_parameter(parser: *Parser, group: u32, kind: Kind) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .lambda);
        assert(kind.is_token());

        const parameter_position = parser.significant(parser.position);
        const parameter_span = parser.tokens[parameter_position].span();

        switch (kind) {
            .slash => {
                parser.bump();

                if (parser.frames[group].signature.check(
                    .slash,
                    .{ .defaulted = false, .named = false },
                ) != .ok) {
                    parser.record_literal_span(.slash, parameter_span);
                }

                return .operator;
            },
            .identifier, .star, .star_star => {
                const named = kind == .identifier or parser.ahead(1) == .identifier;

                if (kind != .identifier) parser.bump();
                if (named) parser.wrap(.arg);

                const signature = &parser.frames[group].signature;

                if (kind == .star) {
                    if (!named) signature.bare_position = parameter_position;
                }

                const equal_position = parser.significant(parser.position);
                const in_format_pre312 = parser.frames[group].in_formatted and
                    !parser.version.at_least(.py312);
                const defaulted = named and !in_format_pre312 and parser.at(.equal);
                const reason = signature.check(kind, .{ .defaulted = defaulted, .named = named });

                parser.lambda_parameter_record(.{
                    .equal_position = equal_position,
                    .lead = kind,
                    .position_first = signature.position_first,
                    .reason = reason,
                    .span = parameter_span,
                });

                if (!defaulted) return .operator;

                parser.bump();
                parser.frames[group].operator_position = equal_position;
                parser.frames[group].stage = 2;
                parser.frames[group].element_values = parser.value_count;

                return .operand;
            },
            .colon => return parser.lambda_colon(group, parameter_span),
            else => {
                parser.record(.unexpected_token);

                return .done;
            },
        }
    }

    fn lambda_colon(parser: *Parser, group: u32, parameter_span: Span) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .lambda);
        assert(parameter_span.end() <= parser.source.len);

        const in_format_pre312 = parser.frames[group].in_formatted and
            !parser.version.at_least(.py312);

        if (in_format_pre312) {
            parser.record(.unexpected_token);

            return .done;
        }

        const signature = parser.frames[group].signature;

        if (signature.bare) {
            const report_bare = parser.version == .py38 and
                signature.bare_position < parser.count();

            if (report_bare) {
                parser.record_literal_span(.star, parser.tokens[signature.bare_position].span());
            } else {
                parser.record_literal_span(.colon, parameter_span);
            }
        }

        parser.reduce_above(group + 1);
        parser.bump();
        parser.frames[group].stage = 1;
        parser.frames[group].content = parser.anchor();

        return .operand;
    }

    fn lambda_parameter_record(parser: *Parser, fault: LambdaParameterFault) void {
        assert(fault.lead.is_token());
        assert(fault.span.end() <= parser.source.len);

        if (fault.reason == .ok) return;

        if (parse_hint.lambda_parameter_fault_hit(parser.tokens, fault, parser.version)) |hit| {
            parser.rule_error_count += 1;
            parser.record_literal_span(hit.kind, hit.span);

            return;
        }

        parser.record(.unexpected_token);
    }

    fn enclosing_closer(parser: *Parser, base: u32) Kind {
        assert(base < parser.frame_count);

        const depth = parser.frames[parser.frame_count - 1].closer_depth;
        if (depth <= base) return .error_token;

        const frame = parser.frames[depth - 1];

        assert(frame.is_bracketed() or frame.variant == .formatted);

        if (frame.is_bracketed()) return frame.closer;
        return .brace_close;
    }

    fn settle(parser: *Parser, base: u32, kind: Kind) void {
        assert(base < parser.frame_count);
        assert(kind.is_token());

        const closer = parser.enclosing_closer(base);

        for (0..expression.depth_max) |_| {
            const group = parser.innermost_group(base);
            const frame = parser.frames[group];
            const lambda = frame.variant == .lambda and frame.stage == 1;
            const yielded = frame.variant == .yield;

            if (!lambda) {
                if (!yielded) return;
            }

            if (kind != closer) {
                const separated = lambda and kind == .comma;

                if (!separated) {
                    const field = kind == .bang or kind == .colon or kind == .equal;
                    const fielded = yielded and closer == .brace_close and field;
                    if (!fielded) return;
                }
            }

            parser.reduce_above(group);
        }
    }

    fn operator_step(parser: *Parser, base: u32) Step {
        assert(base < parser.frame_count);

        parser.skip_trivia();

        const kind = parser.current() orelse return .done;
        const held = parser.innermost_group(base);

        if (parser.operator_special(.{ .base = base, .group = held }, kind)) |step| return step;
        if (parser.exhausted()) return .done;

        parser.settle(base, kind);

        const group = parser.innermost_group(base);
        const frame = parser.frames[group];
        const context: GroupContext = .{ .base = base, .group = group };

        if (frame.variant == .formatted) {
            if (held != group) {
                const step = parser.formatted_step(context, kind);
                if (step != .done) return step;
                if (parser.exhausted()) return .done;
            }
        }

        if (frame.is_bracketed()) {
            if (kind == frame.closer) {
                parser.close_group(group);

                return .operator;
            }
        }

        return switch (kind) {
            .comma => parser.comma(group),
            .dot => parser.attribute(),
            .paren_open => parser.trailer(.call),
            .bracket_open => parser.empty_subscript_hint(context) orelse
                parser.trailer(.subscript),
            .colon => parser.colon(group),
            else => parser.operator_of(context, kind),
        };
    }

    fn operator_special(parser: *Parser, context: GroupContext, kind: Kind) ?Step {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);
        assert(kind.is_token());

        const held = context.group;

        switch (parser.frames[held].variant) {
            .joined => {
                const piece = expression.is_piece(kind) or kind == .brace_open;
                if (piece) return parser.joined_piece(held, kind);

                parser.close_joined(held);

                return .operator;
            },
            .formatted => {
                const step = parser.formatted_step(context, kind);
                if (step != .done) return step;
                if (parser.exhausted()) return .done;

                if (kind == .f_string_end) {
                    if (parser.version == .py38) {
                        parser.record(.unexpected_token);
                        parser.reduce_above(held + 1);
                        parser.frame_count = held;
                        parser.value_count = parser.frames[held].values;

                        return .operator;
                    }
                }

                const is_past = parser.frames[held].stage != field_stage_expression;
                const is_misplaced = is_past and !parser.frames[held].comprehension;

                if (is_misplaced) {
                    parser.record(.unexpected_token);
                    parser.bump();

                    return .operator;
                }
            },
            .lambda => {
                const bad_parameter = parser.frames[held].stage == 0 and
                    kind != .colon and kind != .comma;

                if (bad_parameter) {
                    parser.record(.unexpected_token);

                    return .done;
                }
            },
            else => {},
        }

        return null;
    }

    fn operator_of(parser: *Parser, context: GroupContext, kind: Kind) Step {
        assert(kind.is_token());
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);

        const group = context.group;
        const base = context.base;
        const frame = parser.frames[group];
        const stops_in = group == base and frame.no_in;
        const comp_target = frame.comprehension and frame.stage == 1;

        switch (kind) {
            .in_keyword => {
                if (stops_in) return .done;
                if (comp_target) return parser.comprehension_in(group);
            },
            .for_keyword => return parser.comprehension_for(group),
            .async_keyword => {
                if (parser.ahead(1) == .for_keyword) return parser.comprehension_for(group);
                if (parser.async_comprehension_error(context)) |step| return step;
            },
            .if_keyword => return parser.if_operator(group),
            .else_keyword => return parser.conditional_else(base),
            .equal => {
                if (parser.invalid_equal(context)) |step| return step;
            },
            .colon_equal => return parser.walrus_operator(context),
            .not_equal => {
                parser.operator_not_equal();
                if (stops_in) return .done;
                if (comp_target) return parser.comp_target_operator(kind, group);
            },
            .less, .less_equal, .greater, .greater_equal, .equal_equal => {
                if (stops_in) return .done;
                if (comp_target) return parser.comp_target_operator(kind, group);
            },
            .not_keyword => return parser.operator_not(context),
            .is_keyword => {
                if (stops_in) return .done;
                if (comp_target) return parser.comp_target_operator(kind, group);

                const negated: u32 = @intFromBool(parser.ahead(1) == .not_keyword);
                return parser.comparison(negated + 1);
            },
            .and_keyword, .or_keyword => {
                const reject_bool = comp_target and
                    (parser.version == .py38 or parser.version.at_least(.py313));

                if (reject_bool) return parser.comp_target_operator(kind, group);
            },
            else => {},
        }

        const infix = expression.infix_of(kind) orelse {
            return parser.juxtaposed_hint(context, kind) orelse .done;
        };

        return parser.binary(.{
            .kind = infix.node,
            .left = infix.left,
            .right = infix.right,
            .token = kind,
        });
    }

    fn operator_not_equal(parser: *Parser) void {
        assert(parser.at(.not_equal));
        assert(parser.position < parser.count());

        const position = parser.significant(parser.position);
        const token = parser.tokens[position];
        const text = token.text(parser.source);
        const flufl = text.len == 2 and text[0] == '<';

        if (flufl == parser.barry_as_flufl) return;

        const diamond_38 = parser.version == .py38 and flufl;

        if (diamond_38) {
            parser.record_literal_span(.not_equal, .{ .offset = token.offset + 1, .length = 0 });
        } else {
            parser.record(.unexpected_token);
        }
    }

    fn operator_not(parser: *Parser, context: GroupContext) Step {
        assert(parser.at(.not_keyword));
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);

        const group = context.group;
        const frame = parser.frames[group];

        if (group == context.base) {
            if (frame.no_in) return .done;
        }

        const reject_not = frame.comprehension and frame.stage == 1 and
            (parser.version == .py38 or parser.version.at_least(.py313));

        if (reject_not) return parser.comp_target_operator(.not_keyword, group);

        if (parser.ahead(1) == .in_keyword) return parser.comparison(2);
        if (parser.juxtaposed_hint(context, .not_keyword)) |step| return step;

        const formatted_312 = frame.variant == .formatted and parser.version.at_least(.py312);
        if (formatted_312) return .done;

        parser.bump();
        parser.record(.unexpected_token);

        return .done;
    }

    fn comp_target_operator(parser: *Parser, kind: Kind, group: u32) Step {
        assert(group < parser.frame_count);
        assert(kind.is_token());

        if (parser.version == .py39) {
            const frame = parser.frames[group];

            if (frame.is_bracketed()) {
                if (parser.find_matching_closer(frame.closer)) |close_span| {
                    parser.record_literal_span(frame.closer, close_span);
                    parser.skip_to_closer(frame.closer);

                    return .operator;
                }
            }
        }

        parser.record_expected(.expected_in, .in_keyword);

        return .done;
    }

    fn skip_to_closer(parser: *Parser, closer: Kind) void {
        assert(closer.is_token());
        assert(parser.position <= parser.count());

        var depth: u32 = 0;

        while (parser.position < parser.count()) {
            const kind = parser.raw[parser.position];

            if (is_opener(kind)) {
                depth += 1;
                parser.emit();

                continue;
            }

            if (is_closer(kind)) {
                if (depth == 0) {
                    if (kind == closer) return;

                    return;
                }

                depth -= 1;
                parser.emit();

                continue;
            }

            if (kind == .dedent) return;

            parser.emit();
        }
    }

    fn invalid_equal(parser: *Parser, context: GroupContext) ?Step {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);
        assert(parser.at(.equal));

        if (!parser.operand_held()) return null;

        const held_group = parser.frames[context.group];
        const early_sub_star = held_group.variant == .subscript and held_group.starred and
            !held_group.slice and (parser.version == .py38 or parser.version == .py310) and
            held_group.star_position < parser.count();

        if (early_sub_star) {
            parser.record_literal_span(.star, parser.tokens[held_group.star_position].span());

            return null;
        }

        const target = parse_hint.invalid_equal_target_group(
            parser.frames[0..parser.frame_count],
            .{ .base = context.base, .group = context.group },
            parser.version,
        ) orelse return null;

        const frame = parser.frames[target];
        const is_call = parse_hint.is_call_argument(&frame);

        if (!is_call) {
            const checkpoint = if (target + 1 < parser.frame_count)
                parser.frames[target + 1].checkpoint.?
            else if (parser.value_count > frame.element_values)
                parser.values[parser.value_count - 1]
            else
                return null;
            const first = parser.checkpoint_token_first(checkpoint) orelse return null;
            if (!parse_hint.invalid_equal_lhs_allowed(parser.raw, first)) return null;
        }

        const rule_before = parser.rule_error_count;

        parser.reduce_above(target + 1);

        if (parser.rule_error_count > rule_before) return null;
        if (parser.value_count <= frame.element_values) return null;

        const values = parser.value_count - 1;
        const value = parser.values[values];
        const single = parse_hint.single_name_token(parser.events, parser.raw, value);
        var held: Frame = .empty;

        held.checkpoint = value;
        held.colon_position = parser.tree.diagnostics.count();
        held.elements = parser.rule_error_count;
        held.kind = .error_node;
        held.named = single != null;
        held.operator_position = parser.significant(parser.position);
        held.plain = is_call and !frame.starred;
        held.power = expression.power_walrus_left;
        held.starred = frame.starred;
        held.token = .equal;
        held.values = values;
        held.variant = .binary;

        if (!parser.push_frame(held)) return .done;

        parser.bump();

        return .operand;
    }

    fn async_comprehension_error(parser: *Parser, context: GroupContext) ?Step {
        assert(parser.at(.async_keyword));
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);

        if (!parser.operand_held()) return null;

        const held = parse_hint.async_without_for_group(
            parser.frames[0..parser.frame_count],
            context,
            parser.value_count,
            parser.version,
        ) orelse return null;

        parser.reduce_above(held + 1);
        parser.bump();
        parser.record(.unexpected_token);

        if (parser.frames[held].is_bracketed()) {
            if (parser.at(parser.frames[held].closer)) return .operator;
        }

        return .done;
    }

    fn walrus_operator(parser: *Parser, context: GroupContext) Step {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);
        assert(parser.at(.colon_equal));

        const group = context.group;
        const return_annotation = parser.frames[group].variant == .top and
            !parser.frames[group].named and parser.frames[group].target_op == .return_ann;

        if (return_annotation) return .done;

        parser.walrus_unwind_lambda(context);

        const diag_before = parser.tree.diagnostics.count();
        const rule_before = parser.rule_error_count;

        parser.reduce_for(expression.power_walrus_left);

        if (parser.rule_error_count > rule_before) return .done;
        if (parser.tree.diagnostics.count() > diag_before) return .done;

        const action = parser.walrus_check();
        if (action == .stop) return .done;

        const walrus_diag = parser.tree.diagnostics.count();
        const walrus_rule = parser.rule_error_count;
        const infix = expression.infix_of(.colon_equal).?;
        const step = parser.binary(.{
            .kind = infix.node,
            .left = infix.left,
            .right = infix.right,
            .token = .colon_equal,
        });

        if (parser.frame_count > 0) {
            const top = &parser.frames[parser.frame_count - 1];

            switch (action) {
                .accept, .stop => {},
                .assert_315 => top.assert_expression = true,
                .invalid_target => {
                    top.colon_position = walrus_diag;
                    top.elements = walrus_rule;
                    top.loose = true;
                },
            }
        }

        return step;
    }

    fn walrus_unwind_lambda(parser: *Parser, context: GroupContext) void {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);

        const group = context.group;
        const nested_lambda = parser.frames[group].variant == .lambda and
            parser.frames[group].stage == 1 and group > context.base;
        if (!nested_lambda) return;
        if (parser.innermost_group(context.base) != group) return;

        var below = group;

        while (below > context.base) {
            below -= 1;

            if (parser.frames[below].is_group()) break;
        }

        if (parser.frames[below].is_group()) {
            if (parse_hint.walrus_context_allows_lambda(&parser.frames[below], parser.version)) {
                parser.reduce_above(group);
            }
        }
    }

    fn walrus_check(parser: *Parser) WalrusAction {
        assert(parser.at(.colon_equal));
        assert(parser.frame_count > 0);

        const group = parser.frame_count - 1;
        const frame = parser.frames[group];
        const malformed = !frame.is_group() or parser.value_count != frame.element_values + 1;

        if (malformed) {
            parser.record(.unexpected_token);

            return .accept;
        }

        const assert_walrus = frame.variant == .top and !frame.named and
            frame.assert_expression and parser.version.at_least(.py315);
        if (assert_walrus) return .assert_315;

        const context_ok = parse_hint.walrus_context_allowed(&frame, parser.version);
        const value = parser.values[parser.value_count - 1];

        if (!context_ok) {
            const expression_walrus = !frame.starred and frame.variant == .top and !frame.named and
                frame.unpacked and parser.version.at_least(.py39);

            if (!expression_walrus) {
                parser.record(.unexpected_token);

                return .accept;
            }
        }

        if (parser.checkpoint_span(value)) |lhs_span| {
            const op_offset = parser.tokens[parser.significant(parser.position)].offset;

            if (parse_hint.has_parse_diag_in_range(parser.tree.diagnostics.const_slice(), .{
                .start = lhs_span.offset,
                .stop = op_offset,
            })) return .stop;
        }

        if (parse_hint.walrus_target(parser.events, parser.raw, value, parser.version)) {
            parser.frames[group].walrus = true;

            if (!context_ok) {
                if (!parser.frames[group].dictionary) {
                    parser.frames[group].dictionary = true;
                    parser.frames[group].operator_position = parser.significant(parser.position);
                }
            }

            return .accept;
        }

        if (parser.version.at_least(.py310)) {
            if (parse_hint.is_call_argument(&frame)) {
                parser.walrus_bad_call_target(&frame);

                return .accept;
            }
        }

        if (frame.variant == .call) parser.frames[group].walrus = true;

        return .invalid_target;
    }

    fn walrus_bad_call_target(parser: *Parser, frame: *const Frame) void {
        assert(parser.version.at_least(.py310));
        assert(parse_hint.is_call_argument(frame));

        const is_positioned = frame.variant == .call and
            frame.positional_position < parser.count();

        const is_keyworded = frame.variant == .top and frame.keywords;
        const has_argument = is_positioned or is_keyworded;

        if (has_argument) {
            const argument_start = if (frame.variant == .call)
                frame.positional_position
            else
                parser.checkpoint_token_first(frame.checkpoint.?) orelse position_none;

            if (argument_start < parser.count()) {
                const target = if (parser.raw[argument_start] == .identifier)
                    parser.significant_scan(argument_start + 1)
                else
                    argument_start;

                parser.rule_error_count += 1;

                if (target < parser.count()) {
                    parser.record_token(target);

                    return;
                }
            }
        }

        parser.record(.unexpected_token);
    }

    fn empty_subscript_hint(parser: *Parser, context: GroupContext) ?Step {
        assert(parser.at(.bracket_open));
        assert(context.group < parser.frame_count);

        if (!parser.operand_held()) return null;
        if (parser.ahead(1) != .bracket_close) return null;
        return parser.juxtaposed_hint(context, .bracket_open);
    }

    fn juxtaposed_hint(parser: *Parser, context: GroupContext, kind: Kind) ?Step {
        assert(kind.is_token());
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);

        if (!parser.version.at_least(.py310)) return null;
        if (!is_comma_hint_operand(kind)) return null;
        if (!parser.operand_held()) return null;

        const bracketed = parse_hint.comma_hint_eligible(
            parser.frames[0..parser.frame_count],
            context,
            parser.version,
        );

        if (parse_legacy.expression_hint(parser, context, kind, bracketed)) return .done;
        if (bracketed) return parser.record_missing_comma(context, kind);
        return null;
    }

    fn record_missing_comma(parser: *Parser, context: GroupContext, kind: Kind) ?Step {
        assert(kind.is_token());
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);

        const second_position = parser.significant(parser.position);
        if (!parse_hint.can_parse_comma_second(parser.raw, second_position)) return null;

        parser.reduce_for(expression.power_conditional_left + 1);

        const top = parser.frames[parser.frame_count - 1];
        const in_invalid_equal = top.variant == .binary and top.token == .equal;

        if (in_invalid_equal) {
            parser.reduce_top();

            return .done;
        }

        if (top.variant == .conditional) {
            if (top.stage == 0) return null;
        }

        if (parser.value_count <= parse_hint.comma_values_min(&top)) return null;

        const checkpoint_first = parser.values[parser.value_count - 1];
        const span_first = parser.checkpoint_span(checkpoint_first) orelse return null;
        const token_first = parser.checkpoint_token_first(checkpoint_first) orelse return null;
        const dictionary_key_early = top.variant == .brace and top.dictionary and !top.keyed and
            !top.starred and !top.comprehension and !parser.version.at_least(.py315);

        const skip = parse_hint.comma_skip_action(&.{
            .diagnostics = parser.tree.diagnostics.const_slice(),
            .kind = kind,
            .raw = parser.raw,
            .second_position = second_position,
            .source = parser.source,
            .span_first = span_first,
            .token_first = token_first,
            .tokens = parser.tokens,
            .version = parser.version,
        });

        if (skip == .skip_plain) return null;
        if (dictionary_key_early) return parser.record_dictionary_key_early(span_first);

        const hint_span = switch (skip) {
            .none => span_first,
            .hint_from => |after_position| Span.between(.{
                .start = parser.tokens[after_position].offset,
                .stop = span_first.end(),
            }),
            .legacy => return parser.open_legacy(context, second_position, kind),
            .skip_plain => unreachable,
        };

        return parser.record_comma_hint(hint_span, second_position, kind);
    }

    fn record_comma_hint(parser: *Parser, hint_span: Span, second_position: u32, kind: Kind) Step {
        assert(hint_span.end() <= parser.source.len);
        assert(second_position < parser.count());

        const span_hint = parse_hint.comma_hint_span(
            parser.source,
            parser.tokens,
            parser.raw,
            hint_span,
            second_position,
            parser.version,
        );

        parser.rule_error_count += 1;
        parser.record_literal_span_detail(kind, span_hint, recovery.detail_comma_hint);

        return .done;
    }

    fn record_dictionary_key_early(parser: *Parser, span_first: Span) Step {
        assert(span_first.end() <= parser.source.len);
        assert(!parser.version.at_least(.py315));

        const offset = parse_hint.character_offset_last(parser.source, span_first);

        parser.rule_error_count += 1;
        parser.record_literal_span(.colon, .{ .offset = offset, .length = 0 });

        return .done;
    }

    fn open_legacy(parser: *Parser, context: GroupContext, second_position: u32, kind: Kind) Step {
        assert(context.base <= context.group);
        assert(context.group < parser.frame_count);
        assert(second_position < parser.count());
        assert(kind.is_token());

        const empty_subscript = kind == .bracket_open and parser.ahead(1) == .bracket_close;
        const fallback = if (empty_subscript)
            parser.significant_scan(second_position + 1)
        else
            second_position;
        const checkpoint = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.element = checkpoint;
        frame.element_values = parser.value_count;

        frame.keywords = parse_hint.enclosing_has_keywords(parser.frames[0..parser.frame_count], .{
            .base = context.base,
            .group = context.group,
        });

        frame.kind = .error_node;
        frame.operator_position = fallback;
        frame.plain = true;
        frame.power = expression.power_barrier;
        frame.signature.bare_position = parser.tree.diagnostics.count();
        frame.signature.position_first = parser.rule_error_count;
        frame.tuple = true;
        frame.unpacks = true;
        frame.values = parser.value_count;
        frame.variant = .legacy;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn if_operator(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.if_keyword));

        const owner = parse_hint.comprehension_if_owner(
            parser.frames[0..parser.frame_count],
            group,
            parser.version,
        ) orelse return parser.conditional();
        const frame = parser.frames[owner];

        parser.reduce_above(owner + 1);
        parser.clause_check(owner);
        parser.bump();
        parser.value_count = frame.values;
        parser.frames[owner].stage = 3;
        parser.frames[owner].element_values = frame.values;

        return .operand;
    }

    fn comma(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.comma));

        const frame = parser.frames[group];

        if (frame.variant == .lambda) {
            parser.reduce_above(group + 1);
            parser.default_check(group, false);
            parser.bump();
            parser.value_count = frame.values;

            if (frame.stage == 2) parser.frames[group].stage = 0;

            return .operand;
        }

        if (frame.variant == .top) {
            if (!frame.tuple) return .done;
        }

        if (frame.variant == .yield) {
            if (frame.kind == .yield_from) parser.record(.unexpected_token);
        }

        parser.reduce_above(group + 1);

        if (frame.comprehension) {
            if (frame.stage == 1) {
                if (!parser.operand_held()) parser.record(.expected_expression);

                parser.frames[group].slice = true;
                parser.value_count = frame.values;

                parser.bump();

                return .operand;
            }

            if (frame.variant == .call) {
                parser.comma_call_generator(group);
            } else {
                parser.comma_comprehension_record(&frame);
            }
        }

        const empty = parser.value_count == frame.element_values and !frame.slice;

        if (empty) parser.record(.expected_expression);

        parser.comma_loose_paren_record(&frame);

        const comma_position = parser.significant(parser.position);

        parser.brace_entry(group);
        parser.close_element(group);

        if (frame.variant == .call) parser.finish_call_positional(group);

        parser.bump();
        parser.comma_reset(&parser.frames[group], comma_position);

        if (frame.variant == .subscript) parser.frames[group].stage = 0;

        return .operand;
    }

    fn finish_call_positional(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .call);

        const frame = parser.frames[group];
        if (frame.positional_position >= parser.count()) return;

        parser.frames[group].positional_position = position_none;

        if (parser.finish_call_positional_frame(&frame)) {
            parser.frames[group].positional_seen = true;
        }
    }

    fn finish_call_positional_frame(parser: *Parser, frame: *const Frame) bool {
        assert(frame.variant == .call);
        assert(parser.tokens.len == parser.raw.len);

        if (!parser.version.at_least(.py310)) return false;
        if (frame.positional_position >= parser.count()) return false;
        if (parser.rule_error_count > frame.positional_rule) return true;

        if (parser.tree.diagnostics.count() <= frame.positional_diag) {
            parser.record_positional_after_keyword();

            return true;
        }

        const diag_first = parser.tree.diagnostics.get(frame.positional_diag);

        if (parse_hint.bad_positional_target(
            parser.tokens,
            parser.raw,
            frame.positional_position,
            frame.walrus,
            diag_first,
        )) |target_position| {
            parser.tree.diagnostics.truncate(frame.positional_diag);
            parser.record_token(target_position);

            return false;
        }

        return true;
    }

    fn comma_call_generator(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .call);

        if (parser.frames[group].elements > 0) parser.clause_check(group);

        parser.close_clause(group);
        parser.frames[group].comprehension = false;
        parser.frames[group].stage = 0;

        if (parser.frames[group].elements > 0) return;

        parser.frames[group].assert_expression = true;
        parser.frames[group].colon_position = parser.significant(parser.position) + 1;
        parser.frames[group].signature.bare_position = parser.tree.diagnostics.count();
        parser.frames[group].signature.position_first = parser.rule_error_count;
    }

    fn comma_comprehension_record(parser: *Parser, frame: *const Frame) void {
        assert(frame.comprehension);
        assert(frame.stage != 1);

        if (frame.variant == .call) {
            if (frame.elements > 0) return;

            if (parser.checkpoint_span(frame.content.?)) |span| {
                parser.record_ast_38_span(.comma, span);

                return;
            }
        }

        if (parser.brace_star_comp_record(frame)) return;
        if (parser.record_starred_comp_delim(frame)) return;

        parser.record(.unexpected_token);
    }

    fn comma_loose_paren_record(parser: *Parser, frame: *const Frame) void {
        assert(frame.is_group());
        assert(parser.tokens.len == parser.raw.len);

        if (frame.variant != .paren) return;
        if (frame.comprehension) return;
        if (!frame.loose) return;

        if (parse_hint.comma_loose_paren_hit(
            parser.tokens,
            parser.raw,
            frame,
            parser.version,
        )) |hit| {
            parser.record_literal_span(hit.kind, hit.span);
        } else {
            parser.record(.unexpected_token);
        }
    }

    fn comma_reset(parser: *Parser, held: *Frame, comma_position: u32) void {
        assert(held.is_group());
        assert(comma_position <= parser.count());

        if (held.variant != .call) held.colon_position = position_none;

        held.comma_position = comma_position;
        held.element_kw = false;
        held.elements += 1;
        held.for_diag = position_none;
        held.for_in_position = position_none;
        held.for_position = position_none;
        held.keyed = false;
        held.loose = false;
        held.narrowed_star = false;
        held.positional_diag = position_none;
        held.positional_position = position_none;
        held.star_position = position_none;
        held.starred = false;
        held.walrus = false;
        held.element = parser.anchor();
        parser.value_count = held.values;
        held.element_values = parser.value_count;
    }

    fn attribute(parser: *Parser) Step {
        assert(parser.at(.dot));
        assert(parser.value_count <= expression.value_count_max);

        if (!parser.operand_held()) return .done;

        const checkpoint = parser.values[parser.value_count - 1];
        const dot_position = parser.significant(parser.position);
        const is_named = parser.ahead(1) == .identifier;
        const before_dot = if (is_named) null else parser.checkpoint_span(checkpoint);

        parser.events.start_at(checkpoint, .attribute);
        parser.bump();

        if (!parser.eat(.identifier)) {
            switch (parse_hint.attribute_error_hit(
                parser.source,
                parser.frames[0..parser.frame_count],
                before_dot,
                .{
                    .count = parser.count(),
                    .dot_position = dot_position,
                    .group = parser.innermost_group(0),
                },
                parser.version,
            )) {
                .expected_identifier => parser.record(.expected_identifier),
                .literal => |hit| parser.record_literal_span(hit.kind, hit.span),
                .token => |position| parser.record_token(position),
            }
        }

        parser.events.finish();

        return .operator;
    }

    fn operand_held(parser: *Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.value_count <= expression.value_count_max);

        if (parser.value_count <= parser.frames[parser.frame_count - 1].values) return false;

        var position = parser.significant(parser.position);

        for (0..position) |_| {
            position -= 1;

            const kind = parser.raw[position];
            if (kind == .comment) continue;

            return kind == .identifier or kind == .f_string_end or kind == .string_format or
                expression.is_literal(kind) or is_closer(kind);
        }

        return false;
    }

    fn trailer(parser: *Parser, variant: Variant) Step {
        assert(variant == .call or variant == .subscript);
        assert(parser.value_count <= expression.value_count_max);

        if (!parser.operand_held()) return .done;

        const checkpoint = parser.values[parser.value_count - 1];

        parser.value_count -= 1;

        return parser.open_group(variant, checkpoint);
    }

    fn colon(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.colon));

        const colon_position = parser.significant(parser.position);
        const owner = parse_hint.colon_owner(parser.frames[0..parser.frame_count], group) orelse {
            _ = parser.record_starred_comp_delim(&parser.frames[group]);

            return .done;
        };
        const frame = parser.frames[owner];
        const lambda_format_pre312 = frame.variant == .lambda and frame.in_formatted and
            !parser.version.at_least(.py312);

        if (lambda_format_pre312) {
            parser.record(.unexpected_token);

            return .done;
        }

        const filled = frame.keyed or frame.plain or frame.comprehension;
        const star_key_315 = frame.variant == .brace and frame.starred and
            parser.version.at_least(.py315);
        const bad_brace_colon = frame.variant == .brace and filled and !star_key_315;

        if (bad_brace_colon) {
            const handled = parser.brace_star_comp_record(&frame) or
                parser.record_starred_comp_delim(&frame);
            if (!handled) parser.record(.unexpected_token);
        }

        const marked = (frame.variant == .brace or frame.variant == .subscript) and
            (frame.starred or frame.walrus);
        if (marked) parser.colon_marked_record(&frame);

        parser.reduce_above(owner + 1);

        if (frame.variant == .brace) {
            if (parser.value_count == frame.element_values) parser.record(.expected_expression);
        }

        if (frame.variant == .lambda) parser.default_check(owner, true);

        parser.bump();
        parser.colon_advance(.{ .colon_position = colon_position, .owner = owner });

        return .operand;
    }

    fn colon_advance(parser: *Parser, options: struct { colon_position: u32, owner: u32 }) void {
        assert(options.owner < parser.frame_count);
        assert(options.colon_position < parser.count());

        const frame = parser.frames[options.owner];

        switch (frame.variant) {
            .lambda => {
                if (frame.signature.bare) {
                    const report_bare = parser.version == .py38 and
                        frame.signature.bare_position < parser.count();
                    const position = if (report_bare)
                        frame.signature.bare_position
                    else
                        options.colon_position;

                    parser.rule_error_count += 1;
                    parser.record_token(position);
                }

                parser.frames[options.owner].stage = 1;
                parser.frames[options.owner].content = parser.anchor();
            },
            .brace => if (!frame.comprehension) {
                parser.frames[options.owner].colon_position = options.colon_position;
                parser.frames[options.owner].dictionary = true;
                parser.frames[options.owner].keyed = true;
            },
            .subscript => {
                if (frame.stage >= slice_colon_count_max) {
                    parser.record_token(options.colon_position);
                }

                parser.frames[options.owner].slice = true;
                parser.frames[options.owner].stage = frame.stage + 1;
            },
            else => unreachable,
        }
    }

    fn colon_marked_record(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .brace or frame.variant == .subscript);
        assert(frame.starred or frame.walrus);

        const element_span = if (frame.element) |checkpoint|
            parser.checkpoint_span(checkpoint)
        else
            null;

        if (parse_hint.colon_marked_hit(parser.tokens, frame, element_span, parser.version)) |hit| {
            parser.record_literal_span(hit.kind, hit.span);
        } else {
            parser.record(.unexpected_token);
        }
    }

    fn default_check(parser: *Parser, group: u32, at_colon: bool) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .lambda);

        const frame = parser.frames[group];
        if (frame.stage != 2) return;
        if (parser.value_count != frame.element_values) return;

        const report_equal = !at_colon and parser.version.at_least(.py311) and
            frame.operator_position < parser.count();

        if (report_equal) {
            parser.rule_error_count += 1;
            parser.record_literal_span(.equal, parser.tokens[frame.operator_position].span());
        } else {
            parser.record(.expected_expression);
        }
    }

    fn brace_entry(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_group());

        const frame = parser.frames[group];
        if (frame.variant != .brace) return;
        if (frame.comprehension) return;

        if (frame.loose) parser.brace_entry_loose(&frame);

        const needs_element = !frame.keyed and frame.element != null;
        const element_span = if (needs_element) parser.checkpoint_span(frame.element.?) else null;

        switch (parse_hint.brace_entry_action(
            parser.source,
            parser.tokens,
            parser.raw,
            &frame,
            element_span,
            parser.value_count,
            parser.version,
        )) {
            .none => {},
            .expected_expression => parser.record(.expected_expression),
            .unexpected_token => parser.record(.unexpected_token),
            .record_colon => |span| {
                parser.rule_error_count += 1;
                parser.record_literal_span(.colon, span);
            },
        }

        if (!frame.keyed) {
            if (parser.value_count != frame.element_values) parser.frames[group].plain = true;
        }
    }

    fn brace_entry_loose(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .brace);
        assert(frame.loose);

        const element_span = if (frame.element) |checkpoint|
            parser.checkpoint_span(checkpoint)
        else
            null;

        if (parse_hint.brace_entry_loose_hit(
            parser.tokens,
            parser.raw,
            frame,
            element_span,
            parser.version,
        )) |hit| {
            parser.record_literal_span(hit.kind, hit.span);
        } else {
            parser.record(.unexpected_token);
        }
    }

    fn comprehension_for(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.current() != null);

        var held = group;

        for (0..expression.depth_max) |_| {
            if (held >= parser.frame_count) return .done;
            if (parser.frames[held].variant != .lambda) break;
            if (held == 0) return .done;

            parser.reduce_above(held);

            if (parser.frame_count == 0) return .done;

            held = parser.innermost_group(0);
        }

        const frame = parser.frames[held];

        switch (frame.variant) {
            .formatted => if (!frame.comprehension) {
                if (frame.stage != field_stage_expression) return .done;
            },
            .lambda, .top, .yield => return .done,
            else => {},
        }

        const for_position = parser.significant(parser.position);
        const has_in = frame.is_bracketed() and
            parse_hint.comp_for_has_in(parser.raw, for_position, frame.closer);

        parser.comprehension_for_check(.{ .for_position = for_position, .held = held }, has_in);
        parser.reduce_above(held + 1);

        const call_walrus_38 = frame.variant == .call and frame.walrus and
            !parser.version.at_least(.py39);
        if (call_walrus_38) parser.record(.unexpected_token);

        parser.clause_check(held);

        if (!frame.comprehension) {
            const paired = frame.variant == .brace and frame.keyed and !frame.starred;
            const owed: u32 = if (paired) 2 else 1;
            const short = parser.value_count < frame.element_values + owed;

            if (short) {
                const defer_short = frame.elements > 0 and !has_in and
                    parser.version.at_least(.py310);

                if (!defer_short) parser.record(.expected_expression);
            }
        }

        parser.close_clause(held);
        parser.comprehension_for_open(&parser.frames[held], for_position, has_in);

        return .operand;
    }

    fn comprehension_for_check(
        parser: *Parser,
        options: struct { for_position: u32, held: u32 },
        has_in: bool,
    ) void {
        assert(options.held < parser.frame_count);
        assert(options.for_position < parser.count());

        const frame = parser.frames[options.held];
        const call_generator_defer = frame.variant == .call and frame.elements > 0 and
            !frame.element_kw and !frame.comprehension;

        if (call_generator_defer) {
            parser.frames[options.held].for_diag = parser.tree.diagnostics.count();

            parser.frames[options.held].for_element_offset = if (parser.checkpoint_span(
                frame.element.?,
            )) |span|
                span.offset
            else
                parser.tokens[options.for_position].offset;
            parser.frames[options.held].for_in_position = position_none;
            parser.frames[options.held].for_position = options.for_position;
            parser.frames[options.held].for_rule = parser.rule_error_count;

            return;
        }

        switch (parse_hint.comp_for_misplaced_action(
            parser.raw,
            &frame,
            options.for_position,
            has_in,
            parser.version,
        )) {
            .none => {},
            .misplaced => parser.record_comprehension_misplaced(&frame),
            .unexpected => parser.record(.unexpected_token),
        }

        if (frame.variant == .call) {
            if (frame.element_kw) parser.frames[options.held].element_kw = false;
        }
    }

    fn comprehension_for_open(
        parser: *Parser,
        held: *Frame,
        for_position: u32,
        has_in: bool,
    ) void {
        assert(held.is_group());
        assert(for_position <= parser.count());

        parser.value_count = held.values;
        held.element_values = parser.value_count;

        const clause = parser.anchor();

        _ = parser.eat(.async_keyword);

        parser.bump();

        const element = parser.anchor();

        const star_comp_first = !held.comprehension and held.starred and
            parser.version.at_least(.py310) and !parser.version.at_least(.py315);

        if (star_comp_first) held.colon_position = for_position;

        held.clause = clause;
        held.comprehension = true;
        held.element = element;
        held.loose = false;
        held.narrowed_star = false;
        held.slice = false;
        held.stage = 1;

        const call_kw = held.variant == .call and (held.keywords or held.unpacked);
        const call_position_for = held.variant == .call and held.elements > 0 and !call_kw;
        const record_for = (!has_in and (held.elements > 0 or held.variant == .subscript) and
            !call_kw) or call_position_for;

        held.star_position = if (record_for) for_position else position_none;
        held.starred = false;
    }

    fn comprehension_in(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.in_keyword));

        parser.reduce_above(group + 1);

        const held = parser.value_count > parser.frames[group].element_values;
        const targetless = !held and !parser.frames[group].slice;

        if (targetless) {
            const frame = parser.frames[group];
            const star_for = parser.version.at_least(.py310) and
                !parser.version.at_least(.py315) and
                frame.star_position_first < parser.count() and
                frame.colon_position < parser.count();

            if (star_for) {
                parser.record_token(frame.colon_position);
            } else {
                parser.record(.expected_expression);
            }
        }

        if (parser.frames[group].slice) {
            if (parser.version.at_least(.py313)) {
                if (parser.checkpoint_token_range(parser.frames[group].element.?)) |extent| {
                    if (parse_hint.comp_target_star_313(
                        parser.tokens,
                        parser.raw,
                        .{ .end = extent.last + 1, .start = extent.first },
                    )) |star_span| {
                        parser.rule_error_count += 1;
                        parser.record_literal_span(.star, star_span);
                    }
                }
            }

            parser.enclose(parser.frames[group].element.?, .tuple);
            parser.frames[group].slice = false;
        }

        parser.bump();
        parser.frames[group].stage = 2;
        parser.frames[group].element_values = parser.value_count;

        if (parser.frames[group].for_diag != position_none) {
            if (parser.frames[group].for_in_position == position_none) {
                parser.frames[group].for_in_position = parser.significant(parser.position);
            }
        }

        return .operand;
    }

    fn clause_check(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_group());

        const frame = parser.frames[group];
        if (!frame.comprehension) return;

        if (frame.for_diag != position_none) {
            if (parser.clause_check_call_generator(group)) return;
        }

        const complete = frame.stage >= 2 and parser.value_count > frame.element_values;

        if (!complete) {
            const has_target = parser.value_count > frame.element_values or frame.slice;
            const star_for = frame.stage == 1 and parser.version.at_least(.py310) and
                !parser.version.at_least(.py315) and
                !(has_target and parser.version.at_least(.py313)) and
                frame.star_position_first < parser.count() and
                frame.colon_position < parser.count();
            const report_for = parse_hint.clause_check_reports_for(
                &frame,
                has_target,
                parser.count(),
                parser.version,
            );

            if (star_for) {
                parser.record_token(frame.colon_position);
            } else if (report_for) {
                parser.record_token(frame.star_position);
            } else if (parser.brace_star_comp_record(&frame)) {} else {
                parser.record(.expected_expression);
            }
        }
    }

    fn clause_check_call_generator(parser: *Parser, group: u32) bool {
        assert(group < parser.frame_count);
        assert(parser.frames[group].for_diag != position_none);

        const frame = parser.frames[group];

        parser.frames[group].for_diag = position_none;

        return parser.clause_check_call_generator_frame(&frame);
    }

    fn clause_check_call_generator_frame(parser: *Parser, frame: *const Frame) bool {
        assert(frame.variant == .call);
        assert(frame.for_diag != position_none);

        const diags = parser.tree.diagnostics.const_slice();
        const had_diag = diags.len > frame.for_diag;
        const has_in_position = frame.stage >= 2 and frame.for_in_position < parser.count();
        const in_offset = if (has_in_position) parser.tokens[frame.for_in_position].offset else 0;
        const diag_first = if (had_diag) diags[frame.for_diag] else null;
        const target_ok = has_in_position and
            (diag_first == null or diag_first.?.span.offset >= in_offset);
        const iterable_ok = target_ok and parser.value_count > frame.element_values and
            (diag_first == null or parse_hint.has_valid_expression_prefix(
                parser.tokens,
                parser.raw,
                .{ .limit_offset = diag_first.?.span.offset, .start = frame.for_in_position },
            ));

        if (iterable_ok) {
            const end = parse_hint.scan_item_end(
                parser.source,
                parser.tokens,
                parser.raw,
                frame.for_position,
            );

            if (parser.version.at_least(.py39)) parser.rule_error_count += 1;

            parser.record_ast_38_span(
                .for_keyword,
                .between(.{ .start = frame.for_element_offset, .stop = end }),
            );

            return true;
        }

        if (!had_diag) return false;

        const report_for_310 = parser.version.at_least(.py310) and !frame.keywords and
            !frame.unpacked and parser.rule_error_count == frame.for_rule and
            frame.for_position < parser.count();

        if (report_for_310) {
            parser.tree.diagnostics.truncate(frame.for_diag);
            parser.record_token(frame.for_position);
        }

        return true;
    }

    fn comparison(parser: *Parser, width: u32) Step {
        assert(width >= 1);
        assert(width <= 2);

        const outcome = parser.binary(.{
            .kind = .compare,
            .left = expression.power_compare_left,
            .right = expression.power_compare_right,
            .token = .in_keyword,
        });

        for (1..width) |_| parser.bump();

        return outcome;
    }

    fn conditional(parser: *Parser) Step {
        assert(parser.at(.if_keyword));
        assert(parser.frame_count > 0);

        parser.reduce_for(expression.power_conditional_left);

        if (parser.frame_count > 0) {
            const top = parser.frames[parser.frame_count - 1];
            const nested_cond_pre310 = top.variant == .conditional and top.stage == 0 and
                !parser.version.at_least(.py310);

            if (nested_cond_pre310) parser.record(.unexpected_token);
        }

        if (!parser.operand_held()) {
            parser.record(.expected_expression);
            parser.bump();

            return .operand;
        }

        const values = parser.value_count - 1;
        var frame: Frame = .empty;

        frame.checkpoint = parser.values[values];
        frame.kind = .if_exp;
        frame.operator_position = parser.significant(parser.position);
        frame.power = expression.power_conditional_right;
        frame.values = values;
        frame.variant = .conditional;

        parser.conditional_narrowing(&frame);

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn conditional_narrowing(parser: *Parser, frame: *Frame) void {
        assert(frame.variant == .conditional);
        assert(parser.frame_count > 0);

        if (parser.narrowed()) {
            const top = parser.frames[parser.frame_count - 1];
            const unary_starred = top.variant == .unary and top.kind == .starred;

            if (unary_starred) {
                if (parser.version.at_least(.py315)) {
                    frame.narrowed_star = true;
                    frame.star_position = parser.checkpoint_token_first(top.checkpoint.?) orelse
                        position_none;
                } else if (parser.version == .py39) {
                    parser.record_narrowed();
                } else {
                    parser.record(.unexpected_token);
                }
            } else {
                frame.plain = true;
                parser.record(.unexpected_token);
            }
        } else if (parser.defer_loose()) |owner| {
            const operator_position = parser.significant(parser.position);

            if (parser.frames[owner].colon_position == position_none) {
                parser.frames[owner].colon_position = operator_position;
            }

            if (parser.frames[owner].variant == .brace) {
                frame.keyed = true;
                frame.star_position = operator_position;
            } else {
                parser.frames[owner].loose = true;
            }
        } else {}
    }

    fn conditional_else(parser: *Parser, base: u32) Step {
        assert(base < parser.frame_count);
        assert(parser.at(.else_keyword));

        var index = parser.frame_count;

        while (index > base) {
            index -= 1;

            if (parser.frames[index].variant == .conditional) {
                if (parser.frames[index].stage != 0) return .done;

                const empty_cond = index + 1 == parser.frame_count and
                    parser.value_count < parser.frames[index].values + 2;

                if (empty_cond) parser.record(.expected_expression);

                parser.reduce_above(index + 1);
                parser.conditional_broken_hint(&parser.frames[index]);

                const brace_keyed = parser.frames[index].keyed and index > 0 and
                    parser.frames[index - 1].variant == .brace;

                if (brace_keyed) {
                    parser.frames[index - 1].loose = true;
                    parser.frames[index - 1].narrowed_star = true;
                }

                parser.bump();
                parser.frames[index].stage = 1;

                return .operand;
            }

            if (parser.frames[index].is_group()) break;
        }

        return .done;
    }

    fn conditional_broken_hint(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .conditional);
        assert(parser.tokens.len == parser.raw.len);

        const cp_span = if (frame.checkpoint) |checkpoint|
            parser.checkpoint_span(checkpoint)
        else
            null;

        const span = parse_hint.conditional_broken_span(
            parser.tokens,
            parser.raw,
            parser.tree.diagnostics.const_slice(),
            frame,
            cp_span,
            parser.value_count,
            parser.version,
        ) orelse return;

        parser.rule_error_count += 1;
        parser.record_literal_span(.if_keyword, span);
    }

    fn unary(parser: *Parser, kind: Kind, power: u8) Step {
        assert(kind.is_node());
        assert(power > expression.power_barrier);

        const checkpoint = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.kind = kind;
        frame.operator_position = parser.significant(parser.position);
        frame.power = power;
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn narrowed(parser: *Parser) bool {
        assert(parser.frame_count <= expression.depth_max);

        return parse_hint.narrowed(parser.frames[0..parser.frame_count], parser.version);
    }

    fn defer_loose(parser: *const Parser) ?u32 {
        assert(parser.frame_count <= expression.depth_max);

        return parse_hint.defer_loose(parser.frames[0..parser.frame_count], parser.version);
    }

    fn merges(parser: *Parser, operator: BinaryOperator) bool {
        assert(operator.kind.is_node());
        assert(operator.token.is_token());

        if (parser.frame_count == 0) return false;

        const top = parser.frames[parser.frame_count - 1];
        if (top.variant != .binary) return false;
        if (top.kind != operator.kind) return false;

        return switch (operator.kind) {
            .compare, .match_or => true,
            .bool_op => top.token == operator.token,
            else => false,
        };
    }

    fn binary(parser: *Parser, infix: BinaryInfix) Step {
        assert(infix.kind.is_node());
        assert(infix.left != infix.right);
        assert(infix.token.is_token());

        const operator: BinaryOperator = .{ .kind = infix.kind, .token = infix.token };

        while (parser.frame_count > 0) {
            if (parser.merges(operator)) break;

            const top = parser.frames[parser.frame_count - 1];
            if (top.power == expression.power_barrier) break;
            if (top.power < infix.left) break;

            parser.reduce_top();
        }

        if (!parser.operand_held()) {
            parser.record(.expected_expression);
            parser.bump();

            return .operand;
        }

        if (parser.merges(operator)) {
            const top = &parser.frames[parser.frame_count - 1];
            const chained = parser.value_count == top.values + binary_value_count;

            if (!chained) parser.record(.expected_expression);

            top.elements += 1;
            parser.value_count = top.values + 1;

            parser.bump();

            return .operand;
        }

        if (infix.left < expression.power_bar_left) {
            if (parser.narrowed()) {
                parser.record_narrowed();
            } else {
                if (parser.defer_loose()) |owner| {
                    parser.frames[owner].loose = true;

                    if (parser.frames[owner].colon_position == position_none) {
                        parser.frames[owner].colon_position = parser.significant(parser.position);
                    }
                }
            }
        }

        const values = parser.value_count - 1;
        var frame: Frame = .empty;

        frame.checkpoint = parser.values[values];
        frame.elements = 1;
        frame.kind = infix.kind;
        frame.operator_position = parser.significant(parser.position);
        frame.power = infix.right;
        frame.token = infix.token;
        frame.values = values;
        frame.variant = .binary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn open_group(parser: *Parser, variant: Variant, checkpoint: Checkpoint) Step {
        assert(checkpoint.index <= parser.events.count());

        const opener = parser.current() orelse .paren_open;
        const opener_position = parser.significant(parser.position);
        const bracket = parser.anchor();

        parser.bump();

        const content = parser.anchor();
        var frame: Frame = .empty;

        frame.bracket = bracket;
        frame.checkpoint = checkpoint;
        frame.closer = expression.closer_of(opener);
        frame.content = content;
        frame.element = content;
        frame.element_values = parser.value_count;
        frame.operator_position = opener_position;
        frame.values = parser.value_count;
        frame.variant = variant;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn close_clause(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_group());

        const clause = parser.frames[group].clause orelse return;

        parser.enclose(clause, .comprehension);
        parser.frames[group].clause = null;
    }

    fn close_element(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_group());

        const frame = parser.frames[group];
        if (frame.variant != .subscript) return;
        if (!frame.slice) return;

        parser.enclose(frame.element.?, .slice);
        parser.frames[group].slice = false;
    }

    fn close_group(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_bracketed());

        parser.reduce_above(group + 1);
        parser.brace_entry(group);
        parser.clause_check(group);
        parser.close_clause(group);

        if (parser.frames[group].variant == .call) parser.finish_call_positional(group);

        const held = parser.frames[group];
        const indexless = held.variant == .subscript and !held.slice and held.elements == 0 and
            parser.value_count == held.values;

        parser.close_element(group);

        const frame = parser.frames[group];
        const seen = parser.value_count -% frame.values;
        const lone = frame.variant == .paren and frame.elements == 0 and frame.starred;
        const loose = frame.variant == .paren and frame.loose;
        const bare = ((lone and parser.version.at_least(.py39)) or loose) and !frame.comprehension;
        const unwrap_starred = lone and !loose and !frame.comprehension and
            !parser.version.at_least(.py39) and parse_hint.sole_starred(
            parser.events,
            parser.values[0..parser.value_count],
            &frame,
            seen,
        );
        const bare_generator_call = frame.variant == .call and frame.assert_expression;
        const brace_315 = frame.variant == .brace and parser.version.at_least(.py315);

        if (bare) parser.close_group_bare(&frame);

        if (indexless) parser.record(.expected_expression);
        if (bare_generator_call) parser.finish_call_bare_generator(&frame);
        if (brace_315) parser.brace_star_close_315(&frame);

        parser.frame_count = group;

        if (unwrap_starred) {
            parser.close_starred_paren(group, &frame);

            return;
        }

        if (frame.variant == .subscript) {
            const listed = frame.elements > 0 or frame.starred;

            if (listed) parser.enclose(frame.content.?, .tuple);
        }

        const kind = expression.group_kind(&frame, seen);
        const generator = frame.variant == .call and frame.comprehension;

        parser.events.start_at(frame.checkpoint.?, kind);

        if (generator) parser.events.start_at(frame.bracket.?, .generator_exp);

        parser.bump();
        parser.events.finish();

        if (generator) parser.events.finish();

        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn close_group_bare(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .paren);
        assert(frame.content != null);

        if (parser.checkpoint_span(frame.content.?)) |span| {
            const closer_position = parser.significant(parser.position);

            const closer_offset = if (closer_position < parser.count())
                parser.tokens[closer_position].offset
            else
                @as(u32, @intCast(parser.source.len));

            const failed_inside = parse_hint.has_diag_in_range(
                parser.tree.diagnostics.const_slice(),
                .{ .start = span.offset, .stop = closer_offset },
            );

            if (failed_inside) return;

            parser.rule_error_count += 1;
            parser.record_literal_span(.star, span);
        } else {
            parser.rule_error_count += 1;
            parser.record(.unexpected_token);
        }
    }

    fn finish_call_bare_generator(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .call);
        assert(frame.assert_expression);

        const generator_span = parser.checkpoint_span(frame.content.?) orelse return;

        if (parser.version == .py38) {
            parser.record_ast_38_span(.comma, generator_span);

            return;
        }

        if (!parse_hint.bare_generator_should_finish(&.{
            .diagnostics = parser.tree.diagnostics.const_slice(),
            .frame = frame,
            .raw = parser.raw,
            .rest_end = parser.position,
            .rule_count = parser.rule_error_count,
            .source = parser.source,
            .tokens = parser.tokens,
            .version = parser.version,
        })) return;

        parser.tree.diagnostics.truncate(frame.signature.bare_position);
        parser.rule_error_count = frame.signature.position_first;
        parser.record_literal_span(.comma, generator_span);
    }

    fn brace_star_close_315(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .brace);
        assert(parser.version.at_least(.py315));

        const cut = parse_hint.brace_star_close_cut_315(
            parser.tokens,
            parser.raw,
            frame,
            parser.position,
            parser.tree.diagnostics.const_slice(),
        ) orelse return;

        parser.tree.diagnostics.truncate(cut);
        parser.record_token(frame.star_position_first);
    }

    fn close_starred_paren(parser: *Parser, group: u32, frame: *const Frame) void {
        assert(group == parser.frame_count);
        assert(frame.variant == .paren);
        assert(frame.starred);
        assert(!parser.version.at_least(.py39));

        parser.bump();
        parser.value_count = frame.values;

        if (group > 0) {
            const outer = &parser.frames[group - 1];

            const nested = outer.variant == .paren and outer.elements == 0 and
                !outer.comprehension and parser.value_count == outer.element_values;

            if (nested) outer.starred = true;
        }

        parser.push_value(frame.checkpoint.?);
    }

    fn reduce_top(parser: *Parser) void {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        parser.frame_count -= 1;

        const frame = parser.frames[parser.frame_count];
        const bad_equal = frame.variant == .binary and frame.token == .equal;
        const assert_walrus = frame.variant == .binary and
            frame.kind == .named_expr and frame.assert_expression;

        if (bad_equal) {
            parser.reduce_invalid_equal(&frame);
        } else if (assert_walrus) {
            parser.reduce_assert_walrus(&frame);
        } else {
            const bad_walrus = frame.variant == .binary and
                frame.kind == .named_expr and frame.loose;

            if (bad_walrus) {
                parser.reduce_invalid_walrus(&frame);
            } else if (frame.variant == .legacy) {
                parser.reduce_legacy(&frame);
            } else {
                parser.reduce_frame_tail(&frame, parse_hint.reduce_frame_owed(&frame));
            }
        }

        const lambda_format_312 = frame.variant == .lambda and frame.in_formatted and
            parser.version.at_least(.py312) and parser.rule_error_count == frame.for_rule and
            frame.for_position < parser.count();
        const bodiless = !lambda_format_312 and frame.variant == .lambda and !parser.bodied(&frame);

        if (lambda_format_312) {
            parser.tree.diagnostics.truncate(frame.for_diag);
            parser.record_token(frame.for_position);
        } else if (bodiless) {
            const report_equal = frame.stage == 2 and
                parser.value_count == frame.element_values and
                parser.version.at_least(.py311) and frame.operator_position < parser.count();

            if (report_equal) {
                parser.rule_error_count += 1;
                parser.record_literal_span(.equal, parser.tokens[frame.operator_position].span());
            } else {
                parser.record(.expected_expression);
            }
        } else {}

        if (frame.variant == .call) parser.reduce_call_tail(&frame);

        if (frame.variant == .yield) {
            if (frame.elements > 0) parser.enclose(frame.content.?, .tuple);
        }

        parser.enclose(frame.checkpoint.?, frame.kind);
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn reduce_call_tail(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .call);
        assert(parser.tokens.len == parser.raw.len);

        if (frame.for_diag != position_none) _ = parser.clause_check_call_generator_frame(frame);

        if (frame.positional_position < parser.count()) {
            _ = parser.finish_call_positional_frame(frame);
        }

        if (frame.assert_expression) {
            const finish = parser.version == .py39 or
                parser.find_matching_closer(.paren_close) != null;
            if (finish) parser.finish_call_bare_generator(frame);
        }
    }

    fn reduce_frame_tail(parser: *Parser, frame: *const Frame, owed: u32) void {
        assert(frame.checkpoint != null);
        assert(owed <= 3);

        if (parser.value_count < frame.values + owed) {
            parser.reduce_short(frame);

            return;
        }

        const star_310 = parser.version == .py310 and frame.variant == .unary and
            frame.kind == .starred and parser.frame_count > 0 and
            parser.rule_error_count == frame.elements and frame.operator_position < parser.count();

        if (star_310) parser.reduce_star_fail_310(frame.operator_position);

        const narrowed_conditional = frame.variant == .conditional and frame.stage == 1 and
            frame.narrowed_star and frame.star_position < parser.count();

        if (narrowed_conditional) {
            const start = parser.tokens[frame.star_position].offset;
            const end = parser.emitted_end_last() orelse start;

            parser.rule_error_count += 1;
            parser.record_literal_span(.star, .between(.{ .start = start, .stop = end }));
        }
    }

    fn reduce_star_fail_310(parser: *Parser, star_position: u32) void {
        assert(parser.version == .py310);
        assert(star_position < parser.count());
        assert(parser.frame_count > 0);

        const owner = parser.frames[parser.frame_count - 1];
        const in_arguments = (owner.variant == .call or owner.variant == .class_arguments) and
            owner.elements > 0;
        if (!in_arguments) return;

        const content = owner.content orelse return;
        const cut = parse_hint.call_star_fail_cut_310(
            parser.tokens,
            parser.raw,
            star_position,
            parser.tree.diagnostics.const_slice(),
        ) orelse return;
        const span = parser.checkpoint_span(content) orelse return;

        parser.tree.diagnostics.truncate(cut);
        parser.record_literal_span(.star, span);
    }

    fn reduce_short(parser: *Parser, frame: *const Frame) void {
        assert(parser.tokens.len == parser.raw.len);
        assert(frame.checkpoint != null);

        if (parse_hint.short_keyword_span(
            parser.tokens,
            parser.raw,
            frame,
            parser.version,
        )) |span| {
            const in_bare_generator = parser.frame_count > 0 and
                parser.frames[parser.frame_count - 1].variant == .call and
                parser.frames[parser.frame_count - 1].assert_expression;

            if (!in_bare_generator) parser.rule_error_count += 1;

            parser.record_literal_span(.equal, span);

            return;
        }

        const cp_span = if (frame.checkpoint) |checkpoint|
            parser.checkpoint_span(checkpoint)
        else
            null;

        switch (parse_hint.short_conditional_action(&.{
            .at_colon = parser.at(.colon),
            .checkpoint_span = cp_span,
            .diagnostics = parser.tree.diagnostics.const_slice(),
            .emitted_end = parser.emitted_end_last(),
            .frame = frame,
            .raw = parser.raw,
            .significant_position = parser.significant(parser.position),
            .source_length = @intCast(parser.source.len),
            .tokens = parser.tokens,
            .value_count = parser.value_count,
            .version = parser.version,
        })) {
            .none => {},
            .stop => return,
            .record => |hit| {
                if (hit.bump_rule) parser.rule_error_count += 1;

                parser.record_literal_span(.if_keyword, hit.span);

                return;
            },
        }

        if (parser.target_binary_short(frame)) return;
        if (parser.starred_short_check(frame)) return;

        if (parse_hint.formatted_backtrack_span(
            parser.tokens,
            parser.raw,
            parser.frames[0..parser.frame_count],
            frame,
            parser.significant_next,
            parser.version,
        )) |span| {
            parser.record_literal_span(parser.raw[frame.operator_position], span);
        } else {
            parser.record(.expected_expression);
        }
    }

    fn starred_short_check(parser: *Parser, frame: *const Frame) bool {
        assert(frame.checkpoint != null);
        assert(parser.tokens.len == parser.raw.len);

        const content_span = if (parser.frame_count > 0)
            if (parser.frames[parser.frame_count - 1].content) |checkpoint|
                parser.checkpoint_span(checkpoint)
            else
                null
        else
            null;

        switch (parse_hint.starred_short_action(
            parser.frames[0..parser.frame_count],
            frame,
            content_span,
            parser.current(),
            parser.version,
        )) {
            .none => return false,
            .bump_rule => {
                parser.rule_error_count += 1;

                return false;
            },
            .record_star => |span| {
                parser.record_literal_span(.star, span);

                return true;
            },
        }
    }

    fn target_binary_short(parser: *Parser, frame: *const Frame) bool {
        assert(frame.checkpoint != null);
        assert(parser.tokens.len == parser.raw.len);

        if (frame.operator_position >= parser.count()) return false;
        if (parser.frame_count == 0) return false;

        const owner = parser.frames[parser.frame_count - 1];
        const is_top_binary = frame.variant == .binary and owner.variant == .top and
            owner.target_op != .none;

        if (is_top_binary) parser.short_binary_operator_last = frame.operator_position;

        const hit = parse_hint.target_binary_short_hit(
            parser.events,
            parser.tokens,
            parser.raw,
            .{ .frame = frame, .owner = &owner },
            parser.version,
        ) orelse return false;

        parser.record_literal_span(hit.kind, hit.span);

        return true;
    }

    fn reduce_legacy(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .legacy);
        assert(frame.operator_position < parser.count());

        if (parser.rule_error_count > frame.signature.position_first) return;

        if (frame.keywords) {
            if (parser.tree.diagnostics.count() == frame.signature.bare_position) {
                parser.record(.unexpected_token);
            }

            return;
        }

        parser.tree.diagnostics.truncate(frame.signature.bare_position);

        if (parse_hint.legacy_dictionary_key_offset(
            parser.source,
            parser.events,
            parser.tokens,
            parser.frames[0..parser.frame_count],
        )) |offset| {
            parser.record_literal_span(.colon, .{ .offset = offset, .length = 0 });

            return;
        }

        parser.record_token(frame.operator_position);
    }

    fn reduce_invalid_equal(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .binary);
        assert(frame.token == .equal);

        const lhs_start = parser.lhs_start_offset(frame, parser.version.at_least(.py39));

        if (frame.plain) {
            const eq_span = parser.tokens[frame.operator_position].span();

            parser.reduce_invalid_equal_plain(frame, lhs_start, eq_span);

            return;
        }

        switch (parse_hint.invalid_equal_action(&.{
            .at_chained = parser.at(.equal) or parser.at(.colon_equal),
            .diagnostics = parser.tree.diagnostics.const_slice(),
            .emitted_end = parser.emitted_end_last(),
            .frame = frame,
            .lhs_start = lhs_start,
            .raw = parser.raw,
            .rule_count = parser.rule_error_count,
            .tokens = parser.tokens,
            .value_count = parser.value_count,
        })) {
            .none => {},
            .record_equal => |hit| {
                if (hit.diag_cut < parser.tree.diagnostics.count()) {
                    parser.tree.diagnostics.truncate(hit.diag_cut);
                }

                if (hit.bump_rule) parser.rule_error_count += 1;

                parser.record_literal_span(.equal, hit.span);
            },
            .record_span => |hit| {
                if (hit.diag_cut < parser.tree.diagnostics.count()) {
                    parser.tree.diagnostics.truncate(hit.diag_cut);
                }

                parser.rule_error_count = hit.rule_next;
                parser.record_literal_span(.equal, hit.span);
            },
        }
    }

    fn reduce_invalid_equal_plain(
        parser: *Parser,
        frame: *const Frame,
        lhs_start: u32,
        eq_span: Span,
    ) void {
        assert(frame.plain);
        assert(lhs_start <= eq_span.end());

        if (parser.version == .py38) {
            if (frame.colon_position < parser.tree.diagnostics.count()) return;

            if (parser.value_count < frame.values + binary_value_count) {
                parser.record(.expected_expression);

                return;
            }

            parser.rule_error_count += 1;
            parser.record_ast_38_span(
                .equal,
                .between(.{ .start = lhs_start, .stop = eq_span.end() }),
            );

            return;
        }

        parser.tree.diagnostics.truncate(frame.colon_position);
        parser.rule_error_count = frame.elements + 1;
        parser.record_between(.equal, .{ .start = lhs_start, .stop = eq_span.end() });
    }

    fn lhs_start_offset(parser: *const Parser, frame: *const Frame, unwrap: bool) u32 {
        assert(frame.checkpoint != null);
        assert(frame.operator_position < parser.count());

        return parse_hint.lhs_start_offset(
            parser.events,
            parser.tokens,
            parser.raw,
            frame,
            unwrap,
        );
    }

    fn reduce_assert_walrus(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .binary);
        assert(frame.kind == .named_expr);

        const eq_span = parser.tokens[frame.operator_position].span();

        if (parser.value_count < frame.values + binary_value_count) {
            parser.record(.expected_expression);

            return;
        }

        const lhs_start = parser.lhs_start_offset(frame, true);
        const rhs_end = parser.emitted_end_last() orelse eq_span.end();

        parser.rule_error_count += 1;
        parser.record_between(.colon_equal, .{ .start = lhs_start, .stop = rhs_end });
    }

    fn reduce_invalid_walrus(parser: *Parser, frame: *const Frame) void {
        assert(frame.variant == .binary);
        assert(frame.kind == .named_expr);
        assert(frame.loose);

        switch (parse_hint.invalid_walrus_action(
            parser.tokens,
            parser.raw,
            frame,
            parser.tree.diagnostics.const_slice(),
            .{ .rule_count = parser.rule_error_count, .value_count = parser.value_count },
            parser.version,
        )) {
            .none => {},
            .expected_expression => parser.record(.expected_expression),
            .operator => |operator| {
                parser.tree.diagnostics.truncate(operator.diag_cut);
                parser.record_literal_span(.colon_equal, operator.span);
            },
            .lhs => |lhs| {
                if (lhs.diag_cut < parser.tree.diagnostics.count()) {
                    parser.tree.diagnostics.truncate(lhs.diag_cut);
                }

                const lhs_start = parser.lhs_start_offset(frame, true);
                const stop = @max(lhs_start, parser.token_end_previous(frame.operator_position));

                parser.rule_error_count = lhs.rule_next;
                parser.record_ast_38_span(
                    .colon_equal,
                    .between(.{ .start = lhs_start, .stop = stop }),
                );
            },
        }
    }

    fn bodied(parser: *const Parser, frame: *const Frame) bool {
        assert(frame.variant == .lambda);
        assert(parser.value_count <= expression.value_count_max);

        if (frame.stage != 1) return false;
        if (parser.value_count <= frame.values) return false;

        const content = frame.content orelse return false;
        return parser.values[parser.value_count - 1].index >= content.index;
    }

    fn reduce_above(parser: *Parser, base: u32) void {
        assert(parser.frame_count <= expression.depth_max);
        assert(base < std.math.maxInt(u32));

        while (parser.frame_count > base) parser.reduce_top();

        assert(parser.frame_count <= base);
    }

    pub fn reduce_for(parser: *Parser, power_left: u8) void {
        assert(power_left > expression.power_barrier);
        assert(parser.frame_count <= expression.depth_max);

        while (parser.frame_count > 0) {
            const top = parser.frames[parser.frame_count - 1];
            if (top.power == expression.power_barrier) break;
            if (top.power < power_left) break;

            parser.reduce_top();
        }
    }

    fn push_frame(parser: *Parser, frame: Frame) bool {
        assert(parser.frame_count <= expression.depth_max);
        assert(frame.checkpoint != null);

        if (parser.frame_count >= expression.depth_max) {
            parser.outcome = .too_deep;

            return false;
        }

        const slot = parser.frame_count;
        var held = frame;

        if (held.is_bracketed()) {
            held.closer_depth = slot + 1;
        } else if (held.variant == .formatted) {
            held.closer_depth = slot + 1;
        } else {
            held.closer_depth = if (slot > 0) parser.frames[slot - 1].closer_depth else 0;
        }

        held.group_index = if (held.is_group())
            slot
        else if (slot > 0)
            parser.frames[slot - 1].group_index
        else
            0;

        held.in_formatted = if (held.variant == .formatted)
            true
        else if (held.is_bracketed())
            false
        else switch (held.variant) {
            .class_arguments, .joined, .mapping, .pattern_group, .sequence, .top => false,
            else => if (slot > 0) parser.frames[slot - 1].in_formatted else false,
        };

        parser.frames[slot] = held;
        parser.frame_count += 1;

        return true;
    }

    fn push_value(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.value_count <= expression.value_count_max);

        if (parser.value_count >= expression.value_count_max) {
            parser.outcome = .too_deep;

            return;
        }

        parser.values[parser.value_count] = checkpoint;
        parser.value_count += 1;
    }

    fn innermost_group(parser: *const Parser, base: u32) u32 {
        assert(base <= parser.frame_count);

        if (parser.frame_count <= base) return base;

        const found = @max(parser.frames[parser.frame_count - 1].group_index, base);

        assert(found >= base);
        assert(found < parser.frame_count);

        return found;
    }

    fn pattern(parser: *Parser) void {
        assert(parser.frame_count == 0);
        assert(parser.value_count == 0);

        const base = parser.frame_count;
        var frame: Frame = .empty;

        frame.checkpoint = parser.anchor();
        frame.tuple = true;
        frame.values = parser.value_count;
        frame.variant = .top;

        if (!parser.push_frame(frame)) return;

        var operand = true;

        for (0..machine_step_max) |_| {
            const position = parser.position;
            const frames = parser.frame_count;

            const step = if (operand)
                parser.pattern_operand(base)
            else
                parser.pattern_operator(base);

            switch (step) {
                .operand => operand = true,
                .operator => operand = false,
                .done => break,
            }

            if (parser.position == position) {
                if (parser.frame_count == frames) break;
            }
        }

        if (parse_hint.unclosed_pattern_above(parser.frames[0..parser.frame_count], base + 1)) {
            parser.record(.unexpected_token);
        }

        parser.reduce_above(base + 1);

        const top = parser.frames[base];
        const produced = top.elements > 0 or parser.value_count > top.values;

        parser.frame_count = base;

        if (!produced) parser.record(.expected_expression);
        if (top.elements > 0) parser.enclose(top.checkpoint.?, .match_sequence);

        if (top.elements == 0) {
            if (top.starred) parser.record(.unexpected_token);
        }

        parser.value_count = top.values;

        if (parser.eat(.if_keyword)) parser.expression_with(options_named);
    }

    fn pattern_string(parser: *Parser) void {
        assert(parser.current() != null);
        assert(parser.frame_count <= expression.depth_max);

        const frames_base = parser.frame_count;
        const values_base = parser.value_count;
        var frame: Frame = .empty;

        frame.checkpoint = parser.anchor();
        frame.element_values = parser.value_count;
        frame.values = parser.value_count;
        frame.variant = .top;

        if (!parser.push_frame(frame)) return;

        var operand = parser.open_joined(false) == .operand;

        for (0..machine_step_max) |_| {
            if (parser.frame_count <= frames_base + 1) break;

            const before = parser.progress();

            const step = if (operand)
                parser.operand_step(frames_base)
            else
                parser.operator_step(frames_base);

            switch (step) {
                .operand => operand = true,
                .operator => operand = false,
                .done => break,
            }

            if (std.meta.eql(parser.progress(), before)) break;
        }

        parser.reduce_above(frames_base + 1);
        parser.frame_count = frames_base;
        parser.value_count = values_base;
    }

    fn capture(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (!parser.at(.identifier)) return false;

        const wildcard = parser.word_at("_");

        parser.bump();

        return !wildcard and !parser.at(.dot);
    }

    fn dotted(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.at(.identifier));
        assert(checkpoint.index <= parser.events.count());

        parser.wrap(.name_node);

        for (0..parser.steps()) |_| {
            if (!parser.at(.dot)) break;

            parser.events.start_at(checkpoint, .attribute);
            parser.bump();
            parser.expect(.identifier, .expected_identifier);

            parser.events.finish();
        }
    }

    fn pattern_value(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.current() != null);
        assert(checkpoint.index <= parser.events.count());

        parser.signed_literal(checkpoint);
        parser.enclose(checkpoint, .match_value);
    }

    fn signed_literal(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.current() != null);
        assert(checkpoint.index <= parser.events.count());

        const sign = parser.current().?;
        const signed = sign == .minus or sign == .plus;

        if (signed) parser.bump();

        const real_position = parser.significant(parser.position);
        const real = parser.current();

        if (real) |kind| {
            if (signed) {
                if (!expression.is_number(kind)) parser.record(.unexpected_token);
            }

            if (expression.is_literal(kind)) parser.constant(kind);
        }

        if (signed) parser.enclose(checkpoint, .unary_op);

        const joined = parser.at(.plus) or parser.at(.minus);
        if (!joined) return;

        const left_real = if (real) |kind|
            expression.is_number(kind) and kind != .number_complex
        else
            false;

        if (!left_real) {
            const complex_token = real == .number_complex and real_position < parser.count();

            if (complex_token) {
                parser.record_literal_span(.number_complex, parser.tokens[real_position].span());
            } else {
                parser.record(.unexpected_token);
            }
        }

        parser.bump();

        const imaginary = parser.current();

        if (imaginary != .number_complex) parser.record(.unexpected_token);

        if (imaginary) |kind| {
            if (expression.is_number(kind)) parser.constant(kind);
        }

        parser.enclose(checkpoint, .bin_op);
    }

    fn open_pattern_group(parser: *Parser, variant: Variant, closer: Kind) Step {
        assert(variant != .class_arguments);
        assert(closer.is_token());

        const checkpoint = parser.anchor();
        return parser.open_pattern_group_at(variant, closer, checkpoint);
    }

    fn open_pattern_group_at(
        parser: *Parser,
        variant: Variant,
        closer: Kind,
        checkpoint: Checkpoint,
    ) Step {
        assert(closer.is_token());

        parser.bump();

        const content = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.closer = closer;
        frame.content = content;
        frame.element = content;
        frame.values = parser.value_count;
        frame.variant = variant;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn close_pattern_group(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_pattern());

        parser.reduce_above(group + 1);

        const frame = parser.frames[group];
        const seen = parser.value_count -% frame.values;

        parser.frame_count = group;

        const transparent = frame.variant == .pattern_group and frame.elements == 0 and
            seen == 1;

        const lone = frame.variant == .pattern_group and frame.elements == 0 and frame.starred;

        if (lone) parser.record(.unexpected_token);

        if (transparent) {
            parser.bump();
            parser.value_count = frame.values;

            parser.push_value(frame.checkpoint.?);

            return;
        }

        const kind: Kind = switch (frame.variant) {
            .class_arguments => .match_class,
            .mapping => .match_mapping,
            else => .match_sequence,
        };

        parser.events.start_at(frame.checkpoint.?, kind);
        parser.bump();
        parser.events.finish();
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn pattern_operand(parser: *Parser, base: u32) Step {
        assert(base < parser.frame_count);

        parser.skip_trivia();

        const kind = parser.current() orelse return .done;
        const group = parser.innermost_group(base);
        const frame = parser.frames[group];

        if (frame.is_pattern()) {
            if (kind == frame.closer) {
                if (pattern_value_owed(&frame)) parser.record(.expected_expression);

                parser.close_pattern_group(group);

                return .operator;
            }
        }

        if (frame.variant == .mapping) {
            if (frame.stage == 0) return parser.mapping_key(group, kind);
        }

        const leading = frame.variant == .class_arguments and frame.stage == 0;

        if (leading) {
            const keyword = kind == .identifier and parser.ahead(1) == .equal;

            parser.frames[group].stage = 1;

            if (keyword) {
                const blocked = frame.elements > 0 and !frame.keywords and parser.word_at("_");

                parser.frames[group].keywords = true;
                parser.frames[group].stage = class_stage_keyword;

                parser.bump();

                if (blocked) parser.record(.unexpected_token);

                parser.bump();

                return .operand;
            }

            if (frame.keywords) parser.record(.unexpected_token);
        }

        return parser.pattern_atom(kind);
    }

    fn mapping_key(parser: *Parser, group: u32, kind: Kind) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .mapping);
        assert(kind.is_token());

        if (parser.frames[group].unpacked) {
            const rest = parser.frames[group].operator_position;
            const position_after = parser.significant(parser.position);
            const at_rest = parser.version.at_least(.py315) and rest < parser.count() and
                parse_hint.mapping_rest_followed_by_items(parser.raw, position_after);

            if (at_rest) {
                parser.record_literal_span(.identifier, parser.tokens[rest].span());
            } else {
                parser.record(.unexpected_token);
            }
        }

        if (kind == .star_star) {
            parser.frames[group].unpacked = true;

            parser.bump();

            const name_position = parser.significant(parser.position);

            if (parser.at(.identifier)) {
                parser.frames[group].operator_position = name_position;

                if (parser.word_at("_")) {
                    parser.bump();
                    parser.record_literal_span(.identifier, parser.tokens[name_position].span());

                    return .operator;
                }
            }

            if (!parser.capture()) parser.record(.unexpected_token);

            return .operator;
        }

        const checkpoint = parser.anchor();

        const joined = kind == .f_string_start or
            (expression.is_string(kind) and parser.run_has_format());

        const literal = kind == .minus or kind == .plus or expression.is_pattern_literal(kind);

        if (kind == .identifier) {
            const has_dot = parser.ahead(1) == .dot;

            parser.dotted(checkpoint);

            if (!has_dot) parser.record(.unexpected_token);
        } else if (joined) {
            parser.pattern_string();
        } else if (literal) {
            parser.signed_literal(checkpoint);
        } else {
            parser.record(.unexpected_token);

            if (kind != .colon) parser.wrap(.error_node);
        }

        parser.expect(.colon, .expected_colon);
        parser.frames[group].stage = 1;

        return .operand;
    }

    fn pattern_atom(parser: *Parser, kind: Kind) Step {
        assert(kind.is_token());
        assert(parser.current() == kind);

        switch (kind) {
            .bracket_open => return parser.open_pattern_group(.sequence, .bracket_close),
            .paren_open => return parser.open_pattern_group(.pattern_group, .paren_close),
            .brace_open => return parser.open_pattern_group(.mapping, .brace_close),
            .star => {
                const group = parser.innermost_group(0);
                const variant = parser.frames[group].variant;
                const nested = variant == .class_arguments or variant == .mapping;
                const checkpoint = parser.anchor();
                const misplaced = nested or group + 1 != parser.frame_count;

                if (misplaced) parser.record(.unexpected_token);

                parser.frames[group].starred = true;

                parser.bump();
                parser.expect(.identifier, .expected_identifier);
                parser.enclose(checkpoint, .match_star);
                parser.push_value(checkpoint);

                const followed = parser.at(.bar) or parser.at(.as_keyword);

                if (followed) parser.record(.unexpected_token);

                return .operator;
            },
            .false_keyword, .none_keyword, .true_keyword => {
                const checkpoint = parser.anchor();

                parser.wrap(.match_singleton);
                parser.push_value(checkpoint);

                return .operator;
            },
            .identifier => return parser.pattern_name(),
            else => {},
        }

        const joined = kind == .f_string_start or
            (expression.is_string(kind) and parser.run_has_format());

        if (!joined) {
            const valued = expression.is_pattern_literal(kind) or kind == .minus or kind == .plus;
            if (!valued) return .done;
        }

        const checkpoint = parser.anchor();

        if (joined) {
            parser.pattern_string();
            parser.enclose(checkpoint, .match_value);
        } else {
            parser.pattern_value(checkpoint);
        }

        parser.push_value(checkpoint);

        return .operator;
    }

    fn pattern_name(parser: *Parser) Step {
        assert(parser.at(.identifier));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();
        const next = parser.ahead(1) orelse .error_token;
        const chained = next == .dot or next == .paren_open;
        const simple = if (chained) parser.word_at("_") else true;

        if (simple) {
            parser.wrap(.match_as);
            parser.push_value(checkpoint);

            return .operator;
        }

        parser.dotted(checkpoint);

        if (parser.at(.paren_open)) {
            return parser.open_pattern_group_at(.class_arguments, .paren_close, checkpoint);
        }

        parser.enclose(checkpoint, .match_value);
        parser.push_value(checkpoint);

        return .operator;
    }

    fn pattern_operator(parser: *Parser, base: u32) Step {
        assert(base < parser.frame_count);

        parser.skip_trivia();

        const kind = parser.current() orelse return .done;
        const group = parser.innermost_group(base);
        const frame = parser.frames[group];

        if (frame.is_pattern()) {
            if (kind == frame.closer) {
                parser.close_pattern_group(group);

                return .operator;
            }
        }

        switch (kind) {
            .comma => return parser.pattern_comma(group),
            .bar => return parser.binary(.{
                .kind = .match_or,
                .left = expression.power_bar_left,
                .right = expression.power_bar_right,
                .token = .bar,
            }),
            .as_keyword => {
                parser.reduce_above(group + 1);

                if (parser.value_count <= frame.values) return .done;

                const checkpoint = parser.values[parser.value_count - 1];

                parser.bump();
                parser.pattern_as_target();
                parser.enclose(checkpoint, .match_as);

                const followed = parser.at(.as_keyword) or parser.at(.bar);

                if (followed) parser.record(.unexpected_token);

                return .operator;
            },
            else => return .done,
        }
    }

    fn pattern_as_target(parser: *Parser) void {
        assert(parser.frame_count > 0);
        assert(parser.position <= parser.count());

        const target_position = parser.significant(parser.position);

        if (parser.at(.identifier)) {
            if (parser.word_at("_")) {
                parser.bump();
                parser.record_literal_span(.identifier, parser.tokens[target_position].span());

                return;
            }

            if (parser.ahead(1) == .dot) {
                if (parser.version.at_least(.py314)) {
                    const dotted_cp = parser.anchor();

                    parser.dotted(dotted_cp);

                    if (parser.checkpoint_span(dotted_cp)) |span| {
                        parser.record_literal_span(.identifier, span);

                        return;
                    }
                } else {
                    parser.bump();
                    parser.record(.unexpected_token);

                    return;
                }
            }

            parser.bump();

            return;
        }

        if (parser.at(.paren_open)) {
            const target_cp = parser.anchor();

            parser.expression_with(options_single);

            if (parser.checkpoint_unwrapped_span(target_cp)) |span| {
                parser.record_literal_span(.identifier, span);

                return;
            }
        }

        parser.record(.unexpected_token);
    }

    fn pattern_comma(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.comma));

        const frame = parser.frames[group];

        if (!frame.is_pattern()) {
            if (frame.variant != .top) return .done;
        }

        parser.reduce_above(group + 1);
        parser.bump();
        parser.frames[group].elements += 1;
        parser.value_count = frame.values;

        const keyed = frame.variant == .mapping or frame.variant == .class_arguments;

        if (keyed) parser.frames[group].stage = 0;

        return .operand;
    }

    fn descend(parser: *Parser) bool {
        assert(parser.nesting <= nest_depth_max);

        if (parser.nesting >= nest_depth_max) {
            assert(parser.events.outcome == .too_deep);

            return false;
        }

        parser.nesting += 1;

        return true;
    }

    fn ascend(parser: *Parser) void {
        assert(parser.nesting > 0);
        assert(parser.nesting <= nest_depth_max);

        parser.nesting -= 1;
    }

    fn progress(parser: *const Parser) Progress {
        assert(parser.position <= parser.count());
        assert(parser.frame_count <= expression.depth_max);

        return .{
            .frame_count = parser.frame_count,
            .position = parser.position,
            .value_count = parser.value_count,
        };
    }

    fn enclose(parser: *Parser, checkpoint: Checkpoint, kind: Kind) void {
        assert(kind.is_node());
        assert(checkpoint.index <= parser.events.count());

        parser.events.start_at(checkpoint, kind);
        parser.events.finish();
    }

    fn record_comprehension_misplaced(parser: *Parser, frame: *const Frame) void {
        assert(frame.is_group());
        assert(parser.tokens.len == parser.raw.len);

        if (parse_hint.comprehension_misplaced_from_events(&.{
            .events = parser.events,
            .frame = frame,
            .position = parser.position,
            .raw = parser.raw,
            .significant_next = parser.significant(parser.position),
            .source = parser.source,
            .tokens = parser.tokens,
            .value_count = parser.value_count,
            .version = parser.version,
        })) |hit| {
            if (hit.ast_38) {
                parser.record_ast_38_span(hit.kind, hit.span);
            } else {
                parser.record_literal_span(hit.kind, hit.span);
            }

            return;
        }

        parser.record(.unexpected_token);
    }

    fn find_matching_closer(parser: *const Parser, closer: Kind) ?Span {
        assert(closer.is_token());
        assert(parser.position <= parser.count());

        return parse_hint.matching_closer_span(
            parser.tokens,
            parser.raw,
            parser.significant_next,
            closer,
        );
    }

    fn skip_past_closer(parser: *Parser, closer: Kind) void {
        assert(closer.is_token());
        assert(parser.position <= parser.count());

        var depth: u32 = 0;

        while (parser.position < parser.count()) {
            const kind = parser.current() orelse return;

            if (is_opener(kind)) {
                depth += 1;
            } else if (is_closer(kind)) {
                if (depth == 0) {
                    if (kind == closer) parser.bump();

                    return;
                }

                depth -= 1;
            } else {}

            parser.bump();
        }
    }

    fn skip_to_colon(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        while (parser.position < parser.count()) {
            const kind = parser.current() orelse return;
            if (kind == .colon) return;
            if (kind == .newline) return;

            parser.bump();
        }
    }

    fn record_narrowed(parser: *Parser) void {
        assert(parser.frame_count > 0);
        assert(parser.tokens.len == parser.raw.len);

        if (parse_hint.narrowed_closer_hit(
            parser.tokens,
            parser.raw,
            parser.frames[0..parser.frame_count],
            parser.significant_next,
            parser.version,
        )) |hit| {
            parser.record_literal_span(hit.kind, hit.span);

            return;
        }

        parser.record(.unexpected_token);
    }

    pub fn checkpoint_token_first(parser: *const Parser, checkpoint: Checkpoint) ?u32 {
        assert(checkpoint.index <= parser.events.count());
        assert(parser.tokens.len == parser.raw.len);

        return parse_hint.checkpoint_token_first(parser.events, checkpoint);
    }

    fn checkpoint_token_range(parser: *const Parser, checkpoint: Checkpoint) ?Extent {
        assert(checkpoint.index <= parser.events.count());
        assert(parser.tokens.len == parser.raw.len);

        return parse_hint.checkpoint_token_range(parser.events, checkpoint);
    }

    pub fn checkpoint_span(parser: *const Parser, checkpoint: Checkpoint) ?Span {
        assert(checkpoint.index <= parser.events.count());
        assert(parser.tokens.len == parser.raw.len);

        const extent = parser.checkpoint_token_range(checkpoint) orelse return null;
        return .between(.{
            .start = parser.tokens[extent.first].offset,
            .stop = parser.tokens[extent.last].end(),
        });
    }

    fn checkpoint_unwrapped_span(parser: *Parser, checkpoint: Checkpoint) ?Span {
        assert(checkpoint.index <= parser.events.count());
        assert(parser.tokens.len == parser.raw.len);

        const extent = parser.checkpoint_token_range(checkpoint) orelse return null;
        const unwrapped = parse_hint.unwrap_extent(parser.raw, extent);
        return .between(.{
            .start = parser.tokens[unwrapped.first].offset,
            .stop = parser.tokens[unwrapped.last].end(),
        });
    }

    fn emitted_end_last(parser: *const Parser) ?u32 {
        assert(parser.position <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        return parse_hint.emitted_end_last(parser.tokens, parser.raw, parser.position);
    }

    fn token_end_previous(parser: *const Parser, before: u32) u32 {
        assert(before <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        return parse_hint.token_end_previous(parser.tokens, parser.raw, before);
    }

    fn scan_expression_end(parser: *const Parser, start: u32) u32 {
        assert(start < parser.count());
        assert(parser.tokens.len == parser.raw.len);

        return parse_hint.scan_expression_end(parser.tokens, parser.raw, start);
    }

    fn record_token(parser: *Parser, position: u32) void {
        assert(position < parser.count());
        assert(parser.tokens.len == parser.raw.len);

        parser.record_literal_span(parser.raw[position], parser.tokens[position].span());
    }

    pub fn record_between(
        parser: *Parser,
        kind: Kind,
        bounds: struct { start: u32, stop: u32 },
    ) void {
        assert(kind.is_token());
        assert(bounds.start <= bounds.stop);

        parser.record_literal_span(kind, .between(.{ .start = bounds.start, .stop = bounds.stop }));
    }

    pub fn record_literal_span(parser: *Parser, kind: Kind, span: Span) void {
        assert(kind.is_token());
        assert(span.end() <= parser.source.len);

        const fstr_38 = parser.version == .py38 and
            parse_hint.in_fstring(parser.frames[0..parser.frame_count]);
        const detail: u8 = if (fstr_38) detail_ast_38 else 0;

        parser.record_literal_span_detail(kind, span, detail);
    }

    fn record_ast_38_span(parser: *Parser, kind: Kind, span: Span) void {
        assert(kind.is_token());
        assert(span.end() <= parser.source.len);

        const detail: u8 = if (parser.version == .py38) detail_ast_38 else 0;

        parser.record_literal_span_detail(kind, span, detail);
    }

    fn record_literal_span_detail(parser: *Parser, kind: Kind, span: Span, detail: u8) void {
        assert(kind.is_token());
        assert(span.end() <= parser.source.len);
        assert(detail == 0 or MalformedReason.of_u8(detail) == null);
        if (parser.exhausted()) return;

        parser.diagnostic_push(.{
            .detail = detail,
            .expected = null,
            .found = kind.to_u16(),
            .kind = .unexpected_token,
            .span = span,
        });
    }

    fn record_ast_38_here(parser: *Parser) void {
        assert(parser.version == .py38);
        assert(parser.tokens.len == parser.raw.len);
        if (parser.exhausted()) return;

        const position = @min(parser.significant(parser.position), parser.count());
        const span = parse_hint.diagnostic_span_at(
            parser.source,
            parser.tokens,
            parser.raw,
            parser.version,
            parser.barry_as_flufl,
            position,
            .unexpected_token,
        );
        const found: ?u16 = if (position < parser.tokens.len)
            parser.raw[position].to_u16()
        else
            null;

        parser.diagnostic_push(.{
            .detail = detail_ast_38,
            .expected = null,
            .found = found,
            .kind = .unexpected_token,
            .span = span,
        });
    }

    fn diagnostic_push(parser: *Parser, pushed: Diagnostic) void {
        assert(pushed.span.end() <= parser.source.len);

        for (parser.tree.diagnostics.slice()) |*existing| {
            switch (parse_hint.diagnostic_merge(parser.source, &.{
                .existing = existing.*,
                .pushed = pushed,
            })) {
                .append => {},
                .ignore => return,
                .replace => {
                    existing.* = pushed;

                    return;
                },
            }
        }

        parser.tree.push_diagnostic(pushed) catch |err| switch (err) {
            error.Truncated => {
                if (parser.outcome == .complete) parser.outcome = .{ .truncated = .diagnostics };
            },
        };
    }

    fn record(parser: *Parser, kind: Diagnostic.Kind) void {
        assert(kind != .depth_exceeded);

        const no_expected: ?Kind = null;

        parser.record_expected(kind, no_expected);
    }

    fn exhausted(parser: *const Parser) bool {
        assert(parser.frame_count <= expression.depth_max);
        assert(parser.value_count <= expression.value_count_max);

        return parser.outcome == .too_deep or parser.events.outcome != .complete;
    }

    fn record_expected(parser: *Parser, kind: Diagnostic.Kind, expected: ?Kind) void {
        assert(parser.tokens.len == parser.raw.len);
        if (expected) |held| assert(held.is_token());
        if (parser.exhausted()) return;

        const base_position = @min(parser.significant(parser.position), parser.count());
        const backtrack_expected = kind == .expected_expression and expected == null;
        const position = if (backtrack_expected)
            parse_hint.formatted_backtrack_position(
                parser.frames[0..parser.frame_count],
                parser.version,
                parser.count(),
            ) orelse base_position
        else
            base_position;
        const ended = position >= parser.tokens.len;
        const eof_dedent = !ended and parser.raw[position] == .dedent and
            parser.tokens[position].offset == parser.source.len;
        const span = parse_hint.diagnostic_span_at(
            parser.source,
            parser.tokens,
            parser.raw,
            parser.version,
            parser.barry_as_flufl,
            position,
            kind,
        );
        const found: ?u16 = if (ended) null else parser.raw[position].to_u16();
        const wanted: ?u16 = if (expected) |held| held.to_u16() else null;
        const fstr_38 = parser.version == .py38 and !(ended or eof_dedent) and
            parse_hint.in_fstring(parser.frames[0..parser.frame_count]) and
            found != Kind.error_token.to_u16();
        const detail: u8 = if (fstr_38) detail_ast_38 else 0;

        assert(span.length <= std.math.maxInt(u32) - span.offset);

        parser.diagnostic_push(.{
            .detail = detail,
            .expected = wanted,
            .found = found,
            .kind = kind,
            .span = span,
        });
    }

    fn expect(parser: *Parser, kind: Kind, failure: Diagnostic.Kind) void {
        assert(kind.is_token());
        assert(failure != .depth_exceeded);

        if (parser.eat(kind)) return;

        parser.record_expected(failure, kind);
    }

    fn eat(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());

        if (!parser.at(kind)) return false;

        const before = parser.position;

        parser.bump();

        assert(parser.position > before);

        return true;
    }

    fn wrap(parser: *Parser, kind: Kind) void {
        assert(kind.is_node());
        assert(parser.position <= parser.count());

        parser.events.start(kind);
        parser.bump();
        parser.events.finish();
    }

    fn bump(parser: *Parser) void {
        assert(parser.position <= parser.count());

        parser.skip_trivia();

        const before = parser.position;

        parser.emit();

        if (before < parser.count()) assert(parser.position == before + 1);
    }

    fn anchor(parser: *Parser) Checkpoint {
        parser.skip_trivia();

        const checkpoint = parser.events.checkpoint();

        assert(checkpoint.index <= parser.events.count());

        return checkpoint;
    }

    fn skip_trivia(parser: *Parser) void {
        assert(parser.position <= parser.significant_next);

        for (parser.position..parser.raw.len) |_| {
            if (parser.raw[parser.position] != .comment) break;

            parser.emit();
        }

        assert(parser.position == parser.significant_next);
    }

    fn emit(parser: *Parser) void {
        assert(parser.position <= parser.count());

        const kind = parser.kind_at(parser.position) orelse return;

        if (is_layout(kind)) {
            parser.events.layout(parser.position);
        } else {
            parser.events.token(parser.position);
        }

        parser.position += 1;

        if (parser.position > parser.significant_next) {
            parser.significant_next = parser.significant_scan(parser.position);
        }

        assert(parser.significant_next >= parser.position);
        assert(parser.significant_next <= parser.count());
    }

    fn at(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.position <= parser.count());

        return parser.current() == kind;
    }

    fn ahead(parser: *Parser, distance: u32) ?Kind {
        assert(distance > 0);
        assert(distance <= 2);

        var position = parser.significant(parser.position);

        for (0..distance) |_| {
            position = parser.significant(position + 1);
        }

        return parser.kind_at(position);
    }

    fn current(parser: *Parser) ?Kind {
        assert(parser.significant_next <= parser.count());
        assert(parser.position <= parser.significant_next);

        return parser.kind_at(parser.significant(parser.position));
    }

    pub fn significant(parser: *Parser, from: u32) u32 {
        assert(from >= parser.position);

        if (from == parser.position) return parser.significant_next;
        return parser.significant_scan(from);
    }

    fn significant_scan(parser: *const Parser, from: u32) u32 {
        assert(from < std.math.maxInt(u32));

        var position = from;

        while (position < parser.raw.len) : (position += 1) {
            if (parser.raw[position] != .comment) break;
        }

        assert(position >= from);
        if (position < parser.raw.len) assert(parser.raw[position] != .comment);

        return position;
    }

    fn kind_at(parser: *Parser, position: u32) ?Kind {
        if (position >= parser.raw.len) return null;

        const kind = parser.raw[position];

        assert(kind.is_token());

        return kind;
    }

    fn tuple_juxta_39(
        parser: *Parser,
        bounds: struct { diag_before: u32, start: u32 },
        stop: Kind,
    ) void {
        assert(parser.version == .py39);
        assert(bounds.start <= parser.position);
        assert(bounds.diag_before <= parser.tree.diagnostics.count());
        assert(stop.is_token());

        if (parser.tree.diagnostics.count() > bounds.diag_before) return;
        if (parser.ends_statement()) return;
        if (parser.at(stop)) return;

        const has_comma = parse_hint.outer_comma_first(
            parser.raw,
            .{ .end = parser.position, .start = bounds.start },
        ) != null;
        if (!has_comma) return;

        parser.consume_tuple_juxta(stop);

        if (parser.tree.diagnostics.count() == bounds.diag_before) parser.record(.unexpected_token);
    }

    fn annotated_juxta(parser: *Parser, target_ok: bool, comma_position: ?u32) ?u32 {
        assert(parser.frame_count == 0);
        if (comma_position) |position| assert(position < parser.count());

        if (!parser.version.at_least(.py39)) return null;
        if (!target_ok) return null;
        if (comma_position == null) return null;
        if (parser.at(.colon)) return null;

        const start = parser.significant(parser.position);
        if (start >= parser.count()) return null;

        parser.consume_tuple_juxta(.colon);

        return start;
    }

    fn consume_tuple_juxta(parser: *Parser, stop: Kind) void {
        assert(stop.is_token());
        assert(parser.frame_count == 0);

        const diag_start = parser.tree.diagnostics.count();

        for (0..parser.steps()) |_| {
            if (parser.at(stop)) break;
            if (parser.ends_statement()) break;

            const before = parser.position;

            parser.expression_with(options_starred_tuple);

            if (parser.tree.diagnostics.count() > diag_start) break;
            if (parser.position == before) break;
        }
    }

    pub fn emit_to_offset(parser: *Parser, stop: u32) void {
        assert(stop <= parser.source.len);
        assert(parser.position <= parser.count());

        while (parser.position < parser.count()) {
            const kind = parser.raw[parser.position];
            const ends = kind == .dedent or kind == .newline or kind == .semicolon;
            if (ends) break;
            if (parser.tokens[parser.position].offset >= stop) break;

            parser.emit();
        }
    }

    fn brace_star_comp_record(parser: *Parser, frame: *const Frame) bool {
        assert(frame.is_group());
        assert(parser.tokens.len == parser.raw.len);

        const position = parse_hint.brace_star_comp_position(
            parser.raw,
            frame,
            parser.version,
        ) orelse return false;

        parser.record_token(position);

        return true;
    }

    fn record_starred_comp_delim(parser: *Parser, frame: *const Frame) bool {
        assert(frame.is_group());
        assert(parser.tokens.len == parser.raw.len);

        if (!parse_hint.starred_comp_delim_eligible(parser.raw, frame, parser.version)) {
            return false;
        }

        const content_first = parser.checkpoint_token_first(frame.content.?) orelse return false;
        const clause_cp = frame.clause orelse return false;
        const clause_first = parser.checkpoint_token_first(clause_cp) orelse return false;

        const hit = parse_hint.starred_comp_delim_hit(
            parser.tokens,
            parser.raw,
            frame,
            .{ .clause_first = clause_first, .content_first = content_first },
            parser.version,
        ) orelse return false;

        parser.record_literal_span(hit.kind, hit.span);

        return true;
    }

    pub fn count(parser: *const Parser) u32 {
        assert(parser.raw.len <= std.math.maxInt(u32));
        assert(parser.tokens.len == parser.raw.len);

        return @intCast(parser.raw.len);
    }

    fn steps(parser: *const Parser) u32 {
        const returned = parser.count() + 1;

        assert(returned < std.math.maxInt(u32));

        return returned;
    }
};

const ArgumentListState = struct {
    comma_position: u32 = position_none,
    keyword_position_first: u32 = position_none,
    keywords: bool = false,
    position_first: u32,
    positional_seen: bool = false,
    unpacked: bool = false,
};

const binary_value_count: u32 = 2;
const detail_ast_38 = recovery.detail_ast_38;
const field_stage_converted: u8 = 2;
const field_stage_debug: u8 = 1;
const field_stage_expression: u8 = 0;
const field_stage_specification: u8 = 3;
const class_stage_keyword: u8 = 2;
const slice_colon_count_max: u8 = 2;
const nest_depth_max: u32 = 1 << 14;
const task_chain_max: u32 = 4;
const task_count_max: u32 = (nest_depth_max + 1) * task_chain_max;
const machine_step_max: u32 = std.math.maxInt(u32);
const resume_count_max: u64 = std.math.maxInt(u32);
const target_extent_max: u32 = 64;
const position_none: u32 = std.math.maxInt(u32);

comptime {
    assert(nest_depth_max + 2 > frame_depth_max);
    assert(task_count_max > nest_depth_max * task_chain_max);
}

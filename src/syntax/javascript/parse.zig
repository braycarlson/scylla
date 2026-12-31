const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Dialect = @import("dialect.zig").Dialect;
const Goal = @import("dialect.zig").Goal;
const Grammar = @import("dialect.zig").Grammar;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Recorded = @import("recorded.zig").Recorded;
const Scratch = @import("scratch.zig");
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Slash = @import("lex.zig").Slash;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const check_context = @import("check_context.zig");
const constraint = @import("constraint.zig");
const expression = @import("expression.zig");
const lookahead = @import("lookahead.zig");
const template = @import("lex.zig").template;
const is_always_reserved = check_ecmascript.is_always_reserved;
const check_ecmascript = @import("check_ecmascript.zig");
const check_typescript = @import("check_typescript.zig");
const lex = @import("lex.zig");
const parse_jsx = @import("parse_jsx.zig");
const parse_context = @import("parse_context.zig");
const context_here = parse_context.context_here;
const parse_trial = @import("parse_trial.zig");
const parse_types = @import("parse_types.zig");
const recorded_scan = @import("recorded.zig").scan;
const state_module = @import("parse_state.zig");
const Advance = state_module.Advance;
const AmbientDeclaration = state_module.AmbientDeclaration;
const ArrowHead = state_module.ArrowHead;
const Class = state_module.Class;
const ClassHeritage = state_module.ClassHeritage;
const ClassMember = state_module.ClassMember;
const CommaList = state_module.CommaList;
const Context = state_module.Context;
const Declaration = state_module.Declaration;
const Decorated = state_module.Decorated;
const Decorators = state_module.Decorators;
const DoStatement = state_module.DoStatement;
const Enclosed = state_module.Enclosed;
const EnumDeclaration = state_module.EnumDeclaration;
const EnumMember = state_module.EnumMember;
const ExportStatement = state_module.ExportStatement;
const Expression = state_module.Expression;
const ExpressionStatement = state_module.ExpressionStatement;
const ForInStatement = state_module.ForInStatement;
const ForStatement = state_module.ForStatement;
const FrameRange = state_module.FrameRange;
const FunctionDeclaration = state_module.FunctionDeclaration;
const FunctionExpression = state_module.FunctionExpression;
const FunctionHead = state_module.FunctionHead;
const GenericArrow = state_module.GenericArrow;
const HeritageItem = state_module.HeritageItem;
const IfStatement = state_module.IfStatement;
const ImportAlias = state_module.ImportAlias;
const ImportStatement = state_module.ImportStatement;
const InterfaceDeclaration = state_module.InterfaceDeclaration;
const InternalModule = state_module.InternalModule;
const KeywordStatement = state_module.KeywordStatement;
const LabeledStatement = state_module.LabeledStatement;
const List = state_module.List;
const LoopStatement = state_module.LoopStatement;
const MethodDefinition = state_module.MethodDefinition;
const ModuleDeclaration = state_module.ModuleDeclaration;
const NamespaceStatement = state_module.NamespaceStatement;
const ObjectKey = state_module.ObjectKey;
const ObjectPatternMember = state_module.ObjectPatternMember;
const Parameter = state_module.Parameter;
const ParameterModifiers = state_module.ParameterModifiers;
const Parenthesized = state_module.Parenthesized;
const PatternElement = state_module.PatternElement;
const Pending = state_module.Pending;
const Procedure = state_module.Procedure;
const Progress = state_module.Progress;
const RecordOptions = state_module.RecordOptions;
const Resumed = state_module.Resumed;
const SpecifierKinds = state_module.SpecifierKinds;
const Statement = state_module.Statement;
const StatementBlock = state_module.StatementBlock;
const Statements = state_module.Statements;
const Step = state_module.Step;
const Style = state_module.Style;
const SwitchBody = state_module.SwitchBody;
const SwitchCase = state_module.SwitchCase;
const SwitchStatement = state_module.SwitchStatement;
const Task = state_module.Task;
const TemplateOptions = state_module.TemplateOptions;
const TokenSpan = state_module.TokenSpan;
const TryStatement = state_module.TryStatement;
const TypeAlias = state_module.TypeAlias;
const TypeArgumentTrailer = state_module.TypeArgumentTrailer;
const TypeOperation = state_module.TypeOperation;
const VariableDeclarator = state_module.VariableDeclarator;
const accessibility_word_count = state_module.accessibility_word_count;
const ambient_words = state_module.ambient_words;
const argument_list_of = state_module.argument_list_of;
const balanced_slot_count = state_module.balanced_slot_count;
const balanced_stack_max = state_module.balanced_stack_max;
const enclosed = state_module.enclosed;
const enclosed_closed = state_module.enclosed_closed;
const exported_words = state_module.exported_words;
const expression_decorated = state_module.expression_decorated;
const expression_heritage = state_module.expression_heritage;
const expression_iterated = state_module.expression_iterated;
const expression_of = state_module.expression_of;
const expression_required = state_module.expression_required;
const expression_required_of = state_module.expression_required_of;
const formal_parameters_of = state_module.formal_parameters_of;
const list_elides = state_module.list_elides;
const loop_step_max = state_module.loop_step_max;
const method_step_max = state_module.method_step_max;
const modifier_words = state_module.modifier_words;
const nest_depth_max = state_module.nest_depth_max;
const owed_of = state_module.owed_of;
const pattern_nested = state_module.pattern_nested;
const position_none = state_module.position_none;
const resume_count_max = state_module.resume_count_max;
pub const scan_step_max = state_module.scan_step_max;
const task_count_max = state_module.task_count_max;
const terminates_line = state_module.terminates_line;
const type_modifier_max = state_module.type_modifier_max;
const Events = EventsType(Kind);
const Frame = expression.Frame;
const Tree = TreeType(Kind);
const Variant = expression.Variant;
const declares = expression.declares;
const ends_a_modifier = expression.ends_a_modifier;
const ends_a_nullable = expression.ends_a_nullable;
const is_closer = expression.is_closer;
const is_closer_of_list = expression.is_closer_of_list;
const is_layout = expression.is_layout;
const is_literal = expression.is_literal;
const is_literal_type = expression.is_literal_type;
const is_name = expression.is_name;
const is_opener = expression.is_opener;
const is_prefix = expression.is_prefix;
const is_property_name = expression.is_property_name;
const is_statement_word = expression.is_statement_word;
const is_type_token = expression.is_type_token;
const iterates_over = expression.iterates_over;
const opener_of = expression.opener_of;
const opens_a_key = expression.opens_a_key;
const opens_an_expression = expression.opens_an_expression;
const reaches = expression.reaches;

pub const Parser = struct {
    ambient: bool,
    arrow_awaits: bool,
    arrow_definite: bool,
    arrowed: u32,
    reduced: u32,
    balanced_ends: [balanced_slot_count]u32,
    balanced_opens: [balanced_slot_count]u32,
    conditional_banned: bool,
    constraint_end: u32,
    dialect: Dialect,
    enclosures: [task_count_max]parse_context.Enclosure,
    enclosures_kept: u32,
    events: *Events,
    frame_count: u32,
    frames: [expression.depth_max]Frame,
    goal: Goal,
    import_call: u32,
    module_extension: bool,
    nesting: u32,
    outcome: Structure,
    position: u32,
    postfixed: u32,
    raw: []const Kind,
    recorded_end: u32,
    refused: [parse_trial.refused_slot_count]u32,
    returned: Step,
    sealed: u32,
    significant_next: u32,
    slash: ?Slash,
    source: []const u8,
    task_count: u32,
    tasks: [task_count_max]Task,
    tokens: []const Token,
    tree: *Tree,
    trial_count: u32,
    trial_failed: u32,
    trial_rewinds: u64,
    trial_strict: u32,
    trials: [parse_trial.trial_count_max]parse_trial.Trial,
    value_count: u32,
    values: [expression.value_count_max]Checkpoint,

    const OperandTop = struct {
        decorated_top: bool,
        heritage_top: bool,
    };

    const PatternOptions = struct {
        allow_rest: bool,
        allow_this: bool,
        bound: bool,
        undefined_leaf: Kind,
    };

    const DecodedEscape = struct {
        next: u32,
        value: u32,
    };

    const asserts_resume = parse_types.asserts_resume;
    const call_signature_resume = parse_types.call_signature_resume;
    const function_type_resume = parse_types.function_type_resume;
    const index_signature_resume = parse_types.index_signature_resume;
    const infer_type_resume = parse_types.infer_type_resume;
    const optional_type_resume = parse_types.optional_type_resume;
    const query_target_resume = parse_types.query_target_resume;
    const readonly_type_resume = parse_types.readonly_type_resume;
    const return_annotation_task = parse_types.return_annotation_task;
    const signature_member_resume = parse_types.signature_member_resume;
    const signature_task = parse_types.signature_task;
    const template_literal_type_resume = parse_types.template_literal_type_resume;
    const tuple_member_task = parse_types.tuple_member_task;
    const type_annotation_task = parse_types.type_annotation_task;
    pub const type_arguments_task = parse_types.type_arguments_task;
    const type_continues_at = parse_types.type_continues_at;
    const type_conditional_resume = parse_types.type_conditional_resume;
    const type_expression_resume = parse_types.type_expression_resume;
    const type_import_resume = parse_types.type_import_resume;
    const type_intersection_resume = parse_types.type_intersection_resume;
    const type_operand_task = parse_types.type_operand_task;
    const type_parameter_resume = parse_types.type_parameter_resume;
    const type_parameters_task = parse_types.type_parameters_task;
    const type_postfix_resume = parse_types.type_postfix_resume;
    const type_predicate_resume = parse_types.type_predicate_resume;
    const type_query_resume = parse_types.type_query_resume;
    const type_reference_resume = parse_types.type_reference_resume;
    const type_trailers_resume = parse_types.type_trailers_resume;
    const type_union_resume = parse_types.type_union_resume;
    const jsx_attribute_resume = parse_jsx.jsx_attribute_resume;
    const jsx_attributes_resume = parse_jsx.jsx_attributes_resume;
    const jsx_children_resume = parse_jsx.jsx_children_resume;
    const jsx_element_resume = parse_jsx.jsx_element_resume;
    const jsx_expression_resume = parse_jsx.jsx_expression_resume;
    const jsx_resume = parse_jsx.jsx_resume;

    pub fn build(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        grammar: Grammar,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        parser.prepare(source, tokens, raw, events, tree, grammar);
        parser.run();

        assert(parser.task_count == 0);
        assert(parser.nesting == 0);
        assert(parser.frame_count == 0);
        assert(parser.trial_count == 0);
        assert(parser.value_count == 0);

        const recorded = parser.outcome;
        const buffered = events.outcome;
        const replayed = events.replay(tree);

        if (recorded != .complete) return recorded;
        if (buffered != .complete) return buffered;
        if (replayed != .complete) return replayed;

        parser.constraints_check();

        return parser.outcome;
    }

    pub fn prepare(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        grammar: Grammar,
    ) void {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        events.clear();
        tree.clear();

        parser.ambient = grammar.ambient;
        parser.arrow_awaits = false;
        parser.arrow_definite = false;
        parser.arrowed = position_none;
        parser.reduced = position_none;
        parser.balanced_ends = @splat(0);
        parser.balanced_opens = @splat(position_none);
        parser.conditional_banned = false;
        parser.constraint_end = std.math.maxInt(u32);
        parser.dialect = grammar.dialect;
        parser.events = events;
        parser.frame_count = 0;
        parser.goal = grammar.goal;
        parser.import_call = position_none;
        parser.module_extension = grammar.module_extension;
        parser.nesting = 0;
        parser.outcome = .complete;
        parser.position = 0;
        parser.postfixed = position_none;
        parser.raw = raw;
        parser.recorded_end = 0;
        parser.returned = .done;
        parser.sealed = position_none;
        parser.significant_next = 0;
        parser.slash = null;
        parser.source = source;
        parser.task_count = 0;
        parser.tokens = tokens;
        parser.tree = tree;
        parser.value_count = 0;

        parse_trial.clear(parser);

        parser.significant_next = parser.significant_scan(0);
    }

    fn constraint_position(parser: *const Parser) u32 {
        const offset_end = parser.constraint_end;
        const token_count = parser.count();
        var position: u32 = token_count;

        assert(parser.raw.len == parser.tokens.len);

        for (0..token_count) |_| {
            const token_last = position - 1;
            const kept = parser.raw[token_last] != .comment and
                parser.tokens[token_last].offset < offset_end;

            if (kept) return position;

            position = token_last;
        }

        assert(position == 0);

        return position;
    }

    fn constraints_check(parser: *Parser) void {
        const tree = parser.tree;

        assert(parser.outcome == .complete);
        assert(parser.task_count == 0);

        parser.constraint_end = parser.fault_first();

        if (parser.dialect.typed()) {
            if (parser.constraint_end != std.math.maxInt(u32)) return;
        }

        for (tree.slice(), 0..) |node, position| {
            const index: u32 = @intCast(position);

            switch (node.kind) {
                .array_pattern => parser.pattern_elements_check(index),
                .assignment_pattern => parser.pattern_child_check(.{
                    .defaulted = false,
                    .index = index,
                    .nested = true,
                    .target_slot = 0,
                }),
                .for_in_statement => parser.iteration_check(index),
                .function_type, .constructor_type => {
                    if (constraint.operand_unparenthesized(tree, index)) {
                        parser.record_constraint(index);
                    }
                },
                .index_signature => {
                    if (constraint.mapped_shared(tree, index)) {
                        parser.record_constraint(index);
                    }
                },
                .member_expression, .subscript_expression => {
                    if (constraint.target_refused(tree, index)) {
                        parser.record_constraint(index);
                    }
                },
                .pair_pattern => parser.pattern_child_check(.{
                    .defaulted = true,
                    .index = index,
                    .nested = true,
                    .target_slot = 1,
                }),
                .rest_pattern => parser.rest_pattern_check(index),
                else => {},
            }
        }

        if (parser.outcome == .complete) parser.early_errors_check();
    }

    fn early_errors_check(parser: *Parser) void {
        assert(parser.outcome == .complete);
        assert(parser.task_count == 0);

        var namespaces: check_ecmascript.nodes.NamespaceStates = .empty;
        var recorded: Recorded = .{};
        var scratch: Scratch = .init(parser.events.consume());
        var suppressed: check_ecmascript.suppression.Checked = .{};

        var context: check_context.Context = .{
            .ambient = parser.ambient,
            .dialect = parser.dialect,
            .goal = parser.goal,
            .is_semantic = false,
            .module_extension = parser.module_extension,
            .namespaces = &namespaces,
            .offset_end = parser.constraint_end,
            .position_end = parser.constraint_position(),
            .raw = parser.raw,
            .recorded = &recorded,
            .scratch = &scratch,
            .source = parser.source,
            .suppressed = &suppressed,
            .tokens = parser.tokens,
        };

        context.ambient_ranges = check_typescript.scan.ambient_ranges(&context, parser.tree);

        const checked_es = check_ecmascript.check(&context, parser.tree);

        if (checked_es != .complete) {
            parser.outcome = checked_es;

            return;
        }

        parser.outcome = check_typescript.check(&context, parser.tree);
    }

    fn fault_first(parser: *const Parser) u32 {
        assert(parser.task_count == 0);
        assert(parser.tokens.len == parser.raw.len);

        const first = Diagnostic.syntax_error_first(parser.tree.diagnostic_slice());

        return if (first) |fault| fault.span.offset else std.math.maxInt(u32);
    }

    fn record_constraint(parser: *Parser, index: u32) void {
        assert(index < parser.tree.count());
        assert(parser.task_count == 0);

        const node = parser.tree.at(index);
        const ended = node.token_end == parser.count();
        const next = if (ended) parser.source.len else parser.tokens[node.token_end].offset;
        if (next >= parser.constraint_end) return;

        parser.record_at(.unexpected_token, node.token_start);
    }

    fn pattern_elements_check(parser: *Parser, index: u32) void {
        const tree = parser.tree;

        assert(index < tree.count());
        assert(tree.kind_at(index) == .array_pattern);

        var child = tree.child_first_of(index);

        for (0..tree.count()) |_| {
            const held = child orelse break;
            const kind = tree.kind_at(held);
            const checkable = kind != .comment and kind != .error_node and kind != .rest_pattern;

            if (checkable) {
                if (!constraint.pattern_target_valid(tree, held, .{
                    .defaulted = true,
                    .nested = true,
                })) {
                    parser.record_constraint(held);
                }
            }

            child = tree.sibling_next_of(held);
        }
    }

    fn pattern_child_check(
        parser: *Parser,
        options: struct { defaulted: bool, index: u32, nested: bool, target_slot: u32 },
    ) void {
        const tree = parser.tree;

        assert(options.index < tree.count());
        assert(options.target_slot <= 1);

        var child = tree.child_first_of(options.index);
        var seen: u32 = 0;

        for (0..tree.count()) |_| {
            const held = child orelse break;
            const kind = tree.kind_at(held);

            if (kind == .comment) {
                child = tree.sibling_next_of(held);

                continue;
            }

            if (seen == options.target_slot) {
                if (kind == .error_node) return;

                if (!constraint.pattern_target_valid(tree, held, .{
                    .defaulted = options.defaulted,
                    .nested = options.nested,
                })) {
                    parser.record_constraint(held);
                }

                return;
            }

            seen += 1;
            child = tree.sibling_next_of(held);
        }
    }

    fn rest_pattern_check(parser: *Parser, index: u32) void {
        const tree = parser.tree;

        assert(index < tree.count());
        assert(tree.kind_at(index) == .rest_pattern);

        const parent = tree.parent_of(index);
        const in_object = parent != null and tree.kind_at(parent.?) == .object_pattern;

        parser.pattern_child_check(.{
            .defaulted = false,
            .index = index,
            .nested = !in_object,
            .target_slot = 0,
        });
    }

    fn iteration_check(parser: *Parser, index: u32) void {
        assert(index < std.math.maxInt(u32));

        const tree = parser.tree;
        const head = tree.child_first_of(index) orelse return;
        const start = tree.at(head).token_start;

        assert(tree.kind_at(index) == .for_in_statement);
        assert(head > index);

        if (parser.iteration_declared(.{ .from = tree.at(index).token_start, .to = start })) return;
        if (constraint.iteration_target(tree, head)) return;

        parser.record_constraint(head);
    }

    fn iteration_declared(parser: *Parser, bounds: struct { from: u32, to: u32 }) bool {
        assert(bounds.from <= bounds.to);
        assert(bounds.to <= parser.count());

        for (bounds.from..bounds.to) |position| {
            if (declares(parser.raw[position])) return true;
            if (parser.word_at(@intCast(position), "using")) return true;
        }

        return false;
    }

    fn run(parser: *Parser) void {
        assert(parser.position == 0);
        assert(parser.task_count == 0);

        parser.tasks_start();

        for (0..resume_count_max) |_| {
            if (parser.task_count == 0) break;

            parser.tasks_advance();
        } else unreachable;

        if (parser.current() != null) parser.record(.unexpected_token);

        parser.events.finish();
    }

    pub fn tasks_start(parser: *Parser) void {
        assert(parser.task_count == 0);
        assert(parser.nesting == 0);

        parser.events.start(.program);

        parser.enclosures[0] = .{};
        parser.enclosures_kept = 0;
        parser.tasks[0] = .{ .statements = .{ .closer = .error_token } };
        parser.task_count = 1;
    }

    pub fn tasks_advance(parser: *Parser) void {
        const depth = parser.task_count;

        assert(depth > 0);
        assert(depth <= task_count_max);

        const resumed = parser.task_resume(&parser.tasks[depth - 1]);
        if (parse_trial.failed(parser)) return parse_trial.rewind(parser);

        switch (resumed) {
            .called => assert(parser.task_count >= depth),
            .returned => {
                assert(parser.task_count == depth);

                parser.task_count -= 1;
            },
        }
    }

    pub fn call(parser: *Parser, task: *const Task) Resumed {
        assert(parser.task_count > 0);
        assert(parser.task_count <= task_count_max);

        if (parser.task_count >= task_count_max) {
            parser.outcome = .too_deep;
            parser.returned = .done;

            return .called;
        }

        parse_context.forget_from(parser, parser.task_count);

        parser.tasks[parser.task_count] = task.*;
        parser.task_count += 1;

        return .called;
    }

    pub fn invoke(parser: *Parser, held: *const ?Task) Resumed {
        assert(parser.task_count > 0);
        assert(parser.task_count <= task_count_max);
        if (held.*) |*task| assert(task.* != .statements);

        if (held.*) |*task| return parser.call(task);
        return .called;
    }

    fn task_resume(parser: *Parser, task: *Task) Resumed {
        assert(parser.task_count > 0);
        assert(task == &parser.tasks[parser.task_count - 1]);

        return switch (task.*) {
            inline else => |*state, tag| @field(Parser, @tagName(tag) ++ "_resume")(parser, state),
        };
    }

    fn statements_resume(parser: *Parser, state: *Statements) Resumed {
        assert(state.closer.is_token());
        assert(state.iteration <= loop_step_max);

        if (state.stage == .statement) {
            if (parser.position == state.before) {
                parser.record(.unexpected_token);
                parser.emit();
            }
        }

        if (state.iteration == loop_step_max) return .returned;

        state.iteration += 1;

        parser.skip_trivia();

        if (parser.current()) |kind| {
            if (state.closer != .error_token) {
                if (kind == state.closer) return .returned;
            }
        } else {
            return .returned;
        }

        state.before = parser.position;
        state.stage = .statement;

        return parser.call(&.{ .statement = .{} });
    }

    fn statement_resume(parser: *Parser, state: *Statement) Resumed {
        assert(parser.nesting <= nest_depth_max);
        if (state.stage == .done) assert(parser.nesting > 0);

        switch (state.stage) {
            .start => {
                if (parser.nesting >= nest_depth_max) {
                    parser.outcome = .too_deep;

                    parser.emit();

                    return .returned;
                }

                parser.nesting += 1;
                state.stage = .done;

                return parser.invoke(&parser.statement_task());
            },
            .done => {
                parser.nesting -= 1;

                return .returned;
            },
        }
    }

    fn statement_task(parser: *Parser) ?Task {
        assert(parser.nesting > 0);

        const kind = parser.current() orelse {
            parser.record(.expected_expression);

            return null;
        };

        assert(kind.is_token());

        switch (kind) {
            .at => return .{ .decorated = .{} },
            .brace_open => return .{ .statement_block = .{} },
            .break_keyword => parser.jump_statement(.break_statement),
            .class_keyword => return .{ .class = .{ .kind = .class_declaration } },
            .continue_keyword => parser.jump_statement(.continue_statement),
            .debugger_keyword => parser.debugger_statement(),
            .do_keyword => return .{ .do_statement = .{} },
            .export_keyword => return .{ .export_statement = .{} },
            .for_keyword => return parser.for_task(),
            .function_keyword => return .{ .function_declaration = .{} },
            .if_keyword => return .{ .if_statement = .{} },
            .return_keyword => return .{ .keyword_statement = .{ .kind = .return_statement } },
            .semicolon => parser.wrap(.empty_statement),
            .switch_keyword => return .{ .switch_statement = .{} },
            .throw_keyword => return .{ .keyword_statement = .{ .kind = .throw_statement } },
            .try_keyword => return .{ .try_statement = .{} },
            .while_keyword => return .{ .loop_statement = .{ .kind = .while_statement } },
            .with_keyword => return .{ .loop_statement = .{ .kind = .with_statement } },
            else => return parser.statement_guarded(kind),
        }

        return null;
    }

    fn statement_guarded(parser: *Parser, kind: Kind) Task {
        assert(kind.is_token());
        assert(parser.nesting > 0);

        const declaration: Task = .{ .declaration = .{} };

        switch (kind) {
            .const_keyword => {
                if (parser.typed()) {
                    if (parser.word_at(parser.ahead_position(1), "enum")) {
                        return .{ .enum_declaration = .{} };
                    }
                }

                return declaration;
            },
            .var_keyword => return declaration,
            .async_keyword => {
                if (parser.ahead(1) == .function_keyword) {
                    if (!parser.starts_line(parser.ahead_position(1))) {
                        return .{ .function_declaration = .{} };
                    }
                }
            },
            .let_keyword => if (parser.opens_a_statement_binding()) return declaration,
            .await_keyword => if (parser.opens_a_resource(1)) return declaration,
            .identifier => if (parser.opens_a_resource(0)) return declaration,
            else => {},
        }

        return parser.statement_fallback(kind);
    }

    fn statement_fallback(parser: *Parser, kind: Kind) Task {
        assert(kind.is_token());
        assert(parser.nesting > 0);

        if (kind == .import_keyword) {
            if (parser.typed()) {
                if (parser.opens_an_import_alias()) return .{ .import_alias = .{} };
            }

            const after = parser.ahead(1);
            const called = after == .dot or after == .paren_open;
            if (!called) return .{ .import_statement = .{} };
        }

        if (parser.typed_statement_task()) |task| return task;

        if (parser.statement_listed()) {
            if (lookahead.modifier_misplaced(parser)) parser.record(.unexpected_token);
        }

        if (is_name(kind)) {
            if (parser.ahead(1) == .colon) return .{ .labeled_statement = .{} };
        }

        return .{ .expression_statement = .{} };
    }

    fn statement_listed(parser: *const Parser) bool {
        assert(parser.task_count > 1);
        assert(parser.task_count <= task_count_max);

        if (!parser.typed()) return false;

        return switch (parser.tasks[parser.task_count - 2]) {
            .statements, .switch_case => true,
            else => false,
        };
    }

    fn typed_statement_task(parser: *Parser) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.nesting > 0);

        if (!parser.typed()) return null;

        const lined = !parser.starts_line(parser.ahead_position(1));

        if (parser.word("interface")) {
            if (lined) {
                if (parser.opens_a_name(1)) return .{ .interface_declaration = .{} };
            }
        }

        if (parser.word("type")) {
            if (parser.opens_an_alias()) return .{ .type_alias = .{} };
        }

        if (parser.word("enum")) {
            if (parser.opens_a_name(1)) return .{ .enum_declaration = .{} };
        }

        if (parser.word("declare")) {
            if (parser.opens_an_ambient()) return .{ .ambient_declaration = .{} };
        }

        if (parser.word("abstract")) {
            if (lined) {
                if (parser.ahead(1) == .class_keyword) {
                    return .{ .class = .{
                        .kind = .abstract_class_declaration,
                        .abstracted = true,
                    } };
                }

                if (parser.ambient) {
                    if (parser.abstract_declares_a_class()) {
                        return .{ .ambient_declaration = .{} };
                    }
                }
            }
        }

        if (parser.word("namespace")) {
            if (lined) {
                if (parser.opens_a_name(1)) return .{ .namespace_statement = .{} };
            }
        }

        if (parser.word("module")) {
            if (lined) {
                if (parser.opens_a_module(1)) return .{ .module_declaration = .{} };
            }
        }

        if (parser.word("global")) {
            if (parser.ahead(1) == .brace_open) return .{ .module_declaration = .{} };
        }

        return null;
    }

    fn statement_block_resume(parser: *Parser, state: *StatementBlock) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.statement_block);
                parser.expect(.brace_open, .unexpected_token);
                state.stage = .body;

                return parser.call(&.{ .statements = .{ .closer = .brace_close } });
            },
            .body => {
                parser.expect(.brace_close, .unexpected_token);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn expression_statement_resume(parser: *Parser, state: *ExpressionStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                state.bare_declare = parser.typed() and parser.word("declare");
                state.start = parser.significant(parser.position);

                parser.open(.expression_statement);
                state.stage = .done;

                return parser.call(&expression_required_of(true));
            },
            .done => {
                const bare = state.bare_declare and
                    parser.significant(state.start + 1) == parser.significant(parser.position);

                if (bare) {
                    _ = parser.eat(.semicolon);
                } else {
                    parser.terminate();
                }

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn declaration_resume(parser: *Parser, state: *Declaration) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                const lexical = !parser.at(.var_keyword);
                const kind: Kind = if (lexical) .lexical_declaration else .variable_declaration;

                parser.open(kind);

                if (parser.at(.await_keyword)) parser.bump();

                parser.bump();
                state.stage = .declared;

                return parser.call(&.{ .comma_list = .{
                    .item = .variable_declarator,
                    .stuck_ends = true,
                } });
            },
            .declared => {
                if (state.headed) {
                    parser.expect(.semicolon, .unexpected_token);
                } else {
                    parser.terminate();
                }

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn variable_declarator_resume(parser: *Parser, state: *VariableDeclarator) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                const kind = parser.current() orelse .error_token;
                const bindable = is_name(kind) or kind == .bracket_open or kind == .brace_open;

                parser.open(.variable_declarator);
                state.stage = .patterned;

                if (!bindable) parser.record(.expected_identifier);

                return parser.invoke(&parser.binding_task());
            },
            .patterned => {
                if (parser.typed()) {
                    if (!parser.breaks_line()) _ = parser.eat(.bang);
                }

                state.stage = .annotated;

                return parser.invoke(&parser.type_annotation_task());
            },
            .annotated => {
                state.stage = .done;

                if (parser.eat(.equal)) return parser.call(&expression_required());
                return .called;
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn comma_list_resume(parser: *Parser, state: *CommaList) Resumed {
        assert(state.iteration <= parser.steps());
        assert(parser.position <= parser.count());

        if (state.stage == .item) {
            if (!parser.eat(.comma)) return .returned;

            if (parser.position == state.before) {
                if (state.stuck_ends) return .returned;

                parser.record(.unexpected_token);
                parser.emit();
            }
        }

        if (state.iteration == parser.steps()) return .returned;

        state.iteration += 1;
        state.before = parser.position;
        state.stage = .item;

        return parser.invoke(&parser.procedure_task(state.item));
    }

    fn function_declaration_resume(parser: *Parser, state: *FunctionDeclaration) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                const skipped: u32 = @intFromBool(parser.at(.async_keyword));

                state.awaits = skipped > 0;
                state.generator = parser.ahead(skipped + 1) == .star;
                state.checkpoint = parser.anchor();
                state.stage = .head;

                return parser.call(&.{ .function_head = .{ .named = !state.anonymous } });
            },
            .head => {
                state.stage = .done;
                state.kind = .function_signature;

                if (!parser.at(.brace_open)) {
                    parser.terminate();

                    return .called;
                }

                if (state.anonymous) {
                    state.kind = if (state.generator)
                        .generator_function
                    else
                        .function_expression;
                } else {
                    state.kind = if (state.generator)
                        .generator_function_declaration
                    else
                        .function_declaration;
                }

                return parser.call(&.{ .statement_block = .{} });
            },
            .done => {
                parser.events.start_at(state.checkpoint.?, state.kind);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn function_expression_resume(parser: *Parser, state: *FunctionExpression) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                const skipped: u32 = @intFromBool(parser.at(.async_keyword));
                const generator = parser.ahead(skipped + 1) == .star;
                const kind: Kind = if (generator) .generator_function else .function_expression;

                parser.open(kind);
                state.awaits = skipped > 0;
                state.generator = generator;
                state.stage = .head;

                return parser.call(&.{ .function_head = .{} });
            },
            .head => {
                state.stage = .done;

                return parser.call(&.{ .statement_block = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn function_head_resume(parser: *Parser, state: *FunctionHead) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                _ = parser.eat(.async_keyword);

                parser.expect(.function_keyword, .unexpected_token);
                _ = parser.eat(.star);

                if (is_name(parser.current() orelse .error_token)) {
                    if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

                    parser.wrap(.identifier_node);
                } else if (state.named) {
                    parser.record(.expected_identifier);
                } else {}

                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                state.stage = .parameters;

                return parser.call(&formal_parameters_of());
            },
            .parameters => {
                state.stage = .done;

                return parser.invoke(&parser.return_annotation_task());
            },
            .done => return .returned,
        }
    }

    fn decorated_resume(parser: *Parser, state: *Decorated) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .decorated;

                return parser.call(&.{ .decorators = .{} });
            },
            .decorated => {
                const checkpoint = state.checkpoint.?;

                const task: Task = if (state.expression)
                    .{ .class = .{ .checkpoint = checkpoint, .kind = .class } }
                else
                    parser.decorated_task(checkpoint, state.default_export);

                state.stage = .done;

                return parser.call(&task);
            },
            .done => return .returned,
        }
    }

    fn declaration_ahead(parser: *Parser) bool {
        assert(parser.typed());
        assert(parser.position <= parser.count());

        return switch (parser.current() orelse .error_token) {
            .const_keyword, .function_keyword, .import_keyword => true,
            .let_keyword, .var_keyword => true,
            .async_keyword => parser.ahead(1) == .function_keyword,
            else => parser.typed_statement_task() != null,
        };
    }

    fn decorated_task(parser: *Parser, checkpoint: Checkpoint, default_export: bool) Task {
        assert(parser.position <= parser.count());
        assert(checkpoint.index <= parser.events.count());

        if (parser.at(.class_keyword)) {
            const named = !default_export or parser.names_a_class(1);
            const kind: Kind = if (named) .class_declaration else .class;

            return .{ .class = .{ .checkpoint = checkpoint, .kind = kind } };
        }

        if (parser.typed()) {
            if (parser.word("abstract")) {
                if (parser.ahead(1) == .class_keyword) {
                    if (!parser.starts_line(parser.ahead_position(1))) {
                        return .{ .class = .{
                            .checkpoint = checkpoint,
                            .kind = .abstract_class_declaration,
                            .abstracted = true,
                            .anonymous = default_export,
                        } };
                    }
                }
            }

            if (parser.word("declare")) {
                if (parser.declares_a_class(1)) {
                    return .{ .ambient_declaration = .{
                        .checkpoint = checkpoint,
                        .anonymous = default_export,
                    } };
                }
            }
        }

        const bare_export = !default_export and parser.at(.export_keyword);

        if (bare_export) {
            if (!parser.exports_a_class()) {
                if (parser.typed()) {
                    parser.record_at(.unexpected_token, parser.checkpoint_token_start(checkpoint));
                } else {
                    parser.record(.unexpected_token);
                }
            }

            return .{ .export_statement = .{ .checkpoint = checkpoint } };
        }

        const declares_other = parser.typed() and parser.declaration_ahead();

        if (declares_other) {
            parser.record_at(.unexpected_token, parser.checkpoint_token_start(checkpoint));
        } else {
            parser.record(.unexpected_token);
        }

        return .{ .statement = .{} };
    }

    fn declares_a_class(parser: *Parser, from: u32) bool {
        assert(from > 0);
        assert(parser.position <= parser.count());

        const first = parser.ahead_position(from);
        if (parser.starts_line(first)) return false;

        const kind = parser.kind_at(first) orelse return false;
        if (kind == .class_keyword) return true;
        if (!parser.word_at(first, "abstract")) return false;
        return parser.ahead(from + 1) == .class_keyword and
            !parser.starts_line(parser.ahead_position(from + 1));
    }

    fn exports_a_class(parser: *Parser) bool {
        assert(parser.at(.export_keyword));
        assert(parser.position < parser.count());

        var distance: u32 = 1;
        const defaulted = parser.ahead(distance) == .default_keyword;

        if (defaulted) distance += 1;
        if (parser.ahead(distance) == .class_keyword) return true;
        if (!parser.typed()) return false;
        if (parser.ahead(distance) == .at) return true;

        const bare_declare = !defaulted and
            parser.word_at(parser.ahead_position(distance), "declare");
        if (bare_declare) return parser.declares_a_class(distance + 1);

        if (!parser.word_at(parser.ahead_position(distance), "abstract")) return false;
        return parser.ahead(distance + 1) == .class_keyword and
            !parser.starts_line(parser.ahead_position(distance + 1));
    }

    fn decorators_resume(parser: *Parser, state: *Decorators) Resumed {
        assert(state.iteration <= parser.steps());
        assert(parser.position <= parser.count());

        if (state.stage == .decorator) parser.skip_trivia();
        if (state.iteration == parser.steps()) return .returned;

        state.iteration += 1;

        if (!parser.at(.at)) return .returned;

        state.stage = .decorator;

        return parser.call(&enclosed(.decorator, .expression_decorator));
    }

    fn class_resume(parser: *Parser, state: *Class) Resumed {
        assert(state.kind.is_node());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                if (state.checkpoint == null) state.checkpoint = parser.anchor();
                if (state.abstracted) parser.bump();

                parser.expect(.class_keyword, .unexpected_token);

                const named = parser.names_a_class(0);

                if (named) {
                    if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

                    parser.wrap(if (parser.typed()) .type_identifier else .identifier_node);
                }

                const needs_name = !named and state.kind != .class and !state.anonymous;
                if (needs_name) parser.record(.expected_identifier);

                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                state.stage = .heritage;

                return parser.call(&.{ .class_heritage = .{} });
            },
            .heritage => {
                state.stage = .done;

                return parser.call(&.{ .list = .{
                    .kind = .class_body,
                    .opening = .expect,
                    .closer = .brace_close,
                    .item = .class_member,
                    .style = .semicolon_skips,
                } });
            },
            .done => {
                parser.events.start_at(state.checkpoint.?, state.kind);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn class_heritage_resume(parser: *Parser, state: *ClassHeritage) Resumed {
        assert(state.iteration <= parser.steps());
        assert(parser.position <= parser.count());

        if (state.stage == .start) {
            const implemented = parser.typed() and parser.word("implements");
            const heritable = parser.at(.extends_keyword) or implemented;
            if (!heritable) return .returned;

            parser.open(.class_heritage);
            state.stage = .clause;
        }

        if (state.stage == .plain) {
            parser.events.finish();

            return .returned;
        }

        if (state.iteration < parser.steps()) {
            state.iteration += 1;

            if (parser.at(.extends_keyword)) {
                if (!parser.typed()) {
                    parser.bump();
                    state.stage = .plain;

                    return parser.call(&expression_heritage());
                }

                return parser.call(&enclosed(.extends_clause, .heritage_list));
            }

            if (parser.typed()) {
                if (parser.word("implements")) {
                    return parser.call(&enclosed(.implements_clause, .type_list));
                }
            }
        }

        parser.events.finish();

        return .returned;
    }

    fn heritage_item_resume(parser: *Parser, state: *HeritageItem) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                state.stage = .typed;

                return parser.call(&expression_heritage());
            },
            .typed => {
                state.stage = .done;

                return parser.invoke(&parser.type_arguments_task());
            },
            .done => return .returned,
        }
    }

    fn class_member_resume(parser: *Parser, state: *ClassMember) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.decorated = parser.at(.at);
                state.stage = .decorated;

                return parser.call(&.{ .decorators = .{} });
            },
            .decorated => return parser.class_member_open(state),
            .indexed => {
                parser.terminate();

                return .returned;
            },
            .keyed => {
                _ = parser.eat(.question);

                if (parser.typed()) {
                    if (!parser.breaks_line()) _ = parser.eat(.bang);
                }

                state.stage = .annotated;

                return parser.invoke(&parser.type_annotation_task());
            },
            .annotated => {
                state.stage = .valued;

                if (!parser.eat(.equal)) return .called;

                if (state.abstracted) parser.record(.unexpected_token);

                return parser.call(&expression_required());
            },
            .valued => {
                const kind: Kind = if (parser.typed())
                    .public_field_definition
                else
                    .field_definition;

                parser.events.start_at(state.checkpoint.?, kind);
                parser.events.finish();
                parser.terminate();

                return .returned;
            },
            .done => return .returned,
        }
    }

    fn class_member_open(parser: *Parser, state: *ClassMember) Resumed {
        assert(state.stage == .decorated);
        assert(state.checkpoint != null);

        if (state.decorated) {
            if (parser.method_ahead(false)) {
                if (parser.typed()) return .returned;

                state.stage = .done;

                return parser.call(&.{ .method_definition = .{ .checkpoint = state.checkpoint } });
            }
        }

        state.stage = .done;

        if (parser.at(.static_keyword)) {
            if (parser.ahead(1) == .brace_open) {
                return parser.call(&enclosed(.class_static_block, .statement_block));
            }
        }

        if (parser.method_ahead(false)) return parser.call(&.{ .method_definition = .{} });

        if (parser.typed()) {
            if (parser.index_member_ahead()) {
                state.stage = .indexed;

                return parser.call(&.{ .index_signature = .{} });
            }
        }

        state.abstracted = parser.field_modifiers();
        state.stage = .keyed;

        return parser.invoke(&parser.property_key_task());
    }

    fn index_member_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        var position = parser.significant(parser.position);

        for (0..modifier_words.len + 1) |_| {
            const kind = parser.kind_at(position) orelse return false;
            if (kind == .bracket_open) return lookahead.index_signature_at(parser, position);
            if (!parser.modifier_at(position)) return false;

            position = parser.significant(position + 1);
        }

        return false;
    }

    pub fn modifier_at(parser: *Parser, position: u32) bool {
        assert(position < parser.count());
        assert(parser.tokens.len == parser.raw.len);

        const kind = parser.raw[position];
        if (kind == .async_keyword) return true;
        if (kind == .static_keyword) return true;

        for (modifier_words) |modifier| {
            if (parser.word_at(position, modifier)) return true;
        }

        return false;
    }

    fn parenthesized_resume(parser: *Parser, state: *Parenthesized) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.parenthesized_expression);
                parser.expect(.paren_open, .unexpected_token);
                state.stage = .done;

                return parser.call(&expression_required_of(true));
            },
            .done => {
                parser.expect(.paren_close, .unexpected_token);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn if_statement_resume(parser: *Parser, state: *IfStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);
        assert(state.chained <= parser.count());

        switch (state.stage) {
            .start => {
                parser.open(.if_statement);
                parser.bump();
                state.stage = .condition;

                return parser.call(&.{ .parenthesized = .{} });
            },
            .condition => {
                state.stage = .body;

                return parser.call(&.{ .statement = .{} });
            },
            .body => {
                if (parser.at(.else_keyword)) {
                    if (parser.ahead(1) == .if_keyword) {
                        parser.open(.else_clause);
                        parser.bump();
                        parser.open(.if_statement);
                        parser.bump();
                        state.chained += 1;
                        state.stage = .condition;

                        return parser.call(&.{ .parenthesized = .{} });
                    }

                    state.stage = .done;

                    return parser.call(&enclosed(.else_clause, .statement));
                }

                state.stage = .done;

                return .called;
            },
            .done => {
                for (0..state.chained) |_| {
                    parser.events.finish();
                    parser.events.finish();
                }

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn loop_statement_resume(parser: *Parser, state: *LoopStatement) Resumed {
        assert(state.kind.is_node());
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                parser.open(state.kind);
                parser.bump();
                state.stage = .condition;

                return parser.call(&.{ .parenthesized = .{} });
            },
            .condition => {
                state.stage = .done;

                return parser.call(&.{ .statement = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn do_statement_resume(parser: *Parser, state: *DoStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.do_statement);
                parser.bump();
                state.stage = .body;

                return parser.call(&.{ .statement = .{} });
            },
            .body => {
                parser.expect(.while_keyword, .unexpected_token);
                state.stage = .done;

                return parser.call(&.{ .parenthesized = .{} });
            },
            .done => {
                _ = parser.eat(.semicolon);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn for_task(parser: *Parser) Task {
        assert(parser.at(.for_keyword));
        assert(parser.nesting > 0);

        if (parser.ahead(1) == .await_keyword) return .{ .for_in_statement = .{} };
        if (lookahead.iterates(parser)) return .{ .for_in_statement = .{} };
        return .{ .for_statement = .{} };
    }

    fn for_statement_resume(parser: *Parser, state: *ForStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => return parser.for_open(state),
            .initializer => {
                parser.expect(.semicolon, .unexpected_token);
                state.stage = .initialized;

                return .called;
            },
            .initialized => {
                state.stage = .conditioned;

                if (parser.at(.semicolon)) {
                    parser.wrap(.empty_statement);

                    return .called;
                }

                state.stage = .condition;

                return parser.call(&expression_of(true));
            },
            .condition => {
                parser.expect(.semicolon, .unexpected_token);
                state.stage = .conditioned;

                return .called;
            },
            .conditioned => {
                state.stage = .updated;

                if (!parser.at(.paren_close)) return parser.call(&expression_of(true));
                return .called;
            },
            .updated => {
                parser.expect(.paren_close, .unexpected_token);
                state.stage = .done;

                return parser.call(&.{ .statement = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn for_in_statement_resume(parser: *Parser, state: *ForInStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => return parser.for_in_open(state),
            .patterned => {
                const initialized = state.target_start == position_none and parser.eat(.equal);

                if (initialized) {
                    state.stage = .initialized;

                    return parser.call(&expression_iterated());
                }

                return parser.for_in_iterate(state);
            },
            .initialized => return parser.for_in_iterate(state),
            .subject => {
                parser.expect(.paren_close, .unexpected_token);
                state.stage = .done;

                return parser.call(&.{ .statement = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn for_open(parser: *Parser, state: *ForStatement) Resumed {
        assert(state.stage == .start);
        assert(parser.at(.for_keyword));

        parser.open(.for_statement);
        parser.bump();
        parser.expect(.paren_open, .unexpected_token);
        state.stage = .initialized;

        if (parser.at(.semicolon)) {
            parser.wrap(.empty_statement);

            return .called;
        }

        const resource = parser.opens_a_resource(0) or
            (parser.at(.await_keyword) and parser.opens_a_resource(1));

        const declared = parser.declares_ahead() or resource;

        if (declared) {
            return parser.call(&.{ .declaration = .{ .headed = true } });
        }

        state.stage = .initializer;

        return parser.call(&expression_of(true));
    }

    fn for_in_open(parser: *Parser, state: *ForInStatement) Resumed {
        assert(state.stage == .start);
        assert(parser.at(.for_keyword));

        parser.open(.for_in_statement);
        parser.bump();

        const await_position = parser.significant(parser.position);
        state.awaited = parser.eat(.await_keyword);

        if (state.awaited) {
            const context = context_here(parser);
            const allowed = context.awaits or (parser.typed() and context.top_level);

            if (!allowed) {
                parser.record_at(.unexpected_token, await_position);
            }
        }

        parser.expect(.paren_open, .unexpected_token);

        var awaited = false;

        if (parser.at(.await_keyword)) {
            awaited = parser.iterates_a_resource(1);

            if (awaited) parser.bump();
        }

        state.resource = awaited or parser.iterates_a_resource(0);

        const declared = parser.declares_ahead() or state.resource;

        state.stage = .patterned;

        if (!declared) {
            state.target_start = parser.significant(parser.position);

            return parser.invoke(&parser.iteration_target_task());
        }

        parser.bump();

        return parser.invoke(&parser.binding_task());
    }

    fn for_in_iterate(parser: *Parser, state: *ForInStatement) Resumed {
        assert(state.stage == .patterned or state.stage == .initialized);
        assert(parser.position <= parser.count());

        const each = parser.at(.of_keyword);
        const only_of = state.resource or state.awaited;

        if (only_of) {
            if (parser.at(.in_keyword)) parser.record(.unexpected_token);
        }

        const target_started = each and state.target_start != position_none;

        if (target_started) {
            const first = parser.kind_at(state.target_start);
            const bare_async = !state.awaited and first == .async_keyword;

            if (first == .let_keyword) {
                parser.record_at(.unexpected_token, state.target_start);
            } else if (bare_async) {
                const after = parser.significant(state.target_start + 1);
                const here = parser.significant(parser.position);

                if (after == here) parser.record_at(.unexpected_token, state.target_start);
            } else {}
        }

        const iterated = parser.eat(.in_keyword) or parser.eat(.of_keyword);

        if (!iterated) parser.record(.unexpected_token);

        state.stage = .subject;

        return parser.call(&expression_required_of(!each));
    }

    fn declares_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const kind = parser.current() orelse return false;
        if (kind == .let_keyword) return parser.typed() or parser.opens_a_binding();
        return declares(kind);
    }

    fn switch_statement_resume(parser: *Parser, state: *SwitchStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.switch_statement);
                parser.bump();
                state.stage = .subject;

                return parser.call(&.{ .parenthesized = .{} });
            },
            .subject => {
                state.stage = .done;

                return parser.call(&.{ .switch_body = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn switch_body_resume(parser: *Parser, state: *SwitchBody) Resumed {
        assert(state.iteration <= parser.steps());
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                parser.open(.switch_body);
                parser.expect(.brace_open, .unexpected_token);
            },
            .item => if (parser.position == state.before) {
                parser.record(.unexpected_token);
                parser.emit();
            },
        }

        state.stage = .item;

        if (parser.switch_item(state)) |task| return parser.call(&task);

        parser.expect(.brace_close, .unexpected_token);
        parser.events.finish();

        return .returned;
    }

    fn switch_item(parser: *Parser, state: *SwitchBody) ?Task {
        assert(state.stage == .item);
        assert(state.iteration <= parser.steps());

        if (state.iteration == parser.steps()) return null;

        state.iteration += 1;

        parser.skip_trivia();

        const kind = parser.current() orelse return null;
        if (kind == .brace_close) return null;

        state.before = parser.position;

        return switch (kind) {
            .case_keyword => .{ .switch_case = .{ .kind = .switch_case } },
            .default_keyword => blk: {
                if (state.defaulted) parser.record(.unexpected_token);

                state.defaulted = true;

                break :blk .{ .switch_case = .{ .kind = .switch_default } };
            },
            else => blk: {
                parser.record(.unexpected_token);

                break :blk .{ .statement = .{} };
            },
        };
    }

    fn switch_case_resume(parser: *Parser, state: *SwitchCase) Resumed {
        assert(state.kind.is_node());
        assert(state.iteration <= parser.steps());

        switch (state.stage) {
            .start => {
                parser.open(state.kind);
                parser.bump();
                state.stage = .head;

                if (state.kind == .switch_case) return parser.call(&expression_required_of(true));
                return .called;
            },
            .head => parser.expect(.colon, .expected_colon),
            .item => if (parser.position == state.before) {
                parser.record(.unexpected_token);
                parser.emit();
            },
        }

        state.stage = .item;

        if (state.iteration < parser.steps()) {
            state.iteration += 1;

            parser.skip_trivia();

            const kind = parser.current() orelse .brace_close;

            const closes = kind == .brace_close or kind == .case_keyword or
                kind == .default_keyword;

            if (!closes) {
                state.before = parser.position;

                return parser.call(&.{ .statement = .{} });
            }
        }

        parser.events.finish();

        return .returned;
    }

    fn try_statement_resume(parser: *Parser, state: *TryStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.try_statement);
                parser.bump();
                state.stage = .block;

                return parser.call(&.{ .statement_block = .{} });
            },
            .block => return parser.try_catch_open(state),
            .caught => {
                state.stage = .typed;

                return parser.invoke(&parser.type_annotation_task());
            },
            .typed => {
                parser.expect(.paren_close, .unexpected_token);
                state.stage = .handler;

                return parser.call(&.{ .statement_block = .{} });
            },
            .handler => {
                parser.events.finish();

                return parser.try_finally_open(state);
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn try_catch_open(parser: *Parser, state: *TryStatement) Resumed {
        assert(state.stage == .block);
        assert(parser.position <= parser.count());

        if (!parser.at(.catch_keyword)) return parser.try_finally_open(state);

        parser.open(.catch_clause);
        parser.bump();

        if (parser.eat(.paren_open)) {
            state.stage = .caught;

            return parser.invoke(&parser.binding_task());
        }

        state.stage = .handler;

        return parser.call(&.{ .statement_block = .{} });
    }

    fn try_finally_open(parser: *Parser, state: *TryStatement) Resumed {
        assert(state.stage == .block or state.stage == .handler);
        assert(parser.position <= parser.count());

        const caught = state.stage == .handler;

        state.stage = .done;

        if (parser.at(.finally_keyword)) {
            return parser.call(&enclosed(.finally_clause, .statement_block));
        }

        if (!caught) parser.record(.expected_catch_or_finally);

        return .called;
    }

    fn keyword_statement_resume(parser: *Parser, state: *KeywordStatement) Resumed {
        assert(state.kind == .return_statement or state.kind == .throw_statement);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                const keyword_position = parser.significant(parser.position);

                parser.open(state.kind);
                parser.bump();
                state.stage = .done;

                if (state.kind == .throw_statement) {
                    const bare = parser.breaks_line() and !parser.starts_expression(0);

                    if (bare) {
                        parser.record_at(.illegal_newline_after_throw, keyword_position);

                        return .called;
                    }

                    return parser.call(&expression_required_of(true));
                }

                if (parser.breaks_line()) return .called;
                if (!parser.starts_expression(0)) return .called;
                return parser.call(&expression_of(true));
            },
            .done => {
                parser.terminate();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn labeled_statement_resume(parser: *Parser, state: *LabeledStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.labeled_statement);

                if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

                parser.wrap(.statement_identifier);
                parser.expect(.colon, .expected_colon);
                state.stage = .done;

                return parser.call(&.{ .statement = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn import_statement_resume(parser: *Parser, state: *ImportStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.import_statement);
                parser.bump();
                parser.import_head();
                state.stage = .done;

                return parser.invoke(&parser.import_attribute_task());
            },
            .done => {
                parser.terminate();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn export_statement_resume(parser: *Parser, state: *ExportStatement) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage == .done) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                if (state.checkpoint == null) state.checkpoint = parser.anchor();

                parser.bump();
                state.owes = parser.export_owes();
                state.stage = .done;

                const task = parser.export_task();
                state.trails = parser.export_trails(&task);

                return parser.invoke(&task);
            },
            .done => {
                if (state.owes) {
                    parser.terminate();
                } else if (state.trails) {
                    _ = parser.eat(.semicolon);
                } else {}

                parser.events.start_at(state.checkpoint.?, .export_statement);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn export_task(parser: *Parser) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        if (parser.typed_star_ahead()) parser.bump();

        if (parser.at(.star)) {
            const sourced = parser.export_star();
            return parser.export_attribute_task(sourced);
        }

        const clause = parser.at(.brace_open) or parser.typed_clause_ahead();

        if (clause) {
            const sourced = parser.export_clause();
            return parser.export_attribute_task(sourced);
        }

        if (parser.at(.default_keyword)) {
            parser.bump();

            return parser.export_default_task();
        }

        if (parser.typed()) {
            if (parser.word("namespace")) {
                if (parser.opens_a_name(1)) return .{ .internal_module = .{} };
            }

            if (parser.at(.equal)) {
                parser.bump();

                return expression_required();
            }

            if (parser.namespace_exported()) {
                parser.bump();
                parser.bump();

                if (is_name(parser.current() orelse .error_token)) {
                    parser.wrap(.identifier_node);
                } else {
                    parser.record(.unexpected_token);
                }

                return null;
            }
        }

        if (!parser.exports_a_declaration()) parser.record(.unexpected_token);

        return .{ .statement = .{} };
    }

    fn exports_a_declaration(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        const kind = parser.current() orelse return false;

        switch (kind) {
            .at, .class_keyword, .const_keyword, .function_keyword, .var_keyword => return true,
            .let_keyword => return parser.opens_a_binding(),
            .async_keyword => return parser.ahead(1) == .function_keyword and
                !parser.starts_line(parser.ahead_position(1)),
            .import_keyword => return parser.typed(),
            else => {},
        }

        if (!parser.typed()) return false;
        if (parser.word("type")) return parser.opens_an_alias();

        if (parser.word("abstract")) {
            const abstract_class = parser.ahead(1) == .class_keyword and
                !parser.starts_line(parser.ahead_position(1));
            if (abstract_class) return true;
            return parser.ambient and parser.abstract_declares_a_class();
        }

        if (parser.word("declare")) return parser.opens_an_ambient();

        const lined = !parser.starts_line(parser.ahead_position(1));

        if (parser.word("module")) {
            const ambient_module = lined and parser.ahead(1) == .string;
            if (ambient_module) return true;
        }

        for (exported_words) |text| {
            if (!parser.word(text)) continue;

            const broken_keyword = !lined and !std.mem.eql(u8, text, "enum");
            if (broken_keyword) return false;
            return parser.opens_a_name(1);
        }

        return false;
    }

    fn namespace_exported(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.typed());

        if (!parser.word("as")) return false;
        return parser.word_at(parser.ahead_position(1), "namespace");
    }

    fn export_owes(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        if (parser.at(.star)) return true;
        if (parser.at(.brace_open)) return true;
        if (parser.typed_clause_ahead()) return true;
        if (parser.typed_star_ahead()) return true;
        if (parser.at(.equal)) return parser.typed();

        if (parser.typed()) {
            if (parser.namespace_exported()) return true;
        }

        if (!parser.at(.default_keyword)) return false;

        const kind = parser.ahead(1) orelse return true;
        const async_function = kind == .async_keyword and
            parser.ahead(2) == .function_keyword and
            !parser.starts_line(parser.ahead_position(2));

        if (kind == .at) return false;
        if (kind == .function_keyword) return false;
        if (kind == .class_keyword) return false;
        if (async_function) return false;
        if (!parser.typed()) return true;

        const abstracted = parser.word_at(parser.ahead_position(1), "abstract") and
            parser.ahead(2) == .class_keyword and
            !parser.starts_line(parser.ahead_position(2));

        const interfaced = parser.word_at(parser.ahead_position(1), "interface") and
            parser.opens_a_name(2);

        return !abstracted and !interfaced;
    }

    fn export_trails(parser: *Parser, task: *const ?Task) bool {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        const held = task.* orelse return false;

        return switch (held) {
            .function_expression => true,
            .function_declaration => |declaration| declaration.anonymous,
            .class => |class| class.kind == .class,
            else => false,
        };
    }

    fn typed_star_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (!parser.typed()) return false;
        if (!parser.word("type")) return false;

        const result = parser.ahead(1) == .star;

        assert(parser.word("type"));

        return result;
    }

    fn typed_clause_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (!parser.typed()) return false;
        if (!parser.word("type")) return false;

        const result = parser.ahead(1) == .brace_open;

        assert(parser.word("type"));

        return result;
    }

    fn export_default_task(parser: *Parser) Task {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        const kind = parser.current() orelse .error_token;
        const async_function = kind == .async_keyword and
            parser.ahead(1) == .function_keyword and
            !parser.starts_line(parser.ahead_position(1));

        const opens_function = kind == .function_keyword or async_function;

        if (opens_function) {
            if (parser.names_a_function()) return .{ .function_declaration = .{} };
            if (parser.typed()) return .{ .function_declaration = .{ .anonymous = true } };
            return .{ .function_expression = .{} };
        }

        if (kind == .at) return .{ .decorated = .{ .default_export = true } };

        if (kind == .class_keyword) {
            const named = parser.names_a_class(1);
            const held: Kind = if (named) .class_declaration else .class;

            return .{ .class = .{ .kind = held } };
        }

        if (parser.typed()) {
            if (parser.word("abstract")) {
                if (parser.ahead(1) == .class_keyword) {
                    if (!parser.starts_line(parser.ahead_position(1))) {
                        return .{ .class = .{
                            .kind = .abstract_class_declaration,
                            .abstracted = true,
                            .anonymous = true,
                        } };
                    }
                }
            }

            if (parser.word("interface")) {
                if (parser.opens_a_name(1)) return .{ .interface_declaration = .{} };
            }
        }

        return expression_required();
    }

    fn interface_declaration_resume(parser: *Parser, state: *InterfaceDeclaration) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.interface_declaration);
                parser.bump();

                if (is_name(parser.current() orelse .error_token)) parser.type_name();

                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                state.stage = .extended;

                if (!parser.at(.extends_keyword)) return .called;
                return parser.call(&enclosed(.extends_type_clause, .type_list));
            },
            .extended => {
                state.stage = .done;

                return parser.call(&.{ .list = .{
                    .kind = .interface_body,
                    .opening = .expect,
                    .closer = .brace_close,
                    .item = .signature,
                    .style = .separator_skips,
                } });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn type_alias_resume(parser: *Parser, state: *TypeAlias) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.type_alias_declaration);
                parser.bump();

                if (is_name(parser.current() orelse .error_token)) {
                    parser.type_name();
                } else {
                    parser.record(.expected_identifier);
                }

                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                _ = parser.eat(.equal);
                state.stage = .done;

                return parser.call(&.{ .type_expression = .{} });
            },
            .done => {
                parser.terminate();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn enum_declaration_resume(parser: *Parser, state: *EnumDeclaration) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.enum_declaration);
                _ = parser.eat(.const_keyword);

                parser.bump();

                if (is_name(parser.current() orelse .error_token)) {
                    parser.wrap(.identifier_node);
                } else {
                    parser.record(.expected_identifier);
                }

                state.stage = .done;

                return parser.call(&.{ .list = .{
                    .kind = .enum_body,
                    .opening = .expect,
                    .closer = .brace_close,
                    .item = .enum_member,
                    .style = .comma_skips,
                } });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn enum_member_resume(parser: *Parser, state: *EnumMember) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .keyed;

                return parser.invoke(&parser.property_key_task());
            },
            .keyed => {
                if (!parser.at(.equal)) return .returned;

                parser.bump();
                state.stage = .done;

                return parser.call(&expression_required());
            },
            .done => {
                parser.events.start_at(state.checkpoint.?, .enum_assignment);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn ambient_declaration_resume(parser: *Parser, state: *AmbientDeclaration) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage == .done) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                if (state.checkpoint == null) state.checkpoint = parser.anchor();

                const abstracted = parser.word("abstract");

                parser.bump();
                state.stage = .done;

                if (abstracted) {
                    parser.bump();

                    return parser.call(&.{ .class = .{ .kind = .abstract_class_declaration } });
                }

                if (state.anonymous) return parser.call(&parser.ambient_class_task());
                return parser.call(&parser.ambient_task());
            },
            .done => {
                parser.events.start_at(state.checkpoint.?, .ambient_declaration);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn ambient_class_task(parser: *Parser) Task {
        assert(parser.position <= parser.count());
        assert(parser.at(.class_keyword) or parser.word("abstract"));

        if (parser.word("abstract")) {
            return .{ .class = .{
                .kind = .abstract_class_declaration,
                .abstracted = true,
                .anonymous = true,
            } };
        }

        const named = parser.names_a_class(1);
        return .{ .class = .{ .kind = if (named) .class_declaration else .class } };
    }

    fn ambient_task(parser: *Parser) Task {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        if (parser.at(.let_keyword)) return .{ .declaration = .{} };

        if (parser.at(.await_keyword)) {
            if (parser.opens_ambient_await_using(parser.significant(parser.position))) {
                return .{ .declaration = .{} };
            }
        }

        if (parser.word("using")) {
            if (parser.opens_ambient_using(parser.significant(parser.position))) {
                return .{ .declaration = .{} };
            }
        }

        if (parser.word("enum")) return .{ .enum_declaration = .{} };

        if (parser.word("global")) {
            parser.bump();

            return .{ .statement_block = .{} };
        }

        if (parser.word("type")) {
            if (parser.opens_a_name(1)) {
                if (parser.starts_line(parser.ahead_position(1))) parser.record(.unexpected_token);
            }

            return .{ .type_alias = .{} };
        }

        if (parser.word("module")) {
            if (parser.opens_a_module(1)) return .{ .module_declaration = .{} };
        }

        if (parser.word("namespace")) {
            if (parser.opens_a_name(1)) return .{ .internal_module = .{} };
        }

        return .{ .statement = .{} };
    }

    fn internal_module_resume(parser: *Parser, state: *InternalModule) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.internal_module);
                parser.bump();
                state.stage = .named;

                return parser.invoke(&parser.module_name_task());
            },
            .named => {
                state.stage = .done;

                return parser.call(&.{ .statement_block = .{} });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn module_declaration_resume(parser: *Parser, state: *ModuleDeclaration) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.module);
                parser.bump();
                state.stringed = parser.at(.string);
                state.stage = .named;

                return parser.invoke(&parser.module_name_task());
            },
            .named => {
                state.stage = .done;

                if (parser.at(.brace_open)) return parser.call(&.{ .statement_block = .{} });

                if (state.stringed) {
                    parser.terminate();

                    return .called;
                }

                parser.expect(.brace_open, .unexpected_token);

                return .called;
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn module_name_task(parser: *Parser) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        if (parser.at(.string)) {
            parser.wrap(.string_node);

            return null;
        }

        if (parser.at(.brace_open)) return null;
        return .{ .type_reference = .{ .leaf = .identifier_node } };
    }

    fn import_alias_resume(parser: *Parser, state: *ImportAlias) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                const is_type = parser.names_a_type_alias();

                parser.open(.import_alias);
                parser.bump();

                if (is_type) parser.bump();

                if (is_name(parser.current() orelse .error_token)) {
                    parser.wrap(.identifier_node);
                } else {
                    parser.record(.expected_identifier);
                }

                _ = parser.eat(.equal);
                state.stage = .done;

                if (!is_name(parser.current() orelse .error_token)) {
                    parser.record(.expected_identifier);

                    return .called;
                }

                parser.alias_target_check();

                return parser.call(&.{ .type_reference = .{ .leaf = .identifier_node } });
            },
            .done => {
                parser.terminate();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn alias_target_check(parser: *Parser) void {
        const segments = lookahead.segments_ahead(parser);
        var position = parser.significant(parser.position);

        assert(segments > 0);
        assert(is_name(parser.raw[position]));

        for (0..segments) |_| {
            const named = is_name(parser.kind_at(position) orelse .error_token);
            const banned = !named or parser.reserved_at(position);

            if (banned) {
                parser.record_at(.invalid_identifier, position);

                return;
            }

            position = parser.significant(parser.significant(position + 1) + 1);
        }
    }

    fn namespace_statement_resume(parser: *Parser, state: *NamespaceStatement) Resumed {
        assert(parser.position <= parser.count());
        assert(parser.nesting <= nest_depth_max);

        switch (state.stage) {
            .start => {
                parser.open(.expression_statement);
                state.stage = .done;

                return parser.call(&.{ .internal_module = .{} });
            },
            .done => {
                _ = parser.eat(.semicolon);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn list_resume(parser: *Parser, state: *List) Resumed {
        assert(is_closer_of_list(state.closer));
        assert(state.iteration <= parser.steps());

        switch (state.stage) {
            .start => {
                parser.list_open(state);
            },
            .item => {
                if (parser.position == state.before) {
                    const kept = parser.trial_strict != position_none and
                        state.kind == .type_parameters;

                    if (kept) return parser.list_close(state);

                    parser.record(.unexpected_token);
                }

                state.items += 1;

                if (state.style == .comma_ends) {
                    if (!parser.eat(.comma)) return parser.list_close(state);
                }

                if (parser.position == state.before) parser.emit();

                state.owed = true;
            },
        }

        state.stage = .item;

        for (0..parser.steps()) |_| {
            if (state.iteration == parser.steps()) break;

            state.iteration += 1;

            parser.skip_trivia();

            if (parser.at(state.closer)) break;
            if (parser.current() == null) break;

            const separator_position = parser.significant(parser.position);

            if (parser.list_separator(state.style)) {
                if (!state.owed) {
                    if (!list_elides(state)) {
                        parser.record_at(.unexpected_token, separator_position);
                    }
                }

                state.owed = false;

                continue;
            }

            if (state.owed) {
                if (!parser.list_parted(state.style)) parser.record(.unexpected_token);
            }

            state.owed = false;
            state.before = parser.position;

            return parser.invoke(&parser.procedure_task(state.item));
        }

        return parser.list_close(state);
    }

    fn list_open(parser: *Parser, state: *const List) void {
        assert(state.stage == .start);
        assert(is_closer_of_list(state.closer));

        if (state.kind != .error_node) parser.open(state.kind);

        switch (state.opening) {
            .bump => parser.bump(),
            .eat => _ = parser.eat(opener_of(state.closer)),
            .expect => parser.expect(opener_of(state.closer), .unexpected_token),
            .none => {},
        }
    }

    fn list_separator(parser: *Parser, style: Style) bool {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        return switch (style) {
            .comma_ends => false,
            .comma_skips => parser.eat(.comma),
            .semicolon_skips => parser.eat(.semicolon),
            .separator_skips => parser.eat(.semicolon) or parser.eat(.comma),
        };
    }

    fn list_parted(parser: *Parser, style: Style) bool {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        return switch (style) {
            .comma_ends, .semicolon_skips => true,
            .comma_skips => false,
            .separator_skips => parser.breaks_line(),
        };
    }

    fn list_close(parser: *Parser, state: *const List) Resumed {
        assert(state.stage == .item);
        assert(parser.position <= parser.count());

        if (state.kind == .error_node) return .returned;

        const filled = state.kind == .type_arguments or state.kind == .type_parameters;
        const kept = state.kind == .type_parameters;

        if (filled) {
            if (state.items == 0) {
                if (kept) parser.record_kept(.expected_type) else parser.record(.expected_type);
            }
        }

        if (kept) {
            parser.expect_kept(state.closer, .unexpected_token);
        } else {
            parser.expect(state.closer, .unexpected_token);
        }

        parser.events.finish();

        return .returned;
    }

    fn enclosed_resume(parser: *Parser, state: *Enclosed) Resumed {
        assert(state.kind.is_node());
        assert(state.closer.is_token());

        switch (state.stage) {
            .start => {
                parser.open(state.kind);
                parser.bump();
                state.stage = .done;

                return parser.invoke(&parser.procedure_task(state.inner));
            },
            .done => {
                if (state.closer != .error_token) parser.expect(state.closer, .unexpected_token);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn procedure_task(parser: *Parser, procedure: Procedure) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        return switch (procedure) {
            .binding_element => .{ .pattern_element = .{ .bound = true } },
            .binding_pattern => parser.binding_element_task(),
            .class_member => .{ .class_member = .{} },
            .enum_member => .{ .enum_member = .{} },
            .expression_decorator => expression_decorated(),
            .expression_required => expression_required(),
            .expression_single => expression_of(false),
            .heritage_item => .{ .heritage_item = .{} },
            .heritage_list => .{ .comma_list = .{ .item = .heritage_item } },
            .object_binding_member => parser.object_pattern_member_task(true),
            .object_pattern_member => parser.object_pattern_member_task(false),
            .parameter => .{ .parameter = .{} },
            .pattern => parser.pattern_task(),
            .pattern_element => .{ .pattern_element = .{} },
            .signature => parser.signature_task(),
            .statement => .{ .statement = .{} },
            .statement_block => .{ .statement_block = .{} },
            .tuple_member => parser.tuple_member_task(),
            .type_expression => .{ .type_expression = .{} },
            .type_list => .{ .comma_list = .{ .item = .type_listed } },
            .type_listed => parser.type_listed_task(),
            .type_operand => parser.type_operand_task(),
            .type_parameter => .{ .type_parameter = .{} },
            .type_predicate => .{ .type_predicate = .{} },
            .variable_declarator => .{ .variable_declarator = .{} },
        };
    }

    fn type_listed_task(parser: *Parser) Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        if (parse_types.type_refused(parser)) parser.record(.expected_type);

        return .{ .type_expression = .{} };
    }

    fn iteration_target_task(parser: *Parser) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        const kind = parser.current() orelse return null;

        switch (kind) {
            .brace_open, .bracket_open => {
                const position = parser.significant(parser.position);
                const after = parser.significant(parser.balanced_end(position));
                if (iterates_over(parser.kind_at(after))) return parser.pattern_task();
            },
            else => if (is_name(kind)) {
                if (iterates_over(parser.ahead(1))) return parser.pattern_task();
            },
        }

        return expression_iterated();
    }

    fn pattern_task(parser: *Parser) ?Task {
        return parser.pattern_named(.{
            .allow_rest = true,
            .allow_this = false,
            .bound = false,
            .undefined_leaf = .undefined,
        });
    }

    fn binding_task(parser: *Parser) ?Task {
        return parser.pattern_named(.{
            .allow_rest = false,
            .allow_this = false,
            .bound = true,
            .undefined_leaf = .identifier_node,
        });
    }

    fn binding_element_task(parser: *Parser) ?Task {
        return parser.pattern_named(.{
            .allow_rest = false,
            .allow_this = false,
            .bound = true,
            .undefined_leaf = .undefined,
        });
    }

    fn parameter_pattern_task(parser: *Parser) ?Task {
        return parser.pattern_named(.{
            .allow_rest = true,
            .allow_this = parser.typed(),
            .bound = true,
            .undefined_leaf = .undefined,
        });
    }

    fn pattern_named(parser: *Parser, options: PatternOptions) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);
        assert(options.undefined_leaf == .undefined or options.undefined_leaf == .identifier_node);
        if (options.undefined_leaf == .identifier_node) assert(options.bound);

        const kind = parser.current() orelse return null;

        switch (kind) {
            .brace_open, .bracket_open => {
                if (options.bound) return pattern_nested(kind, true);
                if (!parser.literal_reached()) return pattern_nested(kind, false);
            },
            .dot_dot_dot => {
                if (!options.allow_rest) parser.record(.unexpected_token);
                if (parser.ahead(1) == .dot_dot_dot) parser.record(.unexpected_token);

                const rest: Procedure = if (options.bound) .binding_pattern else .pattern;
                return enclosed(.rest_pattern, rest);
            },
            else => {},
        }

        const this_target = options.allow_this and kind == .this_keyword;

        if (this_target) {
            parser.wrap(.this);

            return null;
        }

        if (is_name(kind)) {
            const next = parser.ahead(1);
            const reached = reaches(next);
            const asserted = !options.bound and parser.assertion_ahead();
            const continued = !options.bound and continues_invalid_target(next);
            const bare = options.bound or (!reached and !asserted and !continued);

            if (bare) {
                if (parser.identifier_banned_here(false)) {
                    if (options.bound) {
                        parser.record_kept(.invalid_identifier);
                    } else {
                        parser.record(.invalid_identifier);
                    }
                }

                const leaf = if (kind == .undefined_keyword)
                    options.undefined_leaf
                else
                    .identifier_node;

                parser.wrap(leaf);

                return null;
            }
        }

        const missing_name = options.bound or !parser.starts_expression(0);
        if (missing_name) parser.record(.expected_identifier);

        return expression_of(false);
    }

    fn continues_invalid_target(kind: ?Kind) bool {
        if (kind) |held| assert(held.is_token());

        const held = kind orelse return false;

        switch (held) {
            .equal, .in_keyword => return false,
            .minus_minus, .plus_plus, .question => return true,
            else => return expression.infix_of(held) != null,
        }
    }

    fn literal_reached(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.at(.brace_open) or parser.at(.bracket_open));

        const position = parser.significant(parser.position);
        const after = parser.significant(parser.balanced_end(position));

        assert(after > position);

        return reaches(parser.kind_at(after));
    }

    fn assertion_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (!parser.typed()) return false;
        if (parser.ahead(1) == .bang) return true;

        const position = parser.ahead_position(1);
        return parser.word_at(position, "as") or parser.word_at(position, "satisfies");
    }

    fn pattern_element_resume(parser: *Parser, state: *PatternElement) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.before = parser.position;
                state.stage = .patterned;

                return parser.invoke(&parser.pattern_named(.{
                    .allow_rest = state.allow_rest,
                    .allow_this = false,
                    .bound = state.bound,
                    .undefined_leaf = .undefined,
                }));
            },
            .patterned => {
                if (parser.position == state.before) parser.record(.expected_identifier);
                if (!parser.at(.equal)) return .returned;

                parser.events.start_at(state.checkpoint.?, .assignment_pattern);
                parser.bump();
                state.stage = .done;

                return parser.call(&expression_required());
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn object_pattern_member_task(parser: *Parser, bound: bool) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        const kind = parser.current() orelse return null;
        const rest: Procedure = if (bound) .binding_pattern else .pattern;
        if (kind == .dot_dot_dot) return enclosed(.rest_pattern, rest);
        return .{ .object_pattern_member = .{ .bound = bound } };
    }

    fn object_pattern_member_resume(parser: *Parser, state: *ObjectPatternMember) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                const bracketed = parser.at(.bracket_open);

                state.checkpoint = parser.anchor();

                const paired = parser.key_ends_at_colon() or bracketed;

                if (paired) {
                    parser.open(.pair_pattern);
                    state.stage = .keyed;

                    return parser.invoke(&parser.property_key_task());
                }

                if (!is_name(parser.current() orelse .error_token)) {
                    parser.record(.expected_identifier);
                } else if (parser.identifier_banned_here(false)) {
                    parser.record(.invalid_identifier);
                } else {}

                parser.wrap(.shorthand_property_identifier_pattern);

                if (!parser.at(.equal)) return .returned;

                parser.events.start_at(state.checkpoint.?, .object_assignment_pattern);
                parser.bump();
                state.stage = .done;

                return parser.call(&expression_required());
            },
            .keyed => {
                parser.expect(.colon, .expected_colon);
                state.stage = .done;

                return parser.call(&.{ .pattern_element = .{
                    .allow_rest = false,
                    .bound = state.bound,
                } });
            },
            .done => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    pub fn property_key_task(parser: *Parser) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        const kind = parser.current() orelse return null;

        switch (kind) {
            .bracket_open => {
                return enclosed_closed(.{
                    .kind = .computed_property_name,
                    .inner = .expression_required,
                    .closer = .bracket_close,
                });
            },
            .string => parser.wrap(.string_node),
            .number => parser.wrap(.number_node),
            .private_identifier => parser.wrap(.private_property_identifier),
            else => if (is_property_name(kind)) {
                parser.wrap(.property_identifier);
            } else {
                parser.record(.expected_identifier);
            },
        }

        return null;
    }

    fn method_definition_resume(parser: *Parser, state: *MethodDefinition) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                if (state.checkpoint == null) state.checkpoint = parser.anchor();

                const start = parser.position;

                state.abstracted = parser.method_definition_modifiers(state.literal);
                state.stage = .keyed;

                const prefix = parser.raw[start..parser.position];

                state.awaits = std.mem.findScalar(Kind, prefix, .async_keyword) != null;
                state.generator = std.mem.findScalar(Kind, prefix, .star) != null;

                if (parser.word_between(.{ .from = start, .to = parser.position }, "declare")) {
                    parser.record(.unexpected_token);
                }

                return parser.invoke(&parser.property_key_task());
            },
            .keyed => {
                _ = parser.eat(.question);
                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                state.stage = .parameters;

                return parser.call(&formal_parameters_of());
            },
            .parameters => {
                state.stage = .annotated;

                return parser.invoke(&parser.return_annotation_task());
            },
            .annotated => return parser.method_body_open(state),
            .done => {
                parser.events.start_at(state.checkpoint.?, .method_definition);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn method_body_open(parser: *Parser, state: *MethodDefinition) Resumed {
        assert(state.stage == .annotated);
        assert(state.checkpoint != null);

        if (!parser.at(.brace_open)) {
            const signature_refused = state.literal or !parser.typed();

            if (signature_refused) parser.record(.unexpected_token);

            const kind: Kind = if (state.abstracted)
                .abstract_method_signature
            else
                .method_signature;

            parser.events.start_at(state.checkpoint.?, kind);
            parser.events.finish();
            parser.terminate();

            return .returned;
        }

        if (state.abstracted) parser.record(.unexpected_token);

        state.stage = .done;

        return parser.call(&.{ .statement_block = .{} });
    }

    fn parameter_resume(parser: *Parser, state: *Parameter) Resumed {
        assert(parser.position <= parser.count());
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .modified;

                return parser.call(&.{ .parameter_modifiers = .{} });
            },
            .modified => {
                state.stage = .patterned;

                if (!parser.binding_ahead()) parser.record(.expected_identifier);

                return parser.invoke(&parser.parameter_pattern_task());
            },
            .patterned => {
                state.optional = parser.at(.question);

                if (state.optional) parser.bump();

                state.stage = .annotated;

                return parser.invoke(&parser.type_annotation_task());
            },
            .annotated => {
                state.stage = .done;
                state.defaulted = parser.eat(.equal);

                if (state.defaulted) return parser.call(&expression_required());
                return .called;
            },
            .done => {
                if (!parser.typed()) {
                    if (!state.defaulted) return .returned;

                    parser.events.start_at(state.checkpoint.?, .assignment_pattern);
                    parser.events.finish();

                    return .returned;
                }

                const kind: Kind = if (state.optional)
                    .optional_parameter
                else
                    .required_parameter;

                parser.events.start_at(state.checkpoint.?, kind);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn parameter_modifiers_resume(parser: *Parser, state: *ParameterModifiers) Resumed {
        assert(parser.position <= parser.count());
        assert(state.start == position_none or state.start <= parser.position);

        for (parser.position..parser.count() + 1) |_| {
            if (parser.at(.at)) {
                state.start = position_none;

                return parser.call(&enclosed(.decorator, .expression_decorator));
            }

            if (!parser.typed()) break;

            if (state.start == position_none) state.start = parser.position;

            if (parser.accessibility_here()) {
                parser.wrap(.accessibility_modifier);

                continue;
            }

            if (parser.word("override")) {
                if (!parser.opens_a_type()) {
                    parser.wrap(.override_modifier);

                    continue;
                }
            }

            if (!parser.word("readonly")) break;
            if (parser.opens_a_type()) break;

            parser.bump();
        }

        if (state.start != position_none) {
            if (parser.modifiers_repeated(state.start)) parser.record(.invalid_modifier);
        }

        return .returned;
    }

    fn expression_resume(parser: *Parser, state: *Expression) Resumed {
        assert(parser.frame_count <= expression.depth_max);
        if (state.stage != .start) assert(parser.frame_count > state.frames_base);

        stage: switch (state.stage) {
            .start => {
                if (!parser.expression_start(state)) return .returned;

                continue :stage .machine;
            },
            .machine => {
                if (state.iteration == loop_step_max) continue :stage .finished;

                state.iteration += 1;
                state.before = parser.progress();
                state.stage = .stepped;

                const advance = if (state.operand)
                    parser.operand_step_of(state)
                else
                    parser.operator_step_of(state);

                if (parse_trial.failed(parser)) return .called;
                if (parser.advance_apply(state, &advance)) |resumed| return resumed;

                continue :stage .stepped;
            },
            .stepped => {
                if (state.pending == .arrow_block) {
                    if (!parser.arrow_settled(state)) return .called;
                }

                parser.pending_apply(state);

                if (parser.returned != .done) {
                    state.operand = parser.returned == .operand;

                    continue :stage .checked;
                }

                if (!state.operand) continue :stage .finished;

                state.stage = .fallback;

                const advance = parser.operator_step_of(state);
                if (parse_trial.failed(parser)) return .called;
                if (parser.advance_apply(state, &advance)) |resumed| return resumed;

                continue :stage .fallback;
            },
            .fallback => {
                parser.pending_apply(state);

                if (parser.returned == .done) continue :stage .finished;

                state.operand = parser.returned == .operand;

                continue :stage .checked;
            },
            .checked => {
                if (parser.progressed(state.before)) continue :stage .machine;

                continue :stage .finished;
            },
            .finished => {
                return parser.expression_finish(state);
            },
        }
    }

    fn expression_finish(parser: *Parser, state: *Expression) Resumed {
        assert(parser.frame_count > state.frames_base);
        assert(parser.frame_count <= expression.depth_max);

        if (!parser.arrows_settled(state)) return .called;

        parser.expression_close(state);
        parser.required_check(state);

        return .returned;
    }

    fn arrow_settled(parser: *Parser, state: *const Expression) bool {
        assert(parser.frame_count > state.frames_base);
        assert(!parse_trial.failed(parser));

        const frame = parse_trial.extended_by(parser, state) orelse return true;
        if (frame + 1 != parser.frame_count) return true;
        return parser.arrow_colon_follows();
    }

    fn arrows_settled(parser: *Parser, state: *const Expression) bool {
        assert(parser.frame_count > state.frames_base);
        assert(!parse_trial.failed(parser));

        for (0..parse_trial.trial_count_max) |_| {
            if (parse_trial.extended_by(parser, state) == null) return true;
            if (!parser.arrow_colon_follows()) return false;
        }

        return true;
    }

    fn arrow_bodies_settled(parser: *Parser, state: *const Expression) bool {
        assert(parser.frame_count > state.frames_base);
        assert(!parse_trial.failed(parser));

        for (0..parse_trial.trial_count_max) |_| {
            const frame = parse_trial.extended_by(parser, state) orelse return true;
            const range: FrameRange = .{ .base = state.frames_base, .top = frame };
            if (!parser.arrow_body_ended(range)) return true;
            if (!parser.arrow_colon_follows()) return false;
        }

        return true;
    }

    fn arrow_body_ended(parser: *Parser, range: FrameRange) bool {
        assert(range.top > range.base);
        assert(parser.frame_count > range.base);

        const kind = parser.current() orelse return true;

        if (kind == .colon) {
            const target = parser.ternary_pending(range.base) orelse return true;
            return target < range.top;
        }

        const group = parser.innermost_group(range.base);
        if (group >= range.top) return false;
        if (kind == .comma) return true;
        if (!parser.frames[group].is_bracketed()) return false;
        return kind == parser.frames[group].closer;
    }

    fn arrow_colon_follows(parser: *Parser) bool {
        assert(parser.trial_count > 0);
        assert(!parse_trial.failed(parser));

        if (!parser.at(.colon)) {
            parse_trial.fail(parser);

            return false;
        }

        parse_trial.commit(parser);

        return true;
    }

    fn expression_start(parser: *Parser, state: *Expression) bool {
        assert(state.stage == .start);
        assert(parser.frame_count <= expression.depth_max);

        if (state.required) state.significant_before = parser.significant(parser.position);
        if (parser.expression_open(state)) return true;

        parser.required_check(state);

        return false;
    }

    fn advance_apply(parser: *Parser, state: *Expression, advance: *const Advance) ?Resumed {
        assert(state.pending == .none);
        assert(parser.frame_count > state.frames_base);
        if (advance.* == .call) assert(advance.call.task != .statements);

        switch (advance.*) {
            .step => |step| {
                parser.returned = step;

                return null;
            },
            .call => |*held| {
                state.pending = held.pending;

                return parser.call(&held.task);
            },
        }
    }

    fn pending_apply(parser: *Parser, state: *Expression) void {
        assert(state.stage == .stepped or state.stage == .fallback);
        assert(parser.frame_count > state.frames_base);

        switch (state.pending) {
            .arrow_block => |checkpoint| {
                parser.push_value(checkpoint);
                parser.reduce_top();
                parser.returned = .operator;
                parser.sealed = parser.significant(parser.position);
            },
            .jsx => |checkpoint| {
                parser.push_value(checkpoint);
                parser.returned = .operator;

                if (parser.typed()) parser.postfixed = parser.significant(parser.position);
            },
            .none => {},
            .step => |step| parser.returned = step,
            .value => |checkpoint| {
                parser.push_value(checkpoint);
                parser.returned = .operator;
            },
        }

        state.pending = .none;
    }

    fn expression_open(parser: *Parser, state: *Expression) bool {
        assert(state.stage == .start);
        assert(parser.frame_count <= expression.depth_max);

        state.frames_base = parser.frame_count;
        state.values_base = parser.value_count;

        const checkpoint = parser.anchor();
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.content = checkpoint;
        frame.element = checkpoint;
        frame.element_values = parser.value_count;
        frame.spreads = state.spread;
        frame.stage = @intFromBool(state.sequence);
        frame.values = parser.value_count;
        frame.variant = .top;

        if (!parser.push_frame(frame)) return false;

        assert(parser.frame_count == state.frames_base + 1);

        return true;
    }

    fn expression_close(parser: *Parser, state: *const Expression) void {
        assert(parser.frame_count > state.frames_base);
        assert(parser.frame_count <= expression.depth_max);

        parser.reduce_above(state.frames_base + 1);

        const top = parser.frames[state.frames_base];

        assert(top.variant == .top);

        parser.frame_count = state.frames_base;

        if (top.elements > 0) {
            if (parser.value_count == top.element_values) parser.record(.expected_expression);

            parser.wrap_at(top.checkpoint.?, .sequence_expression);
        }

        parser.value_count = state.values_base;
    }

    fn required_check(parser: *Parser, state: *const Expression) void {
        assert(parser.frame_count == state.frames_base);
        assert(parser.position <= parser.count());

        if (!state.required) return;

        if (parser.significant(parser.position) == state.significant_before) {
            parser.record(.expected_expression);
        }
    }

    fn operand_step_of(parser: *Parser, state: *const Expression) Advance {
        assert(state.frames_base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        parser.skip_trivia();

        const kind = parser.current() orelse return .{ .step = .done };
        const top = parser.frames[parser.frame_count - 1];

        if (parser.arrow_attempt(state, kind)) |advance| return advance;

        if (top.variant == .arrow) {
            if (kind == .brace_open) {
                const checkpoint = parser.anchor();
                const pending: Pending = .{ .arrow_block = checkpoint };

                return .{ .call = .{ .task = .{ .statement_block = .{} }, .pending = pending } };
            }
        }

        const group = parser.innermost_group(state.frames_base);
        const frame = parser.frames[group];
        if (frame.variant == .template) return .{ .step = parser.template_piece(group, kind) };

        if (frame.variant == .object) {
            if (parser.frame_count == group + 1) {
                if (parser.value_count == frame.element_values) return parser.object_member(kind);
            }
        }

        const at_base = group == state.frames_base;

        return parser.operand_of(kind, .{
            .decorated_top = state.decorated and at_base,
            .heritage_top = state.heritage and at_base,
        });
    }

    fn operand_of(parser: *Parser, kind: Kind, options: OperandTop) Advance {
        assert(kind.is_token());
        assert(parser.current() == kind);

        switch (kind) {
            .slash, .slash_equal => {
                parser.slash_misread(true);

                parser.record_malformed(
                    .unexpected_token,
                    .unterminated_regex,
                    parser.significant(parser.position),
                );
            },
            else => {},
        }

        if (parser.constructs_refused(kind)) parser.record(.unexpected_token);

        if (parser.operand_angle(kind, options.heritage_top)) |advance| return advance;

        const restricted_top = options.heritage_top or options.decorated_top;

        if (kind == .dot_dot_dot) {
            const bad_spread = !parser.spread_allowed() or restricted_top;
            if (bad_spread) parser.record(.unexpected_token);

            return parser.unary(.spread_element, expression.power_spread);
        }

        if (is_prefix(kind)) {
            if (restricted_top) parser.record(.unexpected_token);

            return parser.unary(.unary_expression, expression.power_unary);
        }

        switch (kind) {
            .minus_minus, .plus_plus => {
                if (restricted_top) parser.record(.unexpected_token);

                return parser.unary(.update_expression, expression.power_unary);
            },
            .await_keyword => return parser.await_operand(options),
            .yield_keyword => return parser.yield_keyword_operand(options),
            .new_keyword => return .{ .step = parser.new_operand() },
            .import_keyword => return .{ .step = parser.import_operand() },
            .function_keyword => return parser.valued(&.{ .function_expression = .{} }),
            .async_keyword => {
                if (parser.ahead(1) == .function_keyword) {
                    if (!parser.starts_line(parser.ahead_position(1))) {
                        return parser.valued(&.{ .function_expression = .{} });
                    }
                }
            },
            .class_keyword => return parser.valued(&.{ .class = .{ .kind = .class } }),
            .at => return parser.valued(&.{ .decorated = .{ .expression = true } }),
            else => {},
        }

        return parser.operand_group(kind, options.heritage_top);
    }

    fn arrow_attempt(parser: *Parser, state: *const Expression, kind: Kind) ?Advance {
        assert(kind.is_token());
        assert(parser.frame_count > state.frames_base);

        if (!parser.typed()) return null;
        if (!parser.arrow_possible(kind)) return null;
        if (!parser.assignment_operand()) return null;

        const top = &parser.frames[parser.frame_count - 1];
        const keyed = top.variant == .object and parser.value_count == top.element_values;
        if (keyed) return null;

        const restricted = state.decorated or state.heritage;

        if (restricted) {
            if (parser.innermost_group(state.frames_base) == state.frames_base) return null;
        }

        const position = parser.significant(parser.position);
        if (!parse_trial.attempt_operand(parser, state, position)) return null;

        const task: Task = if (kind == .less)
            .{ .generic_arrow = .{ .tried = true } }
        else
            .{ .arrow_head = .{ .tried = true } };

        return .{ .call = .{ .task = task, .pending = .none } };
    }

    fn arrow_possible(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.current() == kind);

        var head = parser.significant(parser.position);

        if (kind == .async_keyword) {
            head = parser.ahead_position(1);

            if (parser.starts_line(head)) return false;
        }

        const opener = parser.kind_at(head) orelse return false;

        if (opener == .less) {
            if (parser.dialect != .typescript) return false;

            const name = parser.kind_at(parser.significant(head + 1)) orelse return false;
            return is_name(name) or name == .const_keyword;
        }

        if (opener != .paren_open) return false;
        if (lookahead.arrow_start(parser, head) != .possible) return false;

        const after = parser.significant(parser.balanced_end(head));

        return switch (parser.kind_at(after) orelse .error_token) {
            .arrow, .brace_open, .colon => true,
            else => false,
        };
    }

    fn await_operand(parser: *Parser, options: OperandTop) Advance {
        assert(parser.at(.await_keyword));
        assert(parser.frame_count > 0);

        const context = context_here(parser);

        if (context.awaits) {
            const restricted_top = options.heritage_top or options.decorated_top;
            if (restricted_top) parser.record(.unexpected_token);

            return parser.unary(.await_expression, expression.power_unary);
        }

        if (context.await_banned) {
            if (parser.typed()) {
                parser.record_kept(.unexpected_token);

                if (parser.awaits_on_line()) {
                    return parser.unary(.await_expression, expression.power_unary);
                }
            } else {
                parser.record(.unexpected_token);
            }

            return .{ .step = parser.leaf_operand(.identifier_node) };
        }

        const awaits_operand = !options.heritage_top and !options.decorated_top and
            parser.awaits_on_line();

        if (awaits_operand) return parser.unary(.await_expression, expression.power_unary);

        const await_arrow = !options.heritage_top and parser.ahead(1) == .arrow;
        if (await_arrow) return parser.operand_group(.await_keyword, false);
        return .{ .step = parser.leaf_operand(.identifier_node) };
    }

    fn awaits_on_line(parser: *Parser) bool {
        assert(parser.at(.await_keyword));
        assert(parser.frame_count > 0);

        if (!parser.typed()) return false;

        const top = &parser.frames[parser.frame_count - 1];

        const constructed = top.variant == .unary and
            top.kind == .new_expression and
            parser.value_count == top.values;

        if (constructed) return false;

        const position = parser.ahead_position(1);
        const kind = parser.kind_at(position) orelse return false;
        if (parser.starts_line(position)) return false;
        return is_property_name(kind) or kind == .number or kind == .string;
    }

    fn yield_keyword_operand(parser: *Parser, options: OperandTop) Advance {
        assert(parser.at(.yield_keyword));
        assert(parser.frame_count > 0);

        const context = context_here(parser);

        if (context.yields) {
            const restricted_top = options.heritage_top or options.decorated_top;
            if (restricted_top) parser.record(.unexpected_token);

            return .{ .step = parser.yield_operand() };
        }

        if (context.yield_banned) {
            parser.record(.unexpected_token);

            return .{ .step = parser.leaf_operand(.identifier_node) };
        }

        const yield_arrow = !options.heritage_top and parser.ahead(1) == .arrow;
        if (yield_arrow) return parser.operand_group(.yield_keyword, false);
        return .{ .step = parser.leaf_operand(.identifier_node) };
    }

    fn operand_angle(parser: *Parser, kind: Kind, heritage_top: bool) ?Advance {
        assert(kind.is_token());
        assert(parser.current() == kind);

        if (kind == .less) {
            const position = parser.significant(parser.position);

            const generic_arrow = !heritage_top and
                parser.dialect.is_tsx() and
                lookahead.generic_head_at(parser, position);

            if (generic_arrow) {
                if (!parser.assignment_operand()) parser.record(.unexpected_token);

                return .{ .call = .{ .task = .{ .generic_arrow = .{} }, .pending = .none } };
            }

            if (parser.dialect.is_tsx()) {
                if (parser.opens_a_name(1)) parser.jsx_missed_at(position);
            }

            if (parser.dialect == .typescript) {
                if (heritage_top) parser.record(.unexpected_token);

                return parser.type_assertion();
            }
        }

        if (kind != .jsx_tag_start) return null;

        const typed_heritage = heritage_top and parser.typed();

        if (typed_heritage) parser.record(.unexpected_token);

        const checkpoint = parser.anchor();
        return .{ .call = .{ .task = .{ .jsx = .{} }, .pending = .{ .jsx = checkpoint } } };
    }

    fn operand_group(parser: *Parser, kind: Kind, heritage_top: bool) Advance {
        assert(kind.is_token());
        assert(parser.current() == kind);

        const arrow = !heritage_top and parser.opens_an_arrow(kind);

        if (arrow) {
            if (!parser.assignment_operand()) parser.record(.unexpected_token);

            return .{ .call = .{ .task = .{ .arrow_head = .{} }, .pending = .none } };
        }

        switch (kind) {
            .paren_open => {
                const checkpoint = parser.anchor();
                return .{ .step = parser.open_group(.paren, checkpoint) };
            },
            .bracket_open => return parser.operand_pattern(.array),
            .brace_open => return parser.operand_pattern(.object),
            .template_start => return .{ .step = parser.open_template(.{ .tag = null }) },
            .private_identifier => {
                if (parser.ahead(1) != .in_keyword) parser.record(.unexpected_token);

                return .{ .step = parser.leaf_operand(.private_property_identifier) };
            },
            .super_keyword => return .{ .step = parser.super_operand() },
            else => {},
        }

        if (is_literal(kind)) {
            return .{ .step = parser.leaf_operand(expression.literal_kind(kind)) };
        }

        if (is_name(kind)) return .{ .step = parser.identifier_operand() };
        return .{ .step = .done };
    }

    fn super_operand(parser: *Parser) Step {
        assert(parser.at(.super_keyword));
        assert(parser.frame_count > 0);

        const top = &parser.frames[parser.frame_count - 1];

        const constructing = top.variant == .unary and
            top.kind == .new_expression and
            parser.value_count == top.values;

        const next = parser.ahead(1);

        const valid = next == .dot or
            next == .bracket_open or
            (next == .paren_open and !constructing);

        if (!valid) parser.record(.unexpected_token);

        return parser.leaf_operand(.super);
    }

    fn leaf_operand(parser: *Parser, kind: Kind) Step {
        assert(kind.is_node());
        assert(parser.current() != null);

        const checkpoint = parser.anchor();

        parser.wrap(kind);
        parser.push_value(checkpoint);

        return .operator;
    }

    fn valued(parser: *Parser, task: *const Task) Advance {
        assert(parser.current() != null);
        assert(parser.frame_count > 0);
        assert(task.* == .class or task.* == .decorated or task.* == .function_expression or
            task.* == .method_definition);

        const checkpoint = parser.anchor();
        return .{ .call = .{ .task = task.*, .pending = .{ .value = checkpoint } } };
    }

    fn operand_pattern(parser: *Parser, variant: Variant) Advance {
        assert(variant == .array or variant == .object);
        assert(parser.current() != null);

        if (parser.assigned_ahead(parser.significant(parser.position))) {
            const checkpoint = parser.anchor();
            const task = parser.pattern_task() orelse return .{ .step = .done };

            return .{ .call = .{ .task = task, .pending = .{ .value = checkpoint } } };
        }

        const checkpoint = parser.anchor();
        return .{ .step = parser.open_group(variant, checkpoint) };
    }

    fn type_assertion(parser: *Parser) Advance {
        assert(parser.at(.less));
        assert(parser.frame_count > 0);

        var frame: Frame = .empty;

        frame.checkpoint = parser.anchor();
        frame.kind = .type_assertion;
        frame.power = expression.power_unary;
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .{ .step = .done };

        const task = parser.type_arguments_task() orelse return .{ .step = .operand };
        return .{ .call = .{ .task = task, .pending = .{ .step = .operand } } };
    }

    fn object_member(parser: *Parser, kind: Kind) Advance {
        assert(kind.is_token());
        assert(parser.current() == kind);

        if (kind == .dot_dot_dot) return parser.unary(.spread_element, expression.power_spread);

        if (parser.method_ahead(true)) {
            return parser.valued(&.{ .method_definition = .{ .literal = true } });
        }

        if (!opens_a_key(kind)) {
            if (kind == .brace_close) return .{ .step = .done };
            if (kind == .comma) return .{ .step = .done };

            parser.record(.unexpected_token);

            return parser.operand_of(kind, .{ .decorated_top = false, .heritage_top = false });
        }

        const checkpoint = parser.anchor();
        const colon = parser.key_ends_at_colon();

        if (!colon) {
            if (is_name(kind)) {
                if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

                parser.wrap(.shorthand_property_identifier);
                parser.push_value(checkpoint);

                return .{ .step = .operator };
            }
        }

        const task: Task = .{ .object_key = .{ .checkpoint = checkpoint } };
        return .{ .call = .{ .task = task, .pending = .none } };
    }

    fn object_key_resume(parser: *Parser, state: *ObjectKey) Resumed {
        assert(parser.frame_count > 0);

        switch (state.stage) {
            .start => {
                state.stage = .keyed;

                return parser.invoke(&parser.property_key_task());
            },
            .keyed => {
                parser.returned = parser.object_pair(state.checkpoint);

                return .returned;
            },
        }
    }

    fn object_pair(parser: *Parser, checkpoint: Checkpoint) Step {
        assert(parser.frame_count > 0);
        assert(checkpoint.index <= parser.events.count());

        if (!parser.at(.colon)) {
            parser.record(.expected_colon);
            parser.push_value(checkpoint);

            return .operator;
        }

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.kind = .pair;
        frame.power = expression.power_barrier;
        frame.values = parser.value_count;
        frame.variant = .pair;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn generic_arrow_resume(parser: *Parser, state: *GenericArrow) Resumed {
        assert(parser.frame_count > 0);
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                state.stage = .parameters;

                return parser.call(&formal_parameters_of());
            },
            .parameters => {
                state.stage = .done;
                state.annotated = parser.at(.colon);

                return parser.invoke(&parser.return_annotation_task());
            },
            .done => {
                if (state.tried) {
                    if (!parser.arrow_head_settled(state.annotated)) return .called;
                }

                if (!parser.at(.arrow)) parser.record_expected(.unexpected_token, .arrow);

                parser.push_value(state.checkpoint.?);
                parser.returned = .operator;
                parser.arrow_awaits = false;
                parser.arrow_definite = !state.tried;
                parser.arrowed = parser.significant(parser.position);

                return .returned;
            },
        }
    }

    fn arrow_head_resume(parser: *Parser, state: *ArrowHead) Resumed {
        assert(parser.frame_count > 0);
        if (state.stage != .start) assert(state.checkpoint != null);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();

                if (parser.at(.async_keyword)) {
                    state.awaits = parser.ahead(1) != .arrow;

                    if (state.awaits) parser.bump();
                }

                if (parser.at(.paren_open)) {
                    const paren = parser.significant(parser.position);
                    state.definite = lookahead.arrow_start(parser, paren) == .definite;
                    assert(!state.tried or !state.definite);
                }

                state.stage = .typed;

                return parser.invoke(&parser.type_parameters_task());
            },
            .typed => {
                state.stage = .done;

                if (!parser.at(.paren_open)) {
                    if (parser.identifier_banned_here(state.awaits)) {
                        parser.record(.invalid_identifier);
                    }

                    parser.wrap(.identifier_node);

                    return .called;
                }

                state.stage = .parameters;

                return parser.call(&formal_parameters_of());
            },
            .parameters => {
                state.stage = .done;
                state.annotated = parser.at(.colon);

                return parser.invoke(&parser.return_annotation_task());
            },
            .done => {
                if (state.tried) {
                    if (!parser.arrow_head_settled(state.annotated)) return .called;
                }

                if (!parser.at(.arrow)) parser.record_expected(.unexpected_token, .arrow);

                parser.push_value(state.checkpoint.?);
                parser.returned = .operator;
                parser.arrow_awaits = state.awaits;
                parser.arrow_definite = state.definite;
                parser.arrowed = parser.significant(parser.position);

                return .returned;
            },
        }
    }

    fn arrow_head_settled(parser: *Parser, annotated: bool) bool {
        assert(parser.trial_count > 0);
        assert(!parse_trial.failed(parser));

        const branched = annotated and parser.in_a_branch();
        const headed = parser.at(.arrow) or (!branched and parser.at(.brace_open));

        if (!headed) {
            parse_trial.fail(parser);

            return false;
        }

        if (branched) {
            parse_trial.extend(parser);
        } else {
            parse_trial.commit(parser);
        }

        return true;
    }

    fn type_operation_resume(parser: *Parser, state: *TypeOperation) Resumed {
        assert(state.kind == .as_expression or state.kind == .satisfies_expression);

        switch (state.stage) {
            .start => {
                state.stage = .done;

                if (parser.at(.const_keyword)) {
                    if (!parser.type_continues_at(parser.ahead_position(1))) {
                        parser.bump();

                        return .called;
                    }
                }

                return parser.call(&.{ .type_expression = .{} });
            },
            .done => {
                parser.wrap_at(state.checkpoint, state.kind);
                parser.reduced = parser.value_count - 1;
                parser.postfixed = parser.significant(parser.position);
                parser.returned = .operator;

                return .returned;
            },
        }
    }

    fn type_argument_trailer_resume(parser: *Parser, state: *TypeArgumentTrailer) Resumed {
        assert(parser.frame_count > 0);

        switch (state.stage) {
            .start => {
                state.stage = .done;
                state.type_arguments_start = parser.significant(parser.position);

                return parser.invoke(&parser.type_arguments_task());
            },
            .done => {
                if (!parser.type_arguments_settled(state)) return .called;

                parser.returned = .operator;

                const kind = parser.current() orelse .error_token;
                if (kind == .paren_open) return .returned;
                if (kind == .template_start) return .returned;

                const top = &parser.frames[parser.frame_count - 1];
                const constructing = top.variant == .unary and top.kind == .new_expression;

                const optional_call = kind == .question_dot and switch (parser.ahead(1) orelse
                    .error_token) {
                    .bracket_open, .less, .paren_open => true,
                    else => false,
                };

                const chained = kind == .question_dot and !optional_call and !constructing;
                const member_follows = kind == .dot or chained;

                if (member_follows) {
                    parser.record_at(
                        .invalid_instantiation_property_access,
                        state.type_arguments_start,
                    );
                }

                if (constructing) return .returned;

                assert(parser.value_count > 0);

                parser.value_count -= 1;

                parser.wrap_at(state.checkpoint, .instantiation_expression);
                parser.push_value(state.checkpoint);

                return .returned;
            },
        }
    }

    fn type_arguments_settled(parser: *Parser, state: *const TypeArgumentTrailer) bool {
        assert(parser.trial_count > 0);
        assert(!parse_trial.failed(parser));

        const next = parser.significant(parser.position);
        const kind = parser.kind_at(next) orelse .error_token;

        const follows = if (state.heritage)
            kind == .paren_open or kind == .template_start or parser.optional_call_at(next)
        else
            parser.can_follow_call_arguments(next);

        if (!follows) {
            parse_trial.fail(parser);

            return false;
        }

        parse_trial.commit(parser);

        if (state.optional) {
            if (kind != .paren_open) parser.record_expected(.unexpected_token, .paren_open);
        }

        return true;
    }

    fn optional_call_at(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.position <= parser.count());

        if (parser.kind_at(position) != .question_dot) return false;

        return switch (parser.kind_at(parser.significant(position + 1)) orelse .error_token) {
            .bracket_open, .less, .paren_open => true,
            else => false,
        };
    }

    fn type_arguments_attempt(
        parser: *Parser,
        state: *const Expression,
        optional: bool,
    ) ?Advance {
        assert(parser.at(.less) or parser.at(.question_dot));
        assert(optional == parser.at(.question_dot));

        if (!parser.operand_held()) return null;
        if (parser.object_trailed()) parser.record(.unexpected_token);

        const position = parser.significant(parser.position);
        if (!parse_trial.attempt_operand(parser, state, position)) return null;

        if (optional) parser.bump();

        const based = parser.innermost_group(state.frames_base) == state.frames_base;

        const task: Task = .{ .type_argument_trailer = .{
            .checkpoint = parser.values[parser.value_count - 1],
            .heritage = based and state.heritage,
            .optional = optional,
        } };

        return .{ .call = .{ .task = task, .pending = .none } };
    }

    fn operator_step_of(parser: *Parser, state: *const Expression) Advance {
        assert(parser.frame_count > state.frames_base);
        assert(parser.frame_count <= expression.depth_max);

        parser.skip_trivia();

        if (!parser.arrow_bodies_settled(state)) return .{ .step = .done };

        if (state.decorated) {
            if (parser.decorator_ended(state.frames_base)) return .{ .step = .done };
        }

        if (state.heritage) {
            if (parser.heritage_ended(state.frames_base)) return .{ .step = .done };
        }

        if (state.iterated) {
            if (parser.iteration_ended(state.frames_base)) return .{ .step = .done };
        }

        return parser.operator_step(state);
    }

    fn iteration_ended(parser: *Parser, base: u32) bool {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        parser.skip_trivia();

        if (parser.innermost_group(base) != base) return false;
        if (parser.in_a_branch_above(base)) return false;
        return parser.at(.in_keyword);
    }

    fn in_a_branch_above(parser: *const Parser, base: u32) bool {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        var index = parser.frame_count;

        while (index > base) {
            index -= 1;

            const frame = parser.frames[index];
            const in_ternary_true = frame.variant == .ternary and frame.stage == 0;
            if (in_ternary_true) return true;
            if (frame.is_group()) break;
        }

        return false;
    }

    fn heritage_ended(parser: *Parser, base: u32) bool {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        parser.skip_trivia();

        if (parser.innermost_group(base) != base) return false;

        const kind = parser.current() orelse return false;

        return switch (kind) {
            .bracket_open, .dot, .paren_open, .question_dot, .template_start => false,
            .bang => !parser.typed(),
            .less => !parser.typed() or
                parse_trial.refused(parser, parser.significant(parser.position)),
            else => true,
        };
    }

    fn decorator_ended(parser: *Parser, base: u32) bool {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        parser.skip_trivia();

        if (parser.innermost_group(base) != base) return false;

        const kind = parser.current() orelse return false;

        return switch (kind) {
            .dot, .paren_open, .question_dot, .template_start => false,
            .bang => !parser.typed(),
            .less => !parser.typed() or
                parse_trial.refused(parser, parser.significant(parser.position)),
            else => true,
        };
    }

    fn operator_step(parser: *Parser, state: *const Expression) Advance {
        const base = state.frames_base;

        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        parser.skip_trivia();

        const kind = parser.current() orelse return .{ .step = .done };
        const group = parser.innermost_group(base);
        const frame = parser.frames[group];
        if (frame.variant == .template) return .{ .step = parser.template_piece(group, kind) };

        if (frame.is_bracketed()) {
            if (kind == frame.closer) {
                parser.close_group(group);

                return .{ .step = .operator };
            }
        }

        if (parser.sealed == parser.significant(parser.position)) {
            switch (kind) {
                .colon, .comma => {},
                else => return .{ .step = .done },
            }
        }

        if (parser.postfixed == parser.significant(parser.position)) {
            switch (kind) {
                .bracket_open, .dot, .minus_minus, .paren_open => return .{ .step = .done },
                .plus_plus, .question_dot, .template_start => return .{ .step = .done },
                else => {},
            }
        }

        switch (kind) {
            .comma => return .{ .step = parser.comma(group) },
            .dot, .question_dot => return parser.member_trailer(state, kind),
            .paren_open => return .{ .step = parser.call_trailer() },
            .bracket_open => return .{ .step = parser.subscript_trailer() },
            .template_start => return .{ .step = parser.tagged_template() },
            .minus_minus, .plus_plus => return .{ .step = parser.postfix_update() },
            else => {},
        }

        if (parser.typed_operator(state, kind)) |advance| return advance;
        return .{ .step = parser.operator_plain(kind, base) };
    }

    fn operator_plain(parser: *Parser, kind: Kind, base: u32) Step {
        assert(kind.is_token());
        assert(base < parser.frame_count);

        switch (kind) {
            .question => return parser.ternary(),
            .colon => return parser.ternary_else(base),
            .arrow => return parser.arrow_body(),
            .regex => {
                parser.slash_misread(false);

                return .done;
            },
            .greater, .less => {
                if (parser.joined(parser.significant(parser.position))) return parser.shift();
            },
            else => {},
        }

        const binding = expression.infix_of(kind) orelse return .done;
        return parser.binary(binding);
    }

    fn typed_operator(parser: *Parser, state: *const Expression, kind: Kind) ?Advance {
        assert(kind.is_token());
        assert(parser.frame_count > 0);

        if (!parser.typed()) return null;

        const after_postfix = parser.postfixed == parser.significant(parser.position);

        if (kind == .bang) {
            if (after_postfix) return .{ .step = .done };
            return .{ .step = parser.non_null() };
        }

        const operation = parser.word("as") or parser.word("satisfies");

        if (operation) {
            if (parser.breaks_line()) return .{ .step = .done };
            return parser.type_operation();
        }

        const call_less = kind == .less and !after_postfix;

        if (call_less) {
            if (parser.type_arguments_attempt(state, false)) |advance| return advance;
        }

        const shifts = kind == .less_less and !after_postfix and parser.operand_held();

        if (shifts) {
            if (parser.type_arguments_joined(parser.ahead_position(1))) parser.shift_misread();
        }

        return null;
    }

    fn type_operation(parser: *Parser) Advance {
        assert(parser.word("as") or parser.word("satisfies"));
        assert(parser.frame_count > 0);

        parser.reduce_for(expression.power_relational_left);

        if (!parser.operand_held()) return .{ .step = .done };

        if (parser.object_trailed()) parser.record(.unexpected_token);

        const satisfies = parser.word("satisfies");
        const checkpoint = parser.values[parser.value_count - 1];
        const kind: Kind = if (satisfies) .satisfies_expression else .as_expression;

        parser.bump();

        const task: Task = .{ .type_operation = .{ .checkpoint = checkpoint, .kind = kind } };
        return .{ .call = .{ .task = task, .pending = .none } };
    }

    fn unary(parser: *Parser, kind: Kind, power: u8) Advance {
        assert(kind.is_node());
        assert(power > expression.power_barrier);

        var frame: Frame = .empty;

        frame.checkpoint = parser.anchor();
        frame.kind = kind;
        frame.power = power;
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .{ .step = .done };

        parser.bump();

        return .{ .step = .operand };
    }

    fn binary(parser: *Parser, binding: expression.Binding) Step {
        assert(binding.kind.is_node());
        assert(binding.left > expression.power_barrier);

        parser.reduce_for(binding.left);

        if (!parser.operand_held()) {
            parser.record(.expected_expression);
            parser.bump();

            return .operand;
        }

        if (!parser.binary_placed(binding.kind)) {
            const lined = parser.typed() or
                parser.frames[parser.frame_count - 1].variant == .object;

            if (lined) {
                parser.record(.unexpected_token);
            } else {
                const start = parser.checkpoint_token_start(parser.values[parser.value_count - 1]);

                parser.record_at(.invalid_assignment_target, start);
            }
        }

        const values = parser.value_count - 1;
        var frame: Frame = .empty;

        frame.checkpoint = parser.values[values];
        frame.kind = binding.kind;
        frame.power = binding.right;
        frame.values = values;
        frame.variant = .binary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn assignment_operand(parser: *const Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        const top = &parser.frames[parser.frame_count - 1];

        return switch (top.variant) {
            .argument, .array, .object, .paren, .subscript, .substitution, .template, .top => true,
            .arrow, .pair, .ternary => true,
            .binary => switch (top.kind) {
                .assignment_expression, .augmented_assignment_expression => true,
                else => false,
            },
            .unary => switch (top.kind) {
                .spread_element, .yield_expression => true,
                else => false,
            },
        };
    }

    fn binding_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const kind = parser.current() orelse return false;
        if (is_name(kind)) return true;
        if (kind == .this_keyword) return parser.typed();

        return switch (kind) {
            .brace_open, .bracket_open, .dot_dot_dot => true,
            else => false,
        };
    }

    fn spread_allowed(parser: *const Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        const top = &parser.frames[parser.frame_count - 1];

        switch (top.variant) {
            .argument => if (top.stage == 2) return false,
            .array, .object => {},
            .top => if (!top.spreads) return false,
            else => return false,
        }

        return parser.value_count == top.element_values;
    }

    fn constructs_refused(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.frame_count > 0);

        const top = &parser.frames[parser.frame_count - 1];
        if (top.variant != .unary) return false;
        if (top.kind != .new_expression) return false;
        if (parser.value_count != top.values) return false;
        if (is_prefix(kind)) return true;

        return switch (kind) {
            .await_keyword => blk: {
                const context = context_here(parser);
                break :blk context.awaits or context.await_banned;
            },
            .dot_dot_dot, .minus_minus, .plus_plus => true,
            .jsx_tag_start => parser.typed(),
            .yield_keyword => blk: {
                const context = context_here(parser);
                break :blk context.yields or context.yield_banned;
            },
            else => false,
        };
    }

    fn object_trailed(parser: *const Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        return parser.frames[parser.frame_count - 1].variant == .object;
    }

    fn super_before(parser: *Parser) bool {
        assert(parser.position > 0);
        assert(parser.position <= parser.count());

        var scan = parser.position;

        while (scan > 0) {
            scan -= 1;

            if (is_layout(parser.raw[scan])) continue;
            return parser.raw[scan] == .super_keyword;
        }

        return false;
    }

    fn binary_placed(parser: *const Parser, kind: Kind) bool {
        assert(kind.is_node());
        assert(parser.frame_count > 0);

        const assigning = kind == .assignment_expression or
            kind == .augmented_assignment_expression;

        const top = &parser.frames[parser.frame_count - 1];

        if (top.variant == .object) {
            if (kind != .assignment_expression) return false;
        }

        if (!assigning) return true;
        if (parser.value_count == 0) return true;
        return parser.reduced != parser.value_count - 1;
    }

    fn operand_held(parser: *const Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        const top = &parser.frames[parser.frame_count - 1];
        if (top.is_group()) return parser.value_count > top.element_values;
        return parser.value_count >= top.values + @max(owed_of(top), 1);
    }

    fn open_group(parser: *Parser, variant: Variant, checkpoint: Checkpoint) Step {
        assert(variant != .top);

        const opener = parser.current() orelse .paren_open;
        const bracket = parser.anchor();

        parser.bump();

        const content = parser.anchor();
        var frame: Frame = .empty;

        frame.bracket = bracket;
        frame.checkpoint = checkpoint;
        frame.closer = expression.closer_of(opener);

        if (opener == .substitution_start) frame.closer = .brace_close;

        frame.content = content;
        frame.element = content;
        frame.element_values = parser.value_count;
        frame.kind = variant.group_kind();
        frame.values = parser.value_count;
        frame.variant = variant;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn close_group(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].is_bracketed());

        parser.reduce_above(group + 1);

        const frame = parser.frames[group];

        if (frame.variant == .paren) {
            if (parser.value_count == frame.values) parser.record(.expected_expression);
        }

        const holds = frame.variant == .substitution or frame.variant == .subscript;

        if (holds) {
            if (parser.value_count == frame.element_values) parser.record(.expected_expression);
        }

        const import_call = frame.variant == .argument and frame.stage == 2;

        if (import_call) {
            const argument_count = frame.elements +
                @intFromBool(parser.value_count > frame.element_values);

            switch (argument_count) {
                1, 2 => {},
                else => parser.record(.invalid_import),
            }
        }

        parser.frame_count = group;

        if (frame.variant == .argument) {
            parser.events.start_at(frame.checkpoint.?, frame.kind);
            parser.events.start_at(frame.bracket.?, .arguments);
            parser.bump();
            parser.events.finish();
        } else {
            const sequenced = frame.variant == .paren or frame.variant == .substitution;

            if (sequenced) {
                if (frame.elements > 0) parser.wrap_at(frame.content.?, .sequence_expression);
            }

            parser.events.start_at(frame.checkpoint.?, frame.kind);
            parser.bump();
        }

        parser.events.finish();
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn comma(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.at(.comma));

        const frame = parser.frames[group];

        if (frame.variant == .top) {
            if (frame.stage == 0) return .done;
        }

        parser.reduce_above(group + 1);

        if (frame.variant != .array) {
            if (parser.value_count == frame.element_values) parser.record(.expected_expression);
        }

        parser.bump();

        const held = &parser.frames[group];

        held.elements += 1;
        held.element = parser.anchor();
        parser.value_count = held.values;
        held.element_values = parser.value_count;

        return .operand;
    }

    fn member_trailer(parser: *Parser, state: *const Expression, kind: Kind) Advance {
        assert(kind == .dot or kind == .question_dot);
        assert(parser.frame_count > 0);

        if (!parser.operand_held()) return .{ .step = .done };

        if (parser.object_trailed()) parser.record(.unexpected_token);

        if (kind == .question_dot) {
            if (parser.super_before()) parser.record(.invalid_optional_chain);

            const top = &parser.frames[parser.frame_count - 1];
            const constructing = top.variant == .unary and top.kind == .new_expression;
            if (constructing) parser.record(.invalid_optional_chain);

            if (parser.member_optional(state)) |advance| return advance;
        }

        const checkpoint = parser.values[parser.value_count - 1];

        parser.reduced = position_none;

        parser.events.start_at(checkpoint, .member_expression);

        if (kind == .question_dot) {
            parser.open(.optional_chain);
            parser.bump();
            parser.events.finish();
        } else {
            parser.bump();
        }

        const held = parser.current() orelse .error_token;

        if (held == .private_identifier) {
            parser.wrap(.private_property_identifier);
        } else {
            if (is_property_name(held)) {
                parser.wrap(.property_identifier);
            } else {
                parser.record(.expected_identifier);
            }
        }

        parser.events.finish();

        return .{ .step = .operator };
    }

    fn member_optional(parser: *Parser, state: *const Expression) ?Advance {
        assert(parser.at(.question_dot));
        assert(parser.value_count > 0);

        const after = parser.ahead(1);

        if (after == .bracket_open) {
            parser.open(.optional_chain);
            parser.bump();
            parser.events.finish();

            return .{ .step = parser.subscript_trailer() };
        }

        if (after == .paren_open) {
            if (parser.typed()) {
                parser.bump();
            } else {
                parser.open(.optional_chain);
                parser.bump();
                parser.events.finish();
            }

            return .{ .step = parser.call_trailer() };
        }

        if (after != .less) return null;
        if (!parser.typed()) return null;
        return parser.type_arguments_attempt(state, true);
    }

    fn call_trailer(parser: *Parser) Step {
        assert(parser.at(.paren_open));
        assert(parser.frame_count > 0);

        if (!parser.operand_held()) return .done;

        if (parser.object_trailed()) parser.record(.unexpected_token);

        const is_import_call = parser.import_call == parser.significant(parser.position);
        const checkpoint = parser.values[parser.value_count - 1];

        parser.value_count -= 1;

        const top = parser.frames[parser.frame_count - 1];

        const constructing = top.variant == .unary and top.kind == .new_expression and
            top.stage == 1 and parser.value_count == top.values;

        if (constructing) {
            parser.frame_count -= 1;

            const step = parser.open_group(.argument, top.checkpoint.?);

            parser.frames[parser.frame_count - 1].kind = .new_expression;

            return step;
        }

        const step = parser.open_group(.argument, checkpoint);

        parser.frames[parser.frame_count - 1].kind = .call_expression;

        if (is_import_call) parser.frames[parser.frame_count - 1].stage = 2;

        return step;
    }

    fn subscript_trailer(parser: *Parser) Step {
        assert(parser.at(.bracket_open));
        assert(parser.frame_count > 0);

        if (!parser.operand_held()) return .done;

        if (parser.object_trailed()) parser.record(.unexpected_token);

        const checkpoint = parser.values[parser.value_count - 1];

        parser.value_count -= 1;

        return parser.open_group(.subscript, checkpoint);
    }

    fn tagged_template(parser: *Parser) Step {
        assert(parser.at(.template_start));
        assert(parser.frame_count > 0);

        if (!parser.operand_held()) return .done;

        if (parser.object_trailed()) parser.record(.unexpected_token);

        const checkpoint = parser.values[parser.value_count - 1];

        parser.value_count -= 1;

        return parser.open_template(.{ .tag = checkpoint });
    }

    fn postfix_update(parser: *Parser) Step {
        assert(parser.at(.minus_minus) or parser.at(.plus_plus));
        assert(parser.frame_count > 0);

        if (!parser.operand_held()) return .done;
        if (parser.breaks_line()) return .done;

        if (parser.object_trailed()) parser.record(.unexpected_token);

        for (0..expression.depth_max) |_| {
            const top = &parser.frames[parser.frame_count - 1];
            if (top.variant != .unary) break;

            if (top.kind == .update_expression) {
                if (parser.typed()) return .done;
            }

            if (top.kind != .new_expression) break;

            parser.reduce_top();
        }

        const checkpoint = parser.values[parser.value_count - 1];

        parser.events.start_at(checkpoint, .update_expression);
        parser.bump();
        parser.events.finish();
        parser.reduced = parser.value_count - 1;
        parser.postfixed = parser.significant(parser.position);

        return .operator;
    }

    fn joined(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        if (position + 1 >= parser.tokens.len) return false;

        const held = parser.tokens[position];
        const next = parser.tokens[position + 1];
        if (held.end() != next.offset) return false;
        return parser.raw[position + 1] == parser.raw[position];
    }

    fn shift(parser: *Parser) Step {
        assert(parser.at(.greater) or parser.at(.less));
        assert(parser.frame_count > 0);

        var previous = parser.significant(parser.position);

        const step = parser.binary(.{
            .kind = .binary_expression,
            .left = expression.power_shift_left,
            .right = expression.power_shift_right,
        });

        if (step == .done) return step;

        for (0..2) |_| {
            if (!parser.joined(previous)) break;

            parser.bump();
            previous += 1;
        }

        return step;
    }

    fn non_null(parser: *Parser) Step {
        assert(parser.at(.bang));
        assert(parser.frame_count > 0);

        if (!parser.operand_held()) return .done;
        if (parser.breaks_line()) return .done;

        if (parser.object_trailed()) parser.record(.unexpected_token);

        const checkpoint = parser.values[parser.value_count - 1];

        parser.reduced = position_none;

        parser.events.start_at(checkpoint, .non_null_expression);
        parser.bump();
        parser.events.finish();

        return .operator;
    }

    fn ternary(parser: *Parser) Step {
        assert(parser.at(.question));
        assert(parser.frame_count > 0);

        parser.reduce_for(expression.power_ternary_left);

        if (!parser.operand_held()) return .done;

        if (parser.object_trailed()) parser.record(.unexpected_token);

        const values = parser.value_count - 1;
        var frame: Frame = .empty;

        frame.checkpoint = parser.values[values];
        frame.kind = .ternary_expression;
        frame.power = expression.power_assign_right;
        frame.values = values;
        frame.variant = .ternary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn ternary_else(parser: *Parser, base: u32) Step {
        assert(base < parser.frame_count);
        assert(parser.at(.colon));

        const index = parser.ternary_pending(base) orelse return .done;

        parser.reduce_above(index + 1);

        if (parser.value_count < parser.frames[index].values + 2) {
            parser.record(.expected_expression);
            parser.push_value(parser.anchor());
        }

        parser.bump();
        parser.frames[index].stage = 1;

        return .operand;
    }

    fn ternary_pending(parser: *const Parser, base: u32) ?u32 {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        var index = parser.frame_count;

        while (index > base) {
            index -= 1;

            const frame = &parser.frames[index];
            const pending = frame.variant == .ternary and frame.stage == 0;
            if (pending) return index;
            if (frame.is_group()) break;
        }

        return null;
    }

    fn arrow_body(parser: *Parser) Step {
        assert(parser.at(.arrow));
        assert(parser.frame_count > 0);

        if (parser.value_count == 0) return .done;

        const headed = parser.arrowed == parser.significant(parser.position);
        const arrow_misplaced = !headed or parser.breaks_line();

        if (arrow_misplaced) parser.record(.unexpected_token);

        const values = parser.value_count - 1;
        var frame: Frame = .empty;

        if (headed) {
            frame.awaits = parser.arrow_awaits;
            frame.stage = @intFromBool(parser.arrow_definite);
        }

        frame.checkpoint = parser.values[values];
        frame.kind = .arrow_function;
        frame.power = expression.power_arrow;
        frame.values = values;
        frame.variant = .arrow;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn identifier_operand(parser: *Parser) Step {
        assert(parser.current() != null);
        assert(parser.frame_count > 0);

        if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

        return parser.leaf_operand(.identifier_node);
    }

    fn starts_expression(parser: *Parser, steps_ahead: u32) bool {
        assert(steps_ahead <= 2);
        assert(parser.position <= parser.count());

        const kind = parser.ahead(steps_ahead) orelse return false;
        return opens_an_expression(kind);
    }

    fn yield_operand(parser: *Parser) Step {
        assert(parser.at(.yield_keyword));
        assert(parser.frame_count > 0);

        if (!parser.assignment_operand()) parser.record(.unexpected_token);

        const checkpoint = parser.anchor();
        const line_break = parser.starts_line(parser.ahead_position(1));
        const star = !line_break and parser.ahead(1) == .star;
        const bare = !star and (line_break or !parser.starts_expression(1));

        if (bare) {
            parser.open(.yield_expression);
            parser.bump();
            parser.events.finish();
            parser.push_value(checkpoint);
            parser.sealed = parser.significant(parser.position);

            return .operator;
        }

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.kind = .yield_expression;
        frame.power = expression.power_yield;
        frame.stage = @intFromBool(star);
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        if (star) parser.bump();

        return .operand;
    }

    fn new_operand(parser: *Parser) Step {
        assert(parser.at(.new_keyword));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();
        if (parser.ahead(1) == .dot) return parser.meta_property(checkpoint);

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.kind = .new_expression;
        frame.power = expression.power_unary;
        frame.stage = 1;
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn import_operand(parser: *Parser) Step {
        assert(parser.at(.import_keyword));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();
        if (parser.ahead(1) == .dot) return parser.meta_property(checkpoint);

        parser.wrap(.import_node);
        parser.push_value(checkpoint);

        return .operator;
    }

    fn meta_property(parser: *Parser, checkpoint: Checkpoint) Step {
        assert(parser.ahead(1) == .dot);
        assert(checkpoint.index <= parser.events.count());

        const imported = parser.at(.import_keyword);
        const top = &parser.frames[parser.frame_count - 1];

        const constructing = top.variant == .unary and
            top.kind == .new_expression and
            parser.value_count == top.values;

        parser.open(.meta_property);
        parser.bump();
        parser.bump();

        const position = parser.significant(parser.position);
        const phase = imported and
            (parser.word_at(position, "defer") or parser.word_at(position, "source"));

        const known = if (imported)
            parser.word_at(position, "meta") or phase
        else
            parser.word_at(position, "target");

        if (!known) parser.record(.unexpected_token);

        if (is_property_name(parser.current() orelse .error_token)) {
            parser.bump();
        } else {
            parser.record(.expected_identifier);
        }

        if (phase) {
            const invalid_phase = constructing or !parser.at(.paren_open);

            if (invalid_phase) {
                parser.record(.unexpected_token);
            } else {
                parser.import_call = parser.significant(parser.position);
            }
        }

        parser.events.finish();
        parser.push_value(checkpoint);

        return .operator;
    }

    fn opens_an_arrow(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.current() == kind);

        if (kind == .paren_open) return parser.arrow_ahead(parser.significant(parser.position));

        if (kind == .async_keyword) {
            if (!parser.starts_line(parser.ahead_position(1))) {
                const after = parser.ahead(1) orelse .error_token;
                if (after == .paren_open) return parser.arrow_ahead(parser.ahead_position(1));

                if (is_name(after)) {
                    if (parser.ahead(2) == .arrow) return true;
                }

                if (after == .less) return parser.generic_arrow_ahead_at(parser.ahead_position(1));
            }
        }

        if (!is_name(kind)) return false;
        return parser.ahead(1) == .arrow;
    }

    fn generic_arrow_ahead_at(parser: *Parser, from: u32) bool {
        assert(from <= parser.count());
        assert(parser.kind_at(from) == .less);

        if (!parser.dialect.is_tsx()) return false;
        return lookahead.generic_head_at(parser, from);
    }

    fn open_template(parser: *Parser, options: TemplateOptions) Step {
        assert(parser.at(.template_start));
        assert(parser.frame_count > 0);
        if (options.tag) |held| assert(held.index <= parser.events.count());

        const bracket = parser.anchor();
        const checkpoint = options.tag orelse bracket;

        parser.bump();

        var frame: Frame = .empty;

        frame.bracket = bracket;
        frame.checkpoint = checkpoint;
        frame.closer = .template_end;
        frame.content = bracket;
        frame.element = bracket;
        frame.element_values = parser.value_count;
        frame.kind = .template_string;
        frame.stage = @intFromBool(options.tag != null);
        frame.values = parser.value_count;
        frame.variant = .template;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn template_piece(parser: *Parser, group: u32, kind: Kind) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .template);
        assert(kind.is_token());

        if (kind == .template_chars) {
            if (parser.frames[group].stage == 0) {
                const position = parser.significant(parser.position);
                const token = parser.tokens[position];
                const text = token.text(parser.source);

                if (template.escape_error(text, true)) |fault| {
                    const reason: lex.MalformedReason = switch (fault.reason) {
                        .code_point_out_of_bounds => .unicode_code_point_out_of_bounds,
                        .decimal_escape => .non_octal_decimal_escape,
                        .invalid_hex => .invalid_hex_escape,
                        .invalid_unicode => .invalid_unicode_escape,
                        .octal_escape => .octal_escape_in_template,
                    };

                    const offset = token.offset + fault.offset;
                    const length = token.end() - offset;

                    parser.push_diagnostic(.{
                        .detail = @backingInt(reason),
                        .expected = null,
                        .found = Kind.template_chars.to_u16(),
                        .kind = .unexpected_token,
                        .span = .{ .offset = offset, .length = length },
                    });
                }
            }

            parser.bump();

            return .operand;
        }

        if (kind == .substitution_start) {
            const checkpoint = parser.anchor();
            return parser.open_group(.substitution, checkpoint);
        }

        parser.close_template(group);

        return .operator;
    }

    fn close_template(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .template);

        parser.reduce_above(group + 1);

        const frame = parser.frames[group];

        parser.frame_count = group;

        if (frame.stage == 1) {
            parser.events.start_at(frame.checkpoint.?, .call_expression);
            parser.events.start_at(frame.bracket.?, .template_string);

            if (!parser.eat(.template_end)) {
                parser.record_template_unterminated(frame.bracket.?);
            }

            parser.events.finish();
        } else {
            parser.events.start_at(frame.checkpoint.?, .template_string);

            if (!parser.eat(.template_end)) {
                parser.record_template_unterminated(frame.bracket.?);
            }
        }

        parser.events.finish();
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn template_terminated_ahead(parser: *const Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.raw.len == parser.tokens.len);

        var depth: u32 = 1;

        for (parser.raw[parser.position..]) |kind| {
            switch (kind) {
                .template_start => depth += 1,
                .template_end => {
                    depth -= 1;

                    if (depth == 0) return true;
                },
                else => {},
            }
        }

        return false;
    }

    fn record_template_unterminated(parser: *Parser, bracket: Checkpoint) void {
        assert(bracket.index <= parser.events.count());
        assert(parser.position <= parser.count());

        if (parser.template_terminated_ahead()) {
            const refusal = Diagnostic.syntax_error_first(parser.tree.diagnostic_slice());

            if (refusal == null) parser.record(.unexpected_token);

            return;
        }

        parser.record_malformed(
            .unmatched_bracket,
            .unterminated_template,
            parser.checkpoint_token_start(bracket),
        );
    }

    fn push_frame(parser: *Parser, frame: Frame) bool {
        assert(parser.frame_count <= expression.depth_max);
        assert(frame.kind.is_node());

        if (parser.frame_count >= expression.depth_max) {
            parser.outcome = .too_deep;

            return false;
        }

        const index = parser.frame_count;

        parser.frames[index] = frame.above(parser.frames[0..index]);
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
        parser.reduced = position_none;
    }

    fn innermost_group(parser: *Parser, base: u32) u32 {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        const group = parser.frames[parser.frame_count - 1].group;

        assert(group >= base);
        assert(parser.frames[group].is_group());

        return group;
    }

    fn reduce_top(parser: *Parser) void {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        parser.frame_count -= 1;

        const frame = parser.frames[parser.frame_count];

        if (frame.variant == .ternary) {
            if (frame.stage == 0) parser.record(.expected_colon);
        }

        const owed = frame.values + owed_of(&frame);

        if (parser.value_count < owed) parser.record(.expected_expression);

        if (frame.variant == .substitution) {
            if (parser.value_count == frame.element_values) parser.record(.expected_expression);
        }

        if (frame.variant == .template) {
            parser.record_template_unterminated(frame.bracket.?);
        } else if (frame.is_bracketed()) {
            parser.record_expected(.unexpected_token, frame.closer);
        } else {}

        parser.wrap_at(frame.checkpoint.?, frame.kind);
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
        parser.reduced = parser.value_count - 1;
    }

    fn reduce_above(parser: *Parser, base: u32) void {
        assert(base > 0);
        assert(parser.frame_count <= expression.depth_max);

        while (parser.frame_count > base) {
            parser.reduce_top();
        }
    }

    fn reduce_for(parser: *Parser, power_left: u8) void {
        assert(power_left > expression.power_barrier);
        assert(parser.frame_count <= expression.depth_max);

        while (parser.frame_count > 0) {
            const top = parser.frames[parser.frame_count - 1];
            if (top.power == expression.power_barrier) break;
            if (top.power < power_left) break;

            parser.reduce_top();
        }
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

    fn progressed(parser: *const Parser, before: Progress) bool {
        assert(before.position <= parser.count());
        assert(parser.position <= parser.count());

        if (parser.position != before.position) return true;
        if (parser.frame_count != before.frame_count) return true;
        return parser.value_count != before.value_count;
    }

    pub fn balanced_end(parser: *Parser, from: u32) u32 {
        assert(from < parser.count());
        assert(is_opener(parser.raw[from]));

        const probe = from % balanced_slot_count;
        if (parser.balanced_opens[probe] == from) return parser.balanced_ends[probe];

        var depth: u32 = 0;
        var opens: [balanced_stack_max]u32 = undefined;
        var position = from;

        for (0..scan_step_max) |_| {
            const kind = parser.kind_at(position) orelse return position;

            if (is_opener(kind)) {
                if (depth < balanced_stack_max) opens[depth] = position;

                depth += 1;
            }

            if (is_closer(kind)) {
                assert(depth > 0);

                depth -= 1;

                if (depth < balanced_stack_max) {
                    const opened = opens[depth];
                    const slot = opened % balanced_slot_count;

                    parser.balanced_ends[slot] = position + 1;
                    parser.balanced_opens[slot] = opened;
                }

                if (depth == 0) {
                    assert(position + 1 <= parser.tokens.len);

                    return position + 1;
                }
            }

            position += 1;
        }

        assert(position == from + scan_step_max);

        return position;
    }

    fn arrow_ahead(parser: *Parser, from: u32) bool {
        assert(from < parser.count());
        assert(is_opener(parser.raw[from]));

        if (parser.typed()) {
            if (!parser.assignment_operand()) return false;
            return lookahead.arrow_start(parser, from) == .definite;
        }

        const after = parser.significant(parser.balanced_end(from));

        return parser.kind_at(after) == .arrow;
    }

    fn in_a_branch(parser: *const Parser) bool {
        assert(parser.frame_count <= expression.depth_max);
        assert(parser.position <= parser.count());

        var index = parser.frame_count;

        while (index > 0) {
            index -= 1;

            const frame = parser.frames[index];

            switch (frame.variant) {
                .ternary => if (frame.stage == 0) return true,
                .arrow => if (frame.stage != 0) return false,
                .binary => switch (frame.kind) {
                    .assignment_expression, .augmented_assignment_expression => {},
                    else => return false,
                },
                else => return false,
            }
        }

        return false;
    }

    fn assigned_ahead(parser: *Parser, from: u32) bool {
        assert(from < parser.count());
        assert(is_opener(parser.raw[from]));

        const end = parser.balanced_end(from);
        const after = parser.significant(end);

        return parser.kind_at(after) == .equal;
    }

    fn opens_a_key_ahead(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.position <= parser.count());

        return opens_a_key(parser.kind_at(position) orelse .error_token);
    }

    fn key_ends_at_colon(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        const position = parser.significant(parser.position);

        if (parser.kind_at(position) == .bracket_open) {
            const end = parser.balanced_end(position);
            return parser.kind_at(parser.significant(end)) == .colon;
        }

        return parser.ahead(1) == .colon;
    }

    fn method_ahead(parser: *Parser, literal: bool) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        var position = parser.significant(parser.position);
        var static_seen = false;

        if (!literal) {
            position = parser.method_prefix_scan(position, &static_seen);
        }

        const kind = parser.kind_at(position) orelse return false;
        var accessor = false;

        if (kind == .star) {
            position = parser.significant(position + 1);
        } else if (kind == .async_keyword) {
            const after = parser.significant(position + 1);
            const next = parser.kind_at(after) orelse return false;

            const async_module = !parser.starts_line(after) and
                next != .at and
                !ends_a_modifier(next);

            if (async_module) {
                position = after;

                if (parser.kind_at(position) == .star) {
                    position = parser.significant(position + 1);
                }
            }
        } else {
            const accessor_word = parser.word_at(position, "get") or
                parser.word_at(position, "set");

            if (accessor_word) {
                const after = parser.significant(position + 1);
                const next = parser.kind_at(after) orelse return false;

                if (opens_a_key(next)) {
                    position = after;
                    accessor = true;
                }
            }
        }

        if (accessor) return parser.opens_a_key_ahead(position);

        const held = if (parser.kind_at(position) == .bracket_open)
            parser.significant(parser.balanced_end(position))
        else
            parser.significant(position + 1);

        const after = if (parser.kind_at(held) == .question) parser.significant(held + 1) else held;
        const opens = parser.kind_at(after) == .less or
            parser.kind_at(after) == .paren_open or
            (parser.typed() and parser.kind_at(after) == .jsx_tag_start);
        if (!opens) return false;
        return parser.opens_a_key_ahead(position);
    }

    fn method_prefix_scan(parser: *Parser, start: u32, static_seen: *bool) u32 {
        assert(start <= parser.count());
        assert(parser.position <= parser.count());

        var position = start;

        for (0..method_step_max) |_| {
            const kind = parser.kind_at(position) orelse break;

            if (kind == .static_keyword) {
                if (static_seen.*) break;
            } else {
                if (!parser.typed_member_modifier_at(position)) break;
            }

            if (parser.modifier_broken(position)) break;

            const after = parser.significant(position + 1);
            const next = parser.kind_at(after) orelse break;
            if (next == .at) break;
            if (ends_a_modifier(next)) break;

            static_seen.* = static_seen.* or kind == .static_keyword;
            position = after;
        }

        return position;
    }

    fn typed_member_modifier_at(parser: *Parser, position: u32) bool {
        assert(position < parser.count());
        assert(parser.tokens.len == parser.raw.len);

        if (!parser.typed()) return false;

        const words = [_][]const u8{
            "abstract",
            "declare",
            "override",
            "private",
            "protected",
            "public",
            "readonly",
        };

        for (words) |word_held| {
            if (parser.word_at(position, word_held)) return true;
        }

        return false;
    }

    pub fn modifiers(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        return parser.method_definition_modifiers(false);
    }

    fn method_definition_modifiers(parser: *Parser, literal: bool) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const start = parser.position;
        var abstracted = false;

        if (!literal) {
            abstracted = parser.prefix_modifiers(false);
        }

        parser.method_kind_modifier();

        if (!literal) {
            if (parser.modifiers_repeated(start)) parser.record(.invalid_modifier);
        }

        return abstracted;
    }

    fn field_modifiers(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const start = parser.position;
        const abstracted = parser.prefix_modifiers(true);

        if (parser.modifiers_repeated(start)) parser.record(.invalid_modifier);

        return abstracted;
    }

    fn prefix_modifiers(parser: *Parser, allow_accessor: bool) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        var abstracted = false;
        var accessor_seen = false;
        var static_seen = false;

        for (0..method_step_max) |_| {
            const position = parser.significant(parser.position);
            if (position >= parser.count()) break;

            const kind = parser.raw[position];

            if (kind == .static_keyword) {
                if (static_seen) break;
                if (accessor_seen) break;

                const next = parser.ahead(1) orelse break;
                if (next == .at) break;
                if (ends_a_modifier(next)) break;

                static_seen = true;

                parser.bump();

                continue;
            }

            const accessor_word = allow_accessor and parser.word_at(position, "accessor");

            if (accessor_word) {
                if (accessor_seen) break;
                if (parser.modifier_broken(position)) break;

                const next = parser.ahead(1) orelse break;
                if (next == .at) break;
                if (next == .star) break;
                if (parser.opens_a_type()) break;

                accessor_seen = true;

                parser.bump();

                continue;
            }

            if (!parser.typed()) break;
            if (accessor_seen) break;
            if (parser.modifier_broken(position)) break;

            const next = parser.ahead(1) orelse break;
            if (next == .at) break;
            if (parser.opens_a_type()) break;

            if (parser.eat_typed_modifier(&abstracted)) continue;
            break;
        }

        return abstracted;
    }

    fn eat_typed_modifier(parser: *Parser, abstracted: *bool) bool {
        assert(parser.typed());
        assert(parser.position < parser.count());

        if (parser.accessibility_here()) {
            parser.wrap(.accessibility_modifier);

            return true;
        }

        if (parser.word("override")) {
            parser.wrap(.override_modifier);

            return true;
        }

        const worded = parser.word("abstract") or parser.word("declare") or
            parser.word("readonly");

        if (!worded) return false;

        abstracted.* = abstracted.* or parser.word("abstract");

        parser.bump();

        return true;
    }

    fn method_kind_modifier(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (parser.eat(.star)) return;

        const position = parser.significant(parser.position);
        const kind = parser.kind_at(position) orelse return;

        if (kind == .async_keyword) {
            const after = parser.significant(position + 1);
            const next = parser.kind_at(after) orelse return;
            if (parser.starts_line(after)) return;
            if (next == .at) return;
            if (ends_a_modifier(next)) return;

            parser.bump();
            _ = parser.eat(.star);

            return;
        }

        const accessor_word = parser.word_at(position, "get") or parser.word_at(position, "set");

        if (accessor_word) {
            const next = parser.ahead(1) orelse return;
            if (!opens_a_key(next)) return;

            parser.bump();
        }
    }

    fn word_between(parser: *Parser, span: TokenSpan, text: []const u8) bool {
        assert(span.from <= span.to);
        assert(span.to <= parser.count());
        assert(text.len <= std.math.maxInt(u32));

        for (span.from..span.to) |index| {
            if (parser.word_at(@intCast(index), text)) return true;
        }

        return false;
    }

    pub fn modifiers_methodic(parser: *Parser, bounds: struct { from: u32, to: u32 }) bool {
        assert(bounds.from <= bounds.to);
        assert(bounds.to <= parser.count());

        for (bounds.from..bounds.to) |index| {
            const scan: u32 = @intCast(index);

            switch (parser.raw[scan]) {
                .async_keyword, .star, .static_keyword => return true,
                .identifier => {
                    if (parser.word_at(scan, "get")) return true;
                    if (parser.word_at(scan, "set")) return true;
                },
                else => {},
            }
        }

        return false;
    }

    fn modifiers_repeated(parser: *Parser, from: u32) bool {
        assert(from <= parser.position);
        assert(parser.position <= parser.count());

        var accessed = false;

        for (from..parser.position) |index| {
            const scan: u32 = @intCast(index);
            const kind = parser.raw[scan];
            if (kind != .identifier) continue;

            const text = parser.text_at(scan);

            for (modifier_words[0..accessibility_word_count]) |modifier| {
                if (!std.mem.eql(u8, text, modifier)) continue;
                if (accessed) return true;

                accessed = true;
            }
        }

        return false;
    }

    fn modifier_broken(parser: *Parser, position: u32) bool {
        assert(position < parser.count());
        assert(parser.raw[position].is_token());

        if (parser.raw[position] == .static_keyword) return false;
        if (parser.word_at(position, "get")) return false;
        if (parser.word_at(position, "set")) return false;
        return parser.starts_line(parser.significant(position + 1));
    }

    fn accessibility_here(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (!parser.typed()) return false;

        const worded = parser.word("private") or parser.word("protected") or
            parser.word("public");

        if (!worded) return false;
        return !parser.opens_a_type();
    }

    fn opens_a_type(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const kind = parser.ahead(1) orelse return true;

        return switch (kind) {
            .bang, .brace_close, .bracket_close, .colon, .comma, .equal, .less => true,
            .paren_close, .paren_open, .question, .semicolon => true,
            else => false,
        };
    }

    fn typed_token_at(parser: *Parser, kind: Kind, position: u32) bool {
        assert(position < parser.count());
        assert(parser.raw[position] == kind);

        if (is_type_token(kind)) return true;
        if (!is_property_name(kind)) return false;

        const before = parser.behind(position);
        if (kind == .const_keyword) return before == .less or before == .comma;
        return before == .dot;
    }

    fn behind(parser: *Parser, position: u32) ?Kind {
        assert(position <= parser.count());
        assert(parser.raw.len == parser.tokens.len);

        var at_position = position;

        for (0..scan_step_max) |_| {
            if (at_position == 0) return null;

            at_position -= 1;

            const kind = parser.raw[at_position];
            if (kind != .comment) return kind;
        }

        return null;
    }

    fn can_follow_call_arguments(parser: *Parser, next: u32) bool {
        assert(next <= parser.count());
        assert(parser.position <= parser.count());

        const kind = parser.kind_at(next) orelse return true;

        switch (kind) {
            .paren_open, .regex, .template_start => return true,
            .greater, .greater_equal, .greater_greater, .greater_greater_equal => return false,
            .greater_greater_greater, .greater_greater_greater_equal => return false,
            .less, .minus, .plus => return false,
            else => {},
        }

        if (parser.starts_line(next)) return true;
        if (parser.word_at(next, "as")) return true;
        if (parser.word_at(next, "satisfies")) return true;
        if (expression.infix_of(kind) != null) return true;
        return !opens_an_expression(kind);
    }

    fn type_arguments_joined(parser: *Parser, start: u32) bool {
        assert(start <= parser.count());
        assert(parser.position <= parser.count());

        const inner = parser.angle_close_from(start) orelse return false;
        const after = parser.significant(inner + 1);
        if (parser.can_follow_call_arguments(after)) return true;

        const outer = parser.angle_close_from(after) orelse return false;
        return parser.can_follow_call_arguments(parser.significant(outer + 1));
    }

    fn angle_close_from(parser: *Parser, start: u32) ?u32 {
        assert(start <= parser.count());
        assert(parser.position <= parser.count());

        var angles: u32 = 0;
        var nested: u32 = 0;
        var position = start;

        for (0..scan_step_max) |_| {
            const kind = parser.kind_at(position) orelse return null;

            if (is_opener(kind)) {
                nested += 1;
            } else if (is_closer(kind)) {
                if (nested == 0) return null;

                nested -= 1;
            } else if (nested == 0) {
                switch (kind) {
                    .less => angles += 1,
                    .greater => {
                        if (angles == 0) return position;

                        angles -= 1;
                    },
                    .arrow, .equal => {},
                    else => if (!parser.typed_token_at(kind, position)) return null,
                }
            } else {}

            position = parser.significant(position + 1);
        }

        return null;
    }

    fn asserts_ahead(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.position <= parser.count());

        const kind = parser.kind_at(position) orelse return false;
        return is_name(kind) or kind == .this_keyword;
    }

    pub fn asserts_lined(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.position <= parser.count());

        if (!parser.asserts_ahead(position)) return false;
        return !parser.starts_line(position);
    }

    pub fn predicate_ahead(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.position <= parser.count());

        if (!parser.predicate_asserted(position)) return false;
        return !parser.starts_line(parser.significant(position + 1));
    }

    pub fn predicate_asserted(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.position <= parser.count());

        if (!parser.asserts_ahead(position)) return false;
        return parser.word_at(parser.significant(position + 1), "is");
    }

    fn opens_a_statement_binding(parser: *Parser) bool {
        assert(parser.at(.let_keyword));
        assert(parser.position <= parser.count());

        if (!parser.opens_a_binding()) return false;
        if (!parser.in_single_statement()) return true;

        const next = parser.ahead_position(1);
        if (!parser.starts_line(next)) return true;
        return parser.kind_at(next) == .bracket_open;
    }

    fn in_single_statement(parser: *const Parser) bool {
        assert(parser.task_count > 0);
        assert(parser.task_count <= task_count_max);

        if (parser.task_count < 2) return false;

        return switch (parser.tasks[parser.task_count - 2]) {
            .do_statement,
            .for_in_statement,
            .for_statement,
            .if_statement,
            .labeled_statement,
            .loop_statement,
            => true,
            else => false,
        };
    }

    fn opens_a_binding(parser: *Parser) bool {
        assert(parser.at(.let_keyword));
        assert(parser.position <= parser.count());

        const position = parser.ahead_position(1);
        const kind = parser.kind_at(position) orelse return false;
        const enum_word = kind == .identifier and parser.word_at(position, "enum");
        if (enum_word) return false;
        if (is_name(kind)) return true;
        return kind == .brace_open or kind == .bracket_open;
    }

    fn opens_a_resource(parser: *Parser, steps_ahead: u32) bool {
        assert(steps_ahead <= 1);
        assert(parser.position <= parser.count());

        const position = parser.ahead_position(steps_ahead);
        if (!parser.word_at(position, "using")) return false;

        if (steps_ahead > 0) {
            const awaits = parser.typed() or context_here(parser).awaits;
            if (!awaits) return false;
            if (parser.starts_line(position)) return false;
        }

        const name = parser.ahead_position(steps_ahead + 1);
        const kind = parser.kind_at(name) orelse .error_token;
        if (!is_name(kind)) return false;

        if (kind == .await_keyword) {
            if (steps_ahead > 0) return false;
            if (context_here(parser).await_banned) return false;
        }

        if (parser.starts_line(name)) return false;

        const after = parser.ahead(steps_ahead + 2);
        if (after == .colon) return parser.typed();
        return after == .equal;
    }

    fn iterates_a_resource(parser: *Parser, steps_ahead: u32) bool {
        assert(steps_ahead <= 1);
        assert(parser.position <= parser.count());

        const position = parser.ahead_position(steps_ahead);
        if (!parser.word_at(position, "using")) return false;

        if (steps_ahead > 0) {
            const awaits = parser.typed() or context_here(parser).awaits;
            if (!awaits) return false;
            if (parser.starts_line(position)) return false;
        }

        const name = parser.ahead_position(steps_ahead + 1);
        const kind = parser.kind_at(name) orelse .error_token;
        if (!is_name(kind)) return false;

        if (kind == .await_keyword) {
            if (steps_ahead > 0) return false;
            if (context_here(parser).await_banned) return false;
        }

        if (kind == .of_keyword) {
            if (steps_ahead == 0) return false;
        }

        return !parser.starts_line(name);
    }

    fn opens_an_ambient(parser: *Parser) bool {
        assert(parser.word("declare"));
        assert(parser.position <= parser.count());

        var position = parser.ahead_position(1);

        for (0..parser.steps()) |_| {
            if (parser.starts_line(position)) return false;
            if (!parser.word_at(position, "declare")) break;

            position = parser.significant(position + 1);
        }

        const kind = parser.kind_at(position) orelse return false;
        if (parser.starts_line(position)) return false;

        const position_next = parser.significant(position + 1);
        const next = parser.kind_at(position_next);

        switch (kind) {
            .class_keyword, .const_keyword, .export_keyword => return true,
            .function_keyword, .let_keyword, .var_keyword => return true,
            .import_keyword => return next != .paren_open and next != .dot,
            .async_keyword => return next == .function_keyword and
                !parser.starts_line(position_next),
            .await_keyword => return parser.opens_ambient_await_using(position),
            else => {},
        }

        if (parser.word_at(position, "abstract")) {
            return next == .class_keyword and !parser.starts_line(position_next);
        }

        if (parser.word_at(position, "using")) {
            return parser.opens_ambient_using(position);
        }

        for (ambient_words) |text| {
            if (!parser.word_at(position, text)) continue;
            if (std.mem.eql(u8, text, "enum")) return true;
            if (std.mem.eql(u8, text, "type")) return true;

            if (std.mem.eql(u8, text, "global")) {
                const held = next orelse return false;
                if (held == .brace_open) return true;
                if (parser.starts_line(position_next)) return false;
                return is_name(held) or held == .export_keyword;
            }

            return !parser.starts_line(position_next);
        }

        return false;
    }

    fn abstract_declares_a_class(parser: *Parser) bool {
        assert(parser.word("abstract"));
        assert(parser.position <= parser.count());

        const first = parser.ahead_position(1);
        if (parser.starts_line(first)) return false;
        if (!parser.word_at(first, "declare")) return false;

        const second = parser.ahead_position(2);
        if (parser.starts_line(second)) return false;
        return parser.kind_at(second) == .class_keyword;
    }

    fn opens_ambient_using(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.word_at(position, "using"));

        const name_position = parser.significant(position + 1);
        if (parser.starts_line(name_position)) return false;

        const name_kind = parser.kind_at(name_position) orelse return false;
        return is_name(name_kind);
    }

    fn opens_ambient_await_using(parser: *Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.kind_at(position) == .await_keyword);

        const using_position = parser.significant(position + 1);
        if (parser.starts_line(using_position)) return false;
        if (!parser.word_at(using_position, "using")) return false;
        return parser.opens_ambient_using(using_position);
    }

    fn opens_a_name(parser: *Parser, steps_ahead: u32) bool {
        assert(steps_ahead <= 2);
        assert(parser.position <= parser.count());

        return is_name(parser.ahead(steps_ahead) orelse .error_token);
    }

    fn opens_a_module(parser: *Parser, steps_ahead: u32) bool {
        assert(steps_ahead <= 2);
        assert(parser.position <= parser.count());

        if (parser.opens_a_name(steps_ahead)) return true;
        return parser.ahead(steps_ahead) == .string;
    }

    fn opens_an_alias(parser: *Parser) bool {
        assert(parser.word("type"));
        assert(parser.position <= parser.count());

        if (!parser.opens_a_name(1)) return false;
        return !parser.starts_line(parser.ahead_position(1));
    }

    fn opens_an_import_alias(parser: *Parser) bool {
        assert(parser.at(.import_keyword));
        assert(parser.position <= parser.count());

        if (!parser.opens_a_name(1)) return false;

        const equal_steps: u32 = if (parser.names_a_type_alias()) 3 else 2;
        const equal = parser.ahead_position(equal_steps);
        if (parser.kind_at(equal) != .equal) return false;

        const target = parser.significant(equal + 1);

        if (!parser.word_at(target, "require")) return true;
        return parser.kind_at(parser.significant(target + 1)) != .paren_open;
    }

    fn names_a_type_alias(parser: *Parser) bool {
        assert(parser.at(.import_keyword));
        assert(parser.typed());

        if (!parser.word_at(parser.ahead_position(1), "type")) return false;
        if (!parser.opens_a_name(2)) return false;
        return parser.ahead(3) == .equal;
    }

    fn names_a_function(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        const steps_ahead: u32 = @intFromBool(parser.at(.async_keyword));
        const generator = parser.ahead(steps_ahead + 1) == .star;
        const at_name = steps_ahead + 1 + @as(u32, @intFromBool(generator));

        return is_name(parser.ahead(at_name) orelse .error_token);
    }

    fn typed_modifier(parser: *Parser, follower: []const u8) bool {
        assert(follower.len > 0);
        assert(parser.position <= parser.count());

        if (!parser.typed()) return false;
        if (!parser.word_or_escaped("type")) return false;

        if (parser.word_at(parser.ahead_position(1), follower)) {
            return parser.word_at(parser.ahead_position(2), follower);
        }

        return true;
    }

    fn typed_specifier_modifier(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (!parser.typed()) return false;
        if (!parser.word_or_escaped("type")) return false;

        const first = parser.ahead_position(1);
        const kind_first = parser.kind_at(first) orelse return false;
        if (kind_first == .brace_close) return false;
        if (kind_first == .comma) return false;
        if (!parser.word_at(first, "as")) return true;

        const second = parser.ahead_position(2);
        const kind_second = parser.kind_at(second) orelse return true;
        if (kind_second == .brace_close) return true;
        if (kind_second == .comma) return true;
        if (!parser.word_at(second, "as")) return false;

        const third = parser.ahead(3) orelse return false;
        return third != .brace_close and third != .comma;
    }

    fn word_or_escaped(parser: *Parser, text: []const u8) bool {
        assert(text.len > 0);
        assert(parser.position <= parser.count());

        if (parser.word(text)) return true;
        if (!parser.at(.identifier)) return false;

        return escaped_word(&.{
            .target = text,
            .text = parser.text_at(parser.significant(parser.position)),
        });
    }

    pub fn type_parameter_modifiers(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        for (0..type_modifier_max) |_| {
            if (parser.eat(.const_keyword)) continue;
            if (!parser.at_variance()) return;

            parser.bump();
        }
    }

    fn at_variance(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const variance = parser.at(.in_keyword) or parser.word("out");
        if (!variance) return false;

        const held = parser.ahead(1) orelse .error_token;
        return is_name(held) or held == .in_keyword or held == .const_keyword;
    }

    fn jump_statement(parser: *Parser, kind: Kind) void {
        assert(kind == .break_statement or kind == .continue_statement);
        assert(parser.current() != null);

        parser.open(kind);
        parser.bump();

        if (!parser.breaks_line()) {
            if (is_name(parser.current() orelse .error_token)) {
                if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

                parser.wrap(.statement_identifier);
            }
        }

        parser.terminate();
        parser.events.finish();
    }

    fn debugger_statement(parser: *Parser) void {
        assert(parser.at(.debugger_keyword));
        assert(parser.position < parser.count());

        parser.open(.debugger_statement);
        parser.bump();
        parser.terminate();
        parser.events.finish();
    }

    fn import_head(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (parser.at(.string)) {
            parser.wrap(.string_node);

            return;
        }

        if (parser.typed()) {
            if (parser.word_or_escaped("type")) {
                if (parser.opens_a_name(1)) {
                    if (parser.ahead(2) == .equal) parser.bump();
                }
            }
        }

        if (parser.opens_a_name(0)) {
            if (parser.ahead(1) == .equal) {
                parser.import_require();

                return;
            }
        }

        parser.import_clause();

        if (!parser.eat_word("from")) parser.record(.unexpected_token);

        if (parser.at(.string)) {
            parser.wrap(.string_node);
        } else {
            parser.record(.unexpected_token);
        }
    }

    fn import_require(parser: *Parser) void {
        assert(parser.ahead(1) == .equal);
        assert(parser.position < parser.count());

        parser.open(.import_require_clause);
        parser.wrap(.identifier_node);
        _ = parser.eat(.equal);

        if (!parser.eat_word("require")) parser.record(.unexpected_token);

        parser.expect(.paren_open, .unexpected_token);

        if (parser.at(.string)) {
            parser.wrap(.string_node);
        } else {
            parser.record(.unexpected_token);
        }

        parser.expect(.paren_close, .unexpected_token);
        parser.events.finish();
    }

    fn import_attribute_task(parser: *Parser) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        if (parser.word("assert")) {
            if (parser.breaks_line()) return null;
        } else {
            if (!parser.at(.with_keyword)) return null;
        }

        if (parser.ahead(1) != .brace_open) return null;
        return enclosed(.import_attribute, .expression_single);
    }

    fn export_attribute_task(parser: *Parser, sourced: bool) ?Task {
        assert(parser.position <= parser.count());
        assert(parser.task_count > 0);

        if (!sourced) return null;

        if (parser.typed()) {
            if (parser.breaks_line()) return null;
        }

        return parser.import_attribute_task();
    }

    fn import_source_ahead(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (!parser.word("source")) return false;

        const position_next = parser.ahead_position(1);
        const next = parser.kind_at(position_next) orelse return false;
        if (!is_name(next)) return false;

        if (parser.word_at(position_next, "from")) {
            return parser.ahead(2) != .string;
        }

        return true;
    }

    fn import_clause(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        var type_only = false;

        if (parser.typed_modifier("from")) {
            const after = parser.ahead(1);
            const bare = after == null or after == .comma or after == .equal;

            if (!bare) {
                parser.bump();
                type_only = true;
            }
        }

        parser.open(.import_clause);

        const phase = parser.word("defer") and parser.ahead(1) == .star;

        if (phase) {
            parser.bump();

            if (type_only) parser.record(.unexpected_token);
        }

        if (parser.import_source_ahead()) {
            parser.bump();

            if (type_only) parser.record(.unexpected_token);

            parser.import_default(.expected_identifier);
            parser.events.finish();

            return;
        }

        if (parser.at(.star)) {
            parser.namespace_import(.namespace_import);
            parser.events.finish();

            return;
        }

        if (parser.at(.brace_open)) {
            parser.specifier_list(.{ .list = .named_imports, .item = .import_specifier });
            parser.events.finish();

            return;
        }

        parser.import_default(.unexpected_token);

        if (parser.eat(.comma)) {
            if (parser.at(.star)) {
                parser.namespace_import(.namespace_import);
            } else {
                parser.specifier_list(.{ .list = .named_imports, .item = .import_specifier });
            }
        }

        parser.events.finish();
    }

    fn import_default(parser: *Parser, missing: Diagnostic.Kind) void {
        assert(missing.includes_found());
        assert(parser.position <= parser.count());

        if (!is_name(parser.current() orelse .error_token)) {
            parser.record(missing);

            return;
        }

        if (parser.identifier_banned_here(false)) parser.record(.invalid_identifier);

        parser.wrap(.identifier_node);
    }

    fn namespace_import(parser: *Parser, kind: Kind) void {
        assert(kind == .namespace_import or kind == .namespace_export);
        assert(parser.at(.star));

        parser.open(kind);
        parser.bump();

        if (!parser.eat_word("as")) parser.record(.unexpected_token);

        const name = parser.current() orelse .error_token;
        const exported = kind == .namespace_export;
        const named = is_name(name) or (exported and is_property_name(name));

        if (named) {
            const bad_import = !exported and parser.identifier_banned_here(false);
            if (bad_import) parser.record(.invalid_identifier);

            parser.wrap(.identifier_node);
        } else {
            const stringed = exported and name == .string;

            if (stringed) {
                parser.wrap(.string_node);
            } else {
                parser.record(.expected_identifier);
            }
        }

        parser.events.finish();
    }

    fn specifier_list(parser: *Parser, kinds: SpecifierKinds) void {
        assert(kinds.list.is_node());
        assert(kinds.item.is_node());

        const importing = kinds.item == .import_specifier;

        parser.open(kinds.list);
        parser.expect(.brace_open, .unexpected_token);

        for (0..parser.steps()) |_| {
            parser.skip_trivia();

            if (parser.at(.brace_close)) break;
            if (parser.current() == null) break;

            const before = parser.position;

            parser.open(kinds.item);

            if (parser.typed_specifier_modifier()) parser.bump();

            const aliased = parser.word_at(parser.ahead_position(1), "as");
            const bad_local = importing and !aliased and parser.identifier_banned_here(false);
            if (bad_local) parser.record(.invalid_identifier);

            parser.specifier_name();

            if (parser.eat_word("as")) {
                const bad_alias = importing and parser.identifier_banned_here(false);
                if (bad_alias) parser.record(.invalid_identifier);

                parser.specifier_name();
            }

            parser.events.finish();

            if (!parser.eat(.comma)) break;
            if (parser.position == before) break;
        }

        parser.expect(.brace_close, .unexpected_token);
        parser.events.finish();
    }

    fn specifier_name(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const kind = parser.current() orelse return;

        if (kind == .string) {
            parser.wrap(.string_node);

            return;
        }

        if (is_property_name(kind)) {
            parser.wrap(.identifier_node);
        } else {
            parser.record(.expected_identifier);
        }
    }

    fn export_star(parser: *Parser) bool {
        assert(parser.at(.star));
        assert(parser.position < parser.count());

        if (parser.word_at(parser.ahead_position(1), "as")) {
            parser.namespace_import(.namespace_export);
        } else {
            parser.bump();
        }

        if (!parser.eat_word("from")) parser.record(.unexpected_token);

        return parser.export_source();
    }

    fn export_clause(parser: *Parser) bool {
        assert(parser.position < parser.count());
        assert(parser.significant_next <= parser.count());

        if (parser.typed()) _ = parser.eat_word("type");

        parser.specifier_list(.{ .list = .export_clause, .item = .export_specifier });

        if (!parser.eat_word("from")) return false;
        return parser.export_source();
    }

    fn export_source(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (!parser.at(.string)) {
            parser.record(.unexpected_token);

            return false;
        }

        parser.wrap(.string_node);

        return true;
    }

    fn identifier_banned_here(parser: *Parser, extra_await_banned: bool) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        const position = parser.significant(parser.position);
        const kind = parser.kind_at(position) orelse return false;
        const await_banned = extra_await_banned or context_here(parser).await_banned;

        if (kind == .await_keyword) return await_banned;
        if (kind == .yield_keyword) return context_here(parser).yield_banned;
        if (kind != .identifier) return false;

        const text = parser.text_at(position);

        if (std.mem.findScalar(u8, text, '\\') == null) return std.mem.eql(u8, text, "enum");
        if (escaped_word(&.{ .target = "await", .text = text })) return await_banned;

        if (escaped_word(&.{ .target = "yield", .text = text })) {
            return context_here(parser).yield_banned;
        }

        return is_always_reserved(text);
    }

    pub fn reserved_at(parser: *Parser, position: u32) bool {
        assert(position <= parser.count() + 4);
        assert(parser.raw.len == parser.tokens.len);

        if (parser.kind_at(position) != .identifier) return false;
        return is_always_reserved(parser.text_at(position));
    }

    pub fn type_name(parser: *Parser) void {
        const position = parser.significant(parser.position);

        assert(position < parser.count());
        assert(is_name(parser.raw[position]));

        if (parser.reserved_at(position)) parser.record(.invalid_identifier);

        parser.wrap(.type_identifier);
    }

    fn names_a_class(parser: *Parser, steps_ahead: u32) bool {
        assert(steps_ahead <= 1);
        assert(parser.position <= parser.count());

        const position = parser.ahead_position(steps_ahead);
        if (!is_name(parser.kind_at(position) orelse .error_token)) return false;
        if (!parser.typed()) return true;
        if (!parser.word_at(position, "implements")) return true;
        return !is_property_name(parser.ahead(steps_ahead + 1) orelse .error_token);
    }

    fn escaped_word(options: *const struct { target: []const u8, text: []const u8 }) bool {
        assert(options.target.len > 0);
        assert(options.target.len <= 16);

        if (std.mem.findScalar(u8, options.text, '\\') == null) return false;

        var index: usize = 0;
        var matched: usize = 0;

        for (0..options.text.len) |_| {
            if (index >= options.text.len) break;
            if (matched >= options.target.len) break;

            if (options.text[index] != '\\') {
                if (options.text[index] != options.target[matched]) return false;

                index += 1;
                matched += 1;

                continue;
            }

            const decoded = decode_unicode_escape(options.text, index) orelse return false;
            if (decoded.value != options.target[matched]) return false;

            index = decoded.next;
            matched += 1;
        }

        return index == options.text.len and matched == options.target.len;
    }

    fn decode_unicode_escape(text: []const u8, start: usize) ?DecodedEscape {
        assert(start < text.len);
        assert(text[start] == '\\');

        if (start + 2 >= text.len) return null;
        if (text[start + 1] != 'u') return null;

        if (text[start + 2] == '{') {
            var index = start + 3;
            var value: u32 = 0;
            var digits: u32 = 0;

            for (0..text.len - index) |_| {
                if (index >= text.len) return null;

                if (text[index] == '}') {
                    if (digits == 0) return null;
                    return .{ .next = @intCast(index + 1), .value = value };
                }

                const digit = std.fmt.charToDigit(text[index], 16) catch |err| switch (err) {
                    error.InvalidCharacter => return null,
                };

                value = value * 16 + digit;
                if (value > 0x10_FFFF) return null;

                digits += 1;
                index += 1;
            }

            return null;
        }

        if (start + 6 > text.len) return null;

        var value: u32 = 0;

        for (0..4) |step| {
            const digit = std.fmt.charToDigit(text[start + 2 + step], 16) catch |err| switch (err) {
                error.InvalidCharacter => return null,
            };

            value = value * 16 + digit;
        }

        return .{ .next = @intCast(start + 6), .value = value };
    }

    pub fn jsx_misread(parser: *Parser) void {
        const position = parser.significant(parser.position);

        assert(position < parser.count());
        assert(parser.raw[position] == .jsx_tag_start);

        parser.jsx_misread_at(position);
    }

    pub fn jsx_misread_at(parser: *Parser, position: u32) void {
        assert(position < parser.count());
        assert(parser.raw[position] == .jsx_tag_start);

        if (parse_trial.fault(parser)) return;
        if (parser.slash != null) return;

        parser.slash = .{ .offset = parser.tokens[position].offset, .regex = false };
    }

    fn jsx_missed_at(parser: *Parser, position: u32) void {
        assert(position < parser.count());
        assert(parser.raw[position] == .less);

        parser.record_at(.unexpected_token, position);

        if (parser.slash != null) return;

        parser.slash = .{ .offset = parser.tokens[position].offset, .regex = true };
    }

    fn shift_misread(parser: *Parser) void {
        assert(parser.at(.less_less));
        assert(parser.typed());

        if (parser.slash != null) return;

        const position = parser.significant(parser.position);

        parser.slash = .{ .offset = parser.tokens[position].offset, .regex = false };
    }

    fn slash_misread(parser: *Parser, regex: bool) void {
        const position = parser.significant(parser.position);
        const kind = parser.kind_at(position) orelse return;

        assert(position < parser.count());
        if (regex) assert(kind != .regex);
        if (!regex) assert(kind == .regex);

        if (parser.slash != null) return;

        parser.slash = .{ .offset = parser.tokens[position].offset, .regex = regex };
    }

    pub fn record(parser: *Parser, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());

        const position = @min(parser.significant(parser.position), parser.count());

        parser.record_at(kind, position);
    }

    pub fn record_kept(parser: *Parser, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());
        assert(parser.trial_count <= parse_trial.trial_count_max);

        const strict = parser.trial_strict;

        parser.trial_strict = position_none;

        parser.record(kind);

        parser.trial_strict = strict;
    }

    pub fn record_at(parser: *Parser, kind: Diagnostic.Kind, position: u32) void {
        assert(!kind.is_indentation());
        assert(position <= parser.count());

        parser.record_diagnostic(kind, .{ .position = position });
    }

    pub fn record_semantic_at(parser: *Parser, kind: Diagnostic.Kind, position: u32) void {
        assert(parser.typed());
        assert(position <= parser.count());

        parser.record_diagnostic(kind, .{ .is_semantic = true, .position = position });
    }

    pub fn record_expected(parser: *Parser, kind: Diagnostic.Kind, expected: Kind) void {
        assert(!kind.is_indentation());
        assert(expected.is_token());

        const position = @min(parser.significant(parser.position), parser.count());

        parser.record_diagnostic(kind, .{ .expected = expected, .position = position });
    }

    fn record_diagnostic(parser: *Parser, kind: Diagnostic.Kind, options: RecordOptions) void {
        assert(parser.tokens.len == parser.raw.len);
        assert(options.position <= parser.count());
        if (options.expected) |held| assert(held.is_token());

        const ended = options.position >= parser.tokens.len;
        const end: u32 = @intCast(parser.source.len);
        const ended_span: Span = .{ .offset = end, .length = 0 };
        var span = if (ended) ended_span else parser.tokens[options.position].span();
        const found: ?u16 = if (ended) null else parser.raw[options.position].to_u16();
        const wanted: ?u16 = if (options.expected) |held| held.to_u16() else null;
        var detail: u8 = 0;
        const error_token = !ended and parser.raw[options.position] == .error_token;

        if (error_token) {
            const span_end = span.end();

            const malformed = lex.diagnose_error_token(parser.source, .{
                .end = span_end,
                .offset = span.offset,
            });

            detail = @backingInt(malformed.reason);

            const within_span = malformed.offset >= span.offset and malformed.offset <= span_end;

            if (within_span) {
                span = .{ .offset = malformed.offset, .length = span_end - malformed.offset };
            }
        }

        const unmatched = detail == 0 and kind == .unmatched_bracket and parser.task_count > 0;

        if (unmatched) {
            switch (parser.tasks[parser.task_count - 1]) {
                .jsx_element => |jsx_state| if (jsx_state.stage == .children) {
                    detail = @backingInt(lex.MalformedReason.unterminated_jsx);
                },
                else => {},
            }
        }

        parser.push_diagnostic(.{
            .detail = detail,
            .expected = wanted,
            .found = found,
            .is_semantic = options.is_semantic,
            .kind = kind,
            .span = span,
        });
    }

    fn record_malformed(
        parser: *Parser,
        kind: Diagnostic.Kind,
        reason: lex.MalformedReason,
        position: u32,
    ) void {
        assert(!kind.is_indentation());
        assert(position <= parser.count());

        const ended = position >= parser.tokens.len;
        const end: u32 = @intCast(parser.source.len);
        const ended_span: Span = .{ .offset = end, .length = 0 };
        const span = if (ended) ended_span else parser.tokens[position].span();
        const found: ?u16 = if (ended) null else parser.raw[position].to_u16();

        parser.push_diagnostic(.{
            .detail = @backingInt(reason),
            .expected = null,
            .found = found,
            .kind = kind,
            .span = span,
        });
    }

    fn checkpoint_token_start(parser: *Parser, checkpoint: Checkpoint) u32 {
        const events = parser.events.slice();

        assert(checkpoint.index <= events.len);
        assert(parser.position <= parser.count());

        for (events[checkpoint.index..]) |event| {
            switch (event) {
                .token => |position| return position,
                else => {},
            }
        }

        return @min(parser.significant(parser.position), parser.count());
    }

    pub fn push_diagnostic(parser: *Parser, pushed: Diagnostic) void {
        assert(pushed.span.end() <= parser.source.len);
        assert(pushed.span.length <= std.math.maxInt(u32) - pushed.span.offset);

        if (!pushed.is_semantic) {
            if (parse_trial.fault(parser)) return;
        }

        const offset = pushed.span.offset;
        const appended = offset >= parser.recorded_end;
        const diagnostics = parser.tree.diagnostics.slice();
        const existing = if (appended) null else recorded_scan(diagnostics, offset);

        parser.recorded_end = @max(parser.recorded_end, offset + 1);
        check_context.diagnostic_add(parser.tree, &parser.outcome, pushed, existing);
    }

    pub fn expect_kept(parser: *Parser, kind: Kind, failure: Diagnostic.Kind) void {
        assert(!failure.is_indentation());
        assert(parser.trial_count <= parse_trial.trial_count_max);

        const strict = parser.trial_strict;

        parser.trial_strict = position_none;

        parser.expect(kind, failure);

        parser.trial_strict = strict;
    }

    pub fn expect(parser: *Parser, kind: Kind, failure: Diagnostic.Kind) void {
        assert(!failure.is_indentation());
        assert(kind.is_token());
        assert(parser.position <= parser.count());

        if (parser.eat(kind)) return;

        parser.record_expected(failure, kind);
    }

    fn terminate(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        if (parser.eat(.semicolon)) return;
        if (parser.breaks_line()) return;
        if (parser.current() == null) return;
        if (parser.at(.brace_close)) return;

        parser.record(.unexpected_token);
    }

    pub fn eat(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.position <= parser.count());

        if (!parser.at(kind)) return false;

        parser.bump();

        return true;
    }

    pub fn eat_word(parser: *Parser, text: []const u8) bool {
        assert(text.len > 0);
        assert(parser.position <= parser.count());

        if (!parser.word(text)) return false;

        parser.bump();

        return true;
    }

    pub fn bump(parser: *Parser) void {
        assert(parser.position <= parser.count());

        parser.skip_trivia();

        const before = parser.position;

        parser.emit();

        if (before < parser.count()) assert(parser.position == before + 1);
    }

    pub fn open(parser: *Parser, kind: Kind) void {
        assert(kind.is_node());
        assert(parser.position <= parser.count());

        parser.skip_trivia();
        parser.events.start(kind);
    }

    pub fn wrap(parser: *Parser, kind: Kind) void {
        assert(kind.is_node());
        assert(parser.position <= parser.count());

        parser.open(kind);
        parser.emit();
        parser.events.finish();
    }

    pub fn wrap_at(parser: *Parser, checkpoint: Checkpoint, kind: Kind) void {
        assert(kind.is_node());
        assert(checkpoint.index <= parser.events.count());

        parser.events.start_at(checkpoint, kind);
        parser.events.finish();
    }

    pub fn anchor(parser: *Parser) Checkpoint {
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

    pub fn emit(parser: *Parser) void {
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

    pub fn starts_line(parser: *Parser, position: u32) bool {
        assert(parser.tokens.len == parser.raw.len);
        assert(parser.source.len <= std.math.maxInt(u32));

        if (position == 0) return true;
        if (position > parser.count()) return true;

        var back = position - 1;

        while (back > 0) : (back -= 1) {
            if (!is_layout(parser.raw[back])) break;
        }

        const from = parser.tokens[back].end();

        const stop: u32 = if (position < parser.tokens.len)
            parser.tokens[position].offset
        else
            @intCast(parser.source.len);

        if (stop <= from) return false;
        return terminates_line(parser.source[from..stop]);
    }

    pub fn breaks_line(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next <= parser.count());

        return parser.starts_line(parser.significant(parser.position));
    }

    pub fn word(parser: *Parser, text: []const u8) bool {
        assert(text.len > 0);
        assert(parser.position <= parser.count());

        return parser.word_at(parser.significant(parser.position), text);
    }

    pub fn typed(parser: *const Parser) bool {
        const result = parser.dialect.typed();

        if (!result) assert(parser.dialect == .javascript);

        return result;
    }

    pub fn word_at(parser: *Parser, position: u32, text: []const u8) bool {
        assert(text.len > 0);
        assert(parser.raw.len == parser.tokens.len);

        if (parser.kind_at(position) != .identifier) return false;
        return std.mem.eql(u8, parser.text_at(position), text);
    }

    pub fn text_at(parser: *Parser, position: u32) []const u8 {
        assert(parser.raw.len == parser.tokens.len);
        assert(parser.source.len <= std.math.maxInt(u32));
        assert(position < std.math.maxInt(u32));

        if (position >= parser.tokens.len) return "";
        return parser.tokens[position].text(parser.source);
    }

    pub fn at(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.position <= parser.count());

        return parser.current() == kind;
    }

    pub fn ahead(parser: *Parser, distance: u32) ?Kind {
        assert(distance <= 3);
        assert(parser.position <= parser.count());

        return parser.kind_at(parser.ahead_position(distance));
    }

    pub fn ahead_position(parser: *Parser, distance: u32) u32 {
        assert(distance <= 3);
        assert(parser.position <= parser.count());

        var position = parser.significant(parser.position);

        for (0..distance) |_| {
            position = parser.significant(position + 1);
        }

        return position;
    }

    pub fn current(parser: *Parser) ?Kind {
        assert(parser.significant_next <= parser.count());
        assert(parser.position <= parser.significant_next);

        return parser.kind_at(parser.significant(parser.position));
    }

    pub fn significant(parser: *Parser, from: u32) u32 {
        assert(from <= parser.count() + 4);
        assert(parser.significant_next <= parser.count());

        if (from == parser.position) return parser.significant_next;
        return parser.significant_scan(from);
    }

    fn significant_scan(parser: *Parser, from: u32) u32 {
        assert(parser.raw.len == parser.tokens.len);
        assert(from < std.math.maxInt(u32));

        var position = from;

        while (position < parser.raw.len) : (position += 1) {
            if (!is_layout(parser.raw[position])) break;
        }

        assert(position >= from);

        return position;
    }

    pub fn kind_at(parser: *Parser, position: u32) ?Kind {
        assert(parser.raw.len == parser.tokens.len);

        if (position >= parser.raw.len) return null;
        return parser.raw[position];
    }

    pub fn count(parser: *const Parser) u32 {
        assert(parser.raw.len < std.math.maxInt(u32));

        return @intCast(parser.raw.len);
    }

    pub fn steps(parser: *const Parser) u32 {
        const result = parser.count() + 1;

        assert(result > parser.position);

        return result;
    }
};

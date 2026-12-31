const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Tag = @import("parse_error.zig").Tag;
const Token = @import("../token.zig");
const cursor_file = @import("cursor.zig");
const expression = @import("expression.zig");
const literal = @import("literal.zig");
const parse_state = @import("parse_state.zig");
const validate = @import("validate.zig");
const Array = parse_state.Array;
const AsmMemory = parse_state.AsmMemory;
const AsmTemplate = parse_state.AsmTemplate;
const Attribute = parse_state.Attribute;
const BitField = parse_state.BitField;
const Block = parse_state.Block;
const BodyOptions = parse_state.BodyOptions;
const Call = parse_state.Call;
const Container = parse_state.Container;
const Cursor = cursor_file.Cursor;
const Declaration = parse_state.Declaration;
const Defer = parse_state.Defer;
const Directive = parse_state.Directive;
const Do = parse_state.Do;
const Element = parse_state.Element;
const Enumeration = parse_state.Enumeration;
const Events = cursor_file.Events;
const Expression = parse_state.Expression;
const ExpressionList = parse_state.ExpressionList;
const ExpressionOptions = parse_state.ExpressionOptions;
const FieldList = parse_state.FieldList;
const Fields = parse_state.Fields;
const For = parse_state.For;
const Foreign = parse_state.Foreign;
const Form = parse_state.Form;
const Group = parse_state.Group;
const If = parse_state.If;
const ImportOptions = parse_state.ImportOptions;
const Index = parse_state.Index;
const List = parse_state.List;
const ListOptions = parse_state.ListOptions;
const LiteralValue = parse_state.LiteralValue;
const Mode = parse_state.Mode;
const NameSpans = parse_state.NameSpans;
const Polymorphic = parse_state.Polymorphic;
const Prefixes = parse_state.Prefixes;
const Procedure = parse_state.Procedure;
const ProcedureGroup = parse_state.ProcedureGroup;
const Record = parse_state.Record;
const Resumed = parse_state.Resumed;
const Return = parse_state.Return;
const Scope = parse_state.Scope;
const Shape = parse_state.Shape;
const Simple = parse_state.Simple;
const Statement = parse_state.Statement;
const StatementOptions = parse_state.StatementOptions;
const Switch = parse_state.Switch;
const TagName = parse_state.TagName;
const Tagged = parse_state.Tagged;
const Task = parse_state.Task;
const Tree = cursor_file.Tree;
const TypeExpression = parse_state.TypeExpression;
const TypeOptions = parse_state.TypeOptions;
const Unroll = parse_state.Unroll;
const Using = parse_state.Using;
const Value = parse_state.Value;

pub const Parser = struct {
    chain_count: u32,
    cursor: Cursor,
    fields: Fields,
    list: List,
    nest_count: u32,
    scope: Scope,
    statement: Statement,
    stuck_position: ?u32,
    task_count: u32,
    tasks: [nest_count_max + 1]Task,
    value: Value,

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

        events.clear();
        tree.clear();

        parser.cursor = .init(&.{
            .events = events,
            .raw = raw,
            .source = source,
            .tokens = tokens,
            .tree = tree,
        });

        parser.chain_count = 0;
        parser.fields = .empty;
        parser.list = .empty;
        parser.nest_count = 0;
        parser.scope = .file;
        parser.statement = .empty;
        parser.stuck_position = null;
        parser.task_count = 0;
        parser.value = .empty;
        parser.file();

        assert(parser.task_count == 0);

        const recorded = parser.cursor.outcome;

        if (recorded == .too_deep) {
            events.clear();
            tree.clear();

            return .too_deep;
        }

        diagnostics_settle(tree, parser.cursor.is_muted);

        const buffered = events.outcome;
        const outcome = events.replay(tree);

        if (recorded != .complete) return recorded;
        if (buffered != .complete) return buffered;
        return outcome;
    }

    fn file(parser: *Parser) void {
        assert(parser.cursor.position == 0);
        assert(parser.task_count == 0);

        const cursor = &parser.cursor;

        cursor.events.start(.source_file);
        cursor.begin();
        parser.header();
        parser.drive(&.{ .block = .{ .head = cursor.span(), .scope = .file } });
        cursor.events.finish();
    }

    fn header(parser: *Parser) void {
        assert(parser.task_count == 0);
        assert(!parser.cursor.is_in_procedure);

        const cursor = &parser.cursor;
        const lead = cursor.package_lead();
        const is_empty = cursor.current == null and !lead.has_comment;

        if (is_empty) return;

        if (!lead.has_package) {
            cursor.report_at(lead.stray orelse cursor.end_span(), .package_expected);
            cursor.is_muted = true;

            return;
        }

        if (lead.stray) |held| {
            cursor.report_at(held, .package_preceded);
            cursor.is_muted = true;

            return;
        }

        parser.file_tags();
        parser.package_clause();
        cursor.expect_semicolon();
    }

    fn file_tags(parser: *Parser) void {
        assert(parser.task_count == 0);
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;

        for (0..cursor.count() + 1) |_| {
            if (cursor.current != .comment_tag) break;

            if (validate.file_tag_fault(cursor.text())) |tag| cursor.report(tag);

            cursor.next();
        }
    }

    fn package_clause(parser: *Parser) void {
        assert(parser.cursor.current == .package_keyword);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        cursor.events.start(.package_declaration);
        cursor.next();

        if (cursor.current == .identifier) {
            const spelling = cursor.text();

            if (is_blank_name(spelling)) {
                cursor.report(.package_name_blank);
            } else if (validate.is_reserved_package_name(spelling)) {
                cursor.report(.package_name_reserved);
            } else {
                assert(spelling.len > 0);
            }

            parser.name();
        } else {
            cursor.expect_after(.identifier);
        }

        cursor.events.finish();
    }

    fn drive(parser: *Parser, task: *const Task) void {
        assert(parser.task_count == 0);
        assert(parser.nest_count == 0);

        _ = parser.call(task);

        const resume_count_max = (@as(u64, parser.cursor.count()) + 1) * token_resume_count_max;

        for (0..resume_count_max) |_| {
            if (parser.task_count == 0) break;

            if (parser.cursor.outcome == .too_deep) {
                parser.task_count = 0;

                break;
            }

            const depth = parser.task_count;

            switch (parser.task_resume(&parser.tasks[depth - 1])) {
                .called => assert(parser.task_count > depth),
                .continued => assert(parser.task_count == depth),
                .returned => {
                    assert(parser.task_count == depth);

                    parser.nest_count -= 1;
                    parser.task_count = depth - 1;
                },
            }
        }

        assert(parser.task_count == 0);

        if (parser.cursor.outcome != .too_deep) {
            assert(parser.chain_count == 0);
            assert(parser.nest_count == 0);
        }
    }

    fn call(parser: *Parser, task: *const Task) Resumed {
        assert(parser.nest_count <= nest_count_max);
        assert(parser.task_count <= parser.nest_count);

        parser.tasks[parser.task_count] = task.*;
        parser.task_count += 1;
        parser.nest_raise();

        return .called;
    }

    fn nest_raise(parser: *Parser) void {
        assert(parser.nest_count <= nest_count_max);

        if (parser.nest_count == nest_count_max) {
            parser.cursor.stop();
        } else {
            parser.nest_count += 1;
        }
    }

    fn task_resume(parser: *Parser, task: *Task) Resumed {
        assert(parser.task_count > 0);
        assert(task == &parser.tasks[parser.task_count - 1]);

        return switch (task.*) {
            .array => |*state| parser.array_resume(state),
            .asm_memory => |*state| parser.asm_memory_resume(state),
            .asm_template => |*state| parser.asm_template_resume(state),
            .attribute => |*state| parser.attribute_resume(state),
            .bit_field => |*state| parser.bit_field_resume(state),
            .block => |*state| parser.block_resume(state),
            .call => |*state| parser.call_resume(state),
            .container => |*state| parser.container_resume(state),
            .declaration => |*state| parser.declaration_resume(state),
            .defer_statement => |*state| parser.defer_resume(state),
            .directive => |*state| parser.directive_resume(state),
            .do_body => |*state| parser.do_resume(state),
            .element => |*state| parser.element_resume(state),
            .enumeration => |*state| parser.enumeration_resume(state),
            .expression => |*state| parser.expression_resume(state),
            .expression_list => |*state| parser.expression_list_resume(state),
            .field_list => |*state| parser.field_list_resume(state),
            .for_statement => |*state| parser.for_resume(state),
            .foreign => |*state| parser.foreign_resume(state),
            .group => |*state| parser.group_resume(state),
            .if_statement => |*state| parser.if_resume(state),
            .index => |*state| parser.index_resume(state),
            .literal_value => |*state| parser.literal_value_resume(state),
            .polymorphic => |*state| parser.polymorphic_resume(state),
            .procedure => |*state| parser.procedure_resume(state),
            .procedure_group => |*state| parser.procedure_group_resume(state),
            .record => |*state| parser.record_resume(state),
            .return_statement => |*state| parser.return_resume(state),
            .simple => |*state| parser.simple_resume(state),
            .switch_statement => |*state| parser.switch_resume(state),
            .tagged => |*state| parser.tagged_resume(state),
            .type_expression => |*state| parser.type_resume(state),
            .unroll => |*state| parser.unroll_resume(state),
            .using_statement => |*state| parser.using_resume(state),
        };
    }

    fn precedence_of(parser: *const Parser, kind: Kind) u8 {
        assert(kind.is_token());

        const cursor = &parser.cursor;

        const precedence: u8 = switch (kind) {
            .if_keyword, .or_else_keyword, .question, .when_keyword => 1,
            .dot_dot, .dot_dot_equal, .dot_dot_less => if (cursor.allow_range) 2 else 0,
            .bar_bar => 3,
            .ampersand_ampersand => 4,
            .bang_equal, .equal_equal, .greater, .greater_equal, .less, .less_equal => 5,
            .in_keyword, .not_in_keyword => blk: {
                if (cursor.expression_level >= 0) break :blk 6;
                break :blk if (cursor.allow_in) 6 else 0;
            },
            .bar, .minus, .plus, .tilde => 6,
            .ampersand,
            .ampersand_tilde,
            .greater_greater,
            .less_less,
            .percent,
            .percent_percent,
            .slash,
            .star,
            => 7,
            else => 0,
        };

        assert(precedence < precedence_unary);

        return precedence;
    }

    fn expression_start(parser: *Parser, options: *const ExpressionOptions) Resumed {
        assert(options.precedence > 0);
        if (options.is_atom) assert(options.is_left);

        const cursor = &parser.cursor;

        if (parser.leaf_ends(options)) {
            parser.leaf_enclose(options);

            return .continued;
        }

        return parser.call(&.{ .expression = .{
            .is_atom = options.is_atom,
            .is_declared = options.is_declared,
            .is_left = options.is_left,
            .mode = options.mode,
            .origin = cursor.here(),
            .precedence = options.precedence,
        } });
    }

    fn leaf_enclose(parser: *Parser, options: *const ExpressionOptions) void {
        assert(options.precedence > 0);
        assert(parser.leaf_ends(options));

        const cursor = &parser.cursor;
        const origin = cursor.here();

        parser.leaf();

        if (options.mode != .type) return;
        if (options.is_atom) return;

        cursor.enclose(origin, .type);
    }

    fn leaf_ends(parser: *const Parser, options: *const ExpressionOptions) bool {
        assert(options.precedence > 0);

        const cursor = &parser.cursor;
        if (!is_leaf(cursor.current orelse return false)) return false;

        const is_name = cursor.current == .identifier;
        const next = cursor.peek(0) orelse return true;

        return switch (next) {
            .arrow,
            .bracket_open,
            .caret,
            .dot,
            .or_break_keyword,
            .or_continue_keyword,
            .or_return_keyword,
            .paren_open,
            => false,
            .brace_open => options.is_left or cursor.expression_level < 0 or !is_name,
            .minus_minus, .plus_plus => options.is_left,
            .newline => cursor.expression_level <= 0,
            else => options.is_atom or parser.precedence_of(next) < options.precedence,
        };
    }

    fn leaf(parser: *Parser) void {
        assert(is_leaf(parser.cursor.current.?));

        const cursor = &parser.cursor;
        const head = cursor.span();
        const origin = cursor.here();
        const raw = cursor.raw_kind();

        const shape: Shape = switch (cursor.current.?) {
            .identifier => blk: {
                cursor.leaf(expression.literal_node(raw) orelse .identifier_node);
                break :blk .identifier;
            },
            .context_keyword => blk: {
                cursor.leaf(.identifier_node);
                break :blk .context;
            },
            .typeid_keyword => blk: {
                cursor.leaf(.identifier_node);
                break :blk .other;
            },
            .minus_minus_minus => blk: {
                cursor.leaf(.uninitialized);
                break :blk .other;
            },
            else => blk: {
                cursor.literal_validate();
                cursor.leaf(expression.literal_node(raw).?);
                break :blk .other;
            },
        };

        parser.value = .of(shape, head, origin);
    }

    fn name(parser: *Parser) void {
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        if (cursor.current == .identifier) {
            cursor.leaf(.identifier_node);
        } else {
            _ = cursor.events.checkpoint();

            cursor.expect(.identifier);
        }
    }

    fn expression_resume(parser: *Parser, state: *Expression) Resumed {
        assert(parser.task_count > 0);
        assert(state.precedence > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .prefix => {
                const prefixed: Resumed = if (state.is_atom) .returned else parser.prefix(state);

                switch (prefixed) {
                    .called => return .called,
                    .continued => continue :stage .finish,
                    .returned => {},
                }

                state.stage = .operand;

                if (parser.operand_start(state) == .called) return .called;

                continue :stage .operand;
            },
            .cast_type => {
                cursor.expect(.paren_close);
                state.stage = .prefix;

                return .continued;
            },
            .operand => {
                state.is_left_operand = state.is_left;
                state.value = parser.value;

                if (state.value.shape == .none) {
                    if (cursor.allow_type) continue :stage .finish;

                    parser.operand_missing(&state.value);
                }

                continue :stage .postfix;
            },
            .assertion, .call, .index, .literal => {
                parser.postfix_finish(state);

                continue :stage .postfix;
            },
            .postfix => {
                state.stage = .postfix;

                const resumed = parser.postfix(state);

                if (resumed != .returned) return resumed;

                continue :stage .finish;
            },
            .finish => {
                parser.prefix_finish(state);

                continue :stage .operator;
            },
            .branch_first, .branch_last, .operator, .right => return parser.operators(state),
        }
    }

    fn operators(parser: *Parser, state: *Expression) Resumed {
        assert(parser.task_count > 0);
        assert(!state.is_checked);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .branch_first => {
                if (state.operator == .question) state.value.head = parser.value.head;

                cursor.expect(if (state.operator == .question) .colon else .else_keyword);
                state.stage = .branch_last;

                const started = parser.expression_start(&.{
                    .is_left = state.is_left,
                    .mode = state.mode,
                });

                if (started == .called) return .called;

                continue :stage .branch_last;
            },
            .branch_last => {
                parser.branch_finish(state);

                return .continued;
            },
            .right => {
                parser.right_finish(state);

                return .continued;
            },
            else => {},
        }

        const kind = parser.operator_ahead(state) orelse {
            parser.expression_finish(state);

            return .returned;
        };

        parser.settle(&state.value);
        state.operator = kind;
        state.operator_span = cursor.span();

        if (kind == .dot_dot) cursor.report(.range_dots);

        const precedence = parser.precedence_of(kind);

        cursor.next();

        if (precedence == 1) {
            if (kind != .or_else_keyword) {
                state.stage = .branch_first;

                return parser.expression_start(&.{ .is_left = state.is_left });
            }
        }

        state.stage = .right;

        return parser.expression_start(&.{ .precedence = precedence + 1 });
    }

    fn operator_ahead(parser: *const Parser, state: *const Expression) ?Kind {
        assert(parser.task_count > 0);
        assert(state.precedence > 0);

        if (state.is_atom) return null;

        const cursor = &parser.cursor;
        const kind = cursor.current orelse return null;
        if (parser.precedence_of(kind) < state.precedence) return null;

        switch (kind) {
            .if_keyword, .when_keyword => {
                if (cursor.expression_level > 0) return kind;
                return if (cursor.is_same_line()) kind else null;
            },
            else => return kind,
        }
    }

    fn branch_finish(parser: *Parser, state: *Expression) void {
        assert(state.stage == .branch_last);
        assert(state.operator != .or_else_keyword);

        const cursor = &parser.cursor;
        const origin = state.value.origin;

        if (state.mode == .type) {
            const last = parser.value;

            if (last.is_conditional) {
                cursor.enclose(last.origin, .conditional_type);
                cursor.enclose(last.origin, .type);
            }
        } else {
            cursor.enclose(origin, .ternary_expression);
        }

        state.value = .of(.other, state.value.head, origin);
        state.value.is_conditional = state.mode == .type;
        state.is_left = false;
        state.stage = .operator;
    }

    fn right_finish(parser: *Parser, state: *Expression) void {
        assert(state.stage == .right);
        assert(parser.precedence_of(state.operator) > 0);

        const cursor = &parser.cursor;
        const left = state.value;
        const right = parser.value;
        const origin = if (left.shape == .none) state.origin else left.origin;

        if (right.shape == .none) parser.operator_report(state, .binary_right_missing);

        if (state.operator != .or_else_keyword) {
            if (left.shape == .none) parser.operator_report(state, .binary_left_missing);

            parser.branch_check(&left);
            parser.branch_check(&right);
        }

        cursor.enclose(origin, switch (state.operator) {
            .dot_dot, .dot_dot_equal, .dot_dot_less => .range_expression,
            .in_keyword, .not_in_keyword => .in_expression,
            else => .binary_expression,
        });

        const head = if (left.shape == .none) state.operator_span else left.head;

        state.value = .of(.other, head, origin);
        state.is_left = false;
        state.stage = .operator;
    }

    fn operator_report(parser: *Parser, state: *const Expression, tag: Tag) void {
        assert(tag != .none);
        assert(state.operator_span.length > 0);

        parser.cursor.report_with(&.{
            .found = state.operator,
            .span = state.operator_span,
            .tag = tag,
        });
    }

    fn branch_check(parser: *Parser, value: *const Value) void {
        assert(parser.task_count > 0);
        if (value.shape != .none) assert(value.core != .or_result);

        if (value.shape != .or_result) return;

        parser.cursor.report_at(value.head, .or_return_unwrapped);
    }

    fn expression_finish(parser: *Parser, state: *Expression) void {
        assert(state.stage == .operator);
        assert(parser.task_count > 0);

        const is_record_type = if (state.value.wrapper) |kind| is_record(kind) else false;
        const is_kept = state.is_declared and is_record_type;

        if (!is_kept) parser.settle(&state.value);
        if (state.value.shape == .none) state.value.origin = state.origin;

        parser.value = state.value;
    }

    fn settle(parser: *Parser, value: *Value) void {
        assert(parser.task_count > 0);

        const kind = value.wrapper orelse return;

        assert(kind.is_node());

        if (kind == .struct_type) parser.members_rename(value.origin);

        parser.cursor.enclose(value.origin, kind);
        value.wrapper = null;
    }

    fn members_rename(parser: *Parser, origin: Checkpoint) void {
        assert(origin.index <= parser.cursor.events.count());

        const events = parser.cursor.events;
        var depth: u32 = 0;

        for (events.items.const_slice()[origin.index..], origin.index..) |event, index| {
            switch (event) {
                .start => |held| {
                    if (depth == 0) {
                        if (held.kind == .field) {
                            events.rename(.{ .index = @intCast(index) }, .struct_member);
                        }
                    }

                    depth += 1;
                },
                .finish => depth -= 1,
                else => {},
            }
        }
    }

    fn names_settle(parser: *Parser, origin: Checkpoint) void {
        assert(origin.index <= parser.cursor.events.count());
        assert(parser.task_count > 0);

        const events = parser.cursor.events;
        var depth: u32 = 0;

        for (events.items.const_slice()[origin.index..], origin.index..) |event, index| {
            switch (event) {
                .start => |held| {
                    if (depth == 0) {
                        switch (held.kind) {
                            .boolean, .nil => events.rename(
                                .{ .index = @intCast(index) },
                                .identifier_node,
                            ),
                            else => {},
                        }
                    }

                    depth += 1;
                },
                .finish => depth -= 1,
                else => {},
            }
        }
    }

    fn operand_missing(parser: *Parser, value: *Value) void {
        assert(value.shape == .none);
        assert(!parser.cursor.allow_type);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.report(.operand_expected);
        cursor.recover();
        value.* = .of(.bad, head, value.origin);
    }

    fn prefix(parser: *Parser, state: *Expression) Resumed {
        assert(!state.is_atom);
        assert(state.stage == .prefix);

        const cursor = &parser.cursor;

        for (0..cursor.count() + 1) |_| {
            const kind = cursor.current orelse return .returned;

            switch (kind) {
                .ampersand, .bang, .minus, .plus, .star, .star_star, .tilde => {
                    parser.prefix_open(state, .unary_expression);
                    cursor.next();
                    state.is_checked = true;

                    if (kind == .bang) _ = cursor.allow(.newline);
                },
                .minus_minus, .plus_plus => {
                    cursor.report(.operator_prefix);
                    parser.prefix_open(state, .unary_expression);
                    cursor.next();
                    state.is_checked = true;
                },
                .auto_cast_keyword => {
                    parser.prefix_open(state, .cast_expression);
                    cursor.next();
                    state.is_checked = false;
                },
                .cast_keyword, .transmute_keyword => {
                    parser.prefix_open(state, .cast_expression);
                    cursor.next();
                    cursor.expect(.paren_open);
                    state.is_checked = false;
                    state.stage = .cast_type;

                    if (parser.type_start(&.{}) == .called) return .called;

                    cursor.expect(.paren_close);
                    state.stage = .prefix;
                },
                .dot => {
                    parser.selector_implicit(state);

                    return .continued;
                },
                else => return .returned,
            }
        }

        return .returned;
    }

    fn prefix_open(parser: *Parser, state: *Expression, kind: Kind) void {
        assert(kind.is_node());
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;

        if (state.prefix_count == 0) state.prefix_head = cursor.span();

        cursor.events.start(kind);
        parser.nest_raise();
        state.prefix_count += 1;
    }

    fn prefix_finish(parser: *Parser, state: *Expression) void {
        assert(parser.task_count > 0);
        if (state.prefix_count == 0) assert(!state.is_checked);

        const cursor = &parser.cursor;

        state.stage = .operator;

        if (state.prefix_count == 0) {
            if (state.mode != .type) return;
            if (state.is_atom) return;
            if (state.value.shape == .none) return;

            parser.settle(&state.value);
            cursor.enclose(state.origin, .type);
            state.value.origin = state.origin;

            return;
        }

        if (state.is_checked) parser.branch_check(&state.value);

        parser.settle(&state.value);

        for (0..state.prefix_count) |_| {
            cursor.events.finish();
        }

        parser.nest_count -= state.prefix_count;
        state.prefix_count = 0;
        state.is_checked = false;
        state.value = .of(.other, state.prefix_head, state.origin);
    }

    fn selector_implicit(parser: *Parser, state: *Expression) void {
        assert(parser.cursor.current == .dot);
        assert(!state.is_atom);

        const cursor = &parser.cursor;
        const origin = cursor.here();

        cursor.events.start(.member_expression);
        cursor.next();

        const head = cursor.span();

        parser.name();
        cursor.events.finish();
        state.value = .of(.other, head, origin);
    }

    fn operand_absent(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        parser.value = .empty;
        parser.value.origin = parser.cursor.events.checkpoint();

        return .continued;
    }

    fn operand_start(parser: *Parser, state: *const Expression) Resumed {
        assert(state.stage == .operand);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse return parser.operand_absent();
        if (is_leaf(kind)) return parser.operand_leaf();

        const head = cursor.span();

        return switch (kind) {
            .asm_keyword => parser.asm_start(),
            .bit_field_keyword => parser.call(&.{ .bit_field = .{
                .head = head,
                .origin = cursor.events.checkpoint(),
            } }),
            .bit_set_keyword => parser.container_start(.bit_set_type),
            .brace_open => blk: {
                if (state.is_left) break :blk parser.operand_absent();

                const origin = cursor.here();

                cursor.events.start(.@"struct");

                break :blk parser.call(&.{ .literal_value = .{ .head = head, .origin = origin } });
            },
            .bracket_open => parser.call(&.{ .array = .{
                .head = head,
                .origin = cursor.events.checkpoint(),
            } }),
            .caret => parser.call(&.{ .element = .{ .kind = .pointer_type } }),
            .distinct_keyword => parser.call(&.{ .element = .{ .kind = .distinct_type } }),
            .dollar => parser.polymorphic_start(switch (state.mode) {
                .length => .length,
                .parameter => .parameter,
                else => .constant,
            }),
            .enum_keyword => parser.call(&.{ .enumeration = .{
                .head = head,
                .origin = cursor.events.checkpoint(),
            } }),
            .hash => parser.directive_start(state),
            .map_keyword => parser.container_start(.map_type),
            .matrix_keyword => parser.container_start(.matrix_type),
            .paren_open => parser.call(&.{ .group = .{
                .head = head,
                .mode = state.mode,
                .origin = cursor.events.checkpoint(),
            } }),
            .proc_keyword => parser.procedure_start(),
            .star => parser.call(&.{ .expression = .{
                .is_left = true,
                .origin = cursor.here(),
                .precedence = precedence_unary,
            } }),
            .struct_keyword => parser.record_start(.struct_type),
            .union_keyword => parser.record_start(.union_type),
            else => parser.operand_absent(),
        };
    }

    fn operand_leaf(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(is_leaf(parser.cursor.current.?));

        parser.leaf();

        return .continued;
    }

    fn container_start(parser: *Parser, kind: Kind) Resumed {
        assert(kind.is_node());
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;
        const head = cursor.span();

        return parser.call(&.{ .container = .{
            .head = head,
            .kind = kind,
            .origin = cursor.events.checkpoint(),
        } });
    }

    fn record_start(parser: *Parser, kind: Kind) Resumed {
        assert(kind.is_node());
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;
        const head = cursor.span();

        return parser.call(&.{ .record = .{
            .head = head,
            .kind = kind,
            .origin = cursor.events.checkpoint(),
        } });
    }

    fn type_start(parser: *Parser, options: *const TypeOptions) Resumed {
        assert(parser.task_count > 0);
        assert(options.mode != .value);

        const cursor = &parser.cursor;
        const origin = cursor.here();

        if (parser.type_ends()) {
            const level = cursor.expression_level;

            cursor.expression_level = -1;
            if (options.is_wrapped) cursor.events.start(.type);

            parser.leaf();

            if (options.is_wrapped) cursor.events.finish();
            cursor.expression_level = level;
            parser.value.origin = origin;

            return .continued;
        }

        return parser.call(&.{ .type_expression = .{
            .is_optional = options.is_optional,
            .is_wrapped = options.is_wrapped,
            .mode = options.mode,
            .origin = origin,
        } });
    }

    fn type_ends(parser: *const Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        switch (cursor.current orelse return false) {
            .identifier, .typeid_keyword => {},
            else => return false,
        }

        return !is_postfix(cursor.peek(0) orelse return true);
    }

    fn type_resume(parser: *Parser, state: *TypeExpression) Resumed {
        assert(parser.task_count > 0);
        assert(state.mode != .value);

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            state.allow_type = cursor.allow_type;
            state.level = cursor.expression_level;
            state.stage = .finish;
            cursor.allow_type = true;
            cursor.expression_level = -1;

            const started = parser.expression_start(&.{
                .is_atom = true,
                .is_left = true,
                .mode = state.mode,
            });

            if (started == .called) return .called;
        }

        cursor.allow_type = state.allow_type;
        cursor.expression_level = state.level;

        if (parser.value.shape == .none) {
            if (!state.is_optional) parser.type_missing(state);

            return .returned;
        }

        if (!state.is_optional) parser.type_validate();

        if (state.is_wrapped) {
            cursor.enclose(state.origin, .type);
            parser.value.origin = state.origin;
        }

        return .returned;
    }

    fn type_missing(parser: *Parser, state: *const TypeExpression) void {
        assert(!state.is_optional);
        assert(parser.value.shape == .none);

        const cursor = &parser.cursor;
        const found = cursor.current;
        const head = cursor.span();

        if (found != .brace_open) cursor.next();

        cursor.report_with(&.{ .found = found, .span = head, .tag = .type_expected });
        parser.value = .of(.bad, head, state.origin);
    }

    fn type_validate(parser: *Parser) void {
        assert(parser.value.shape != .none);
        assert(parser.task_count > 0);

        if (parser.value.shape != .parenthesized) return;
        if (parser.value.inner != .none) return;

        parser.cursor.report_at(parser.value.head, .type_in_parentheses_expected);
        parser.value.reshape(.bad);
    }

    fn group_resume(parser: *Parser, state: *Group) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length == 1);

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            cursor.next();
            state.allow_newline = cursor.allow_newline;
            state.is_cast = is_cast_start(cursor.current);
            state.level = cursor.expression_level;
            state.stage = .finish;

            if (cursor.expression_level < 0) cursor.allow_newline = false;

            cursor.expression_level = @max(cursor.expression_level, 0) + 1;

            const started = parser.expression_start(&.{
                .mode = if (state.mode.is_type()) .type else .value,
            });

            if (started == .called) return .called;
        }

        cursor.allow_newline = state.allow_newline;
        cursor.expression_level = state.level;
        cursor.expect(.paren_close);

        const value = parser.value;

        cursor.enclose(state.origin, blk: {
            if (state.mode.is_type()) {
                break :blk if (value.is_conditional) .conditional_type else .tuple_type;
            }

            if (!state.is_cast) break :blk .parenthesized_expression;
            break :blk if (value.shape.is_type()) .cast_expression else .parenthesized_expression;
        });

        parser.value = .of(.parenthesized, state.head, state.origin);
        parser.value.core = value.core;
        parser.value.inner = value.inner;
        parser.value.inner_head = value.inner_head;
        parser.value.is_inlined = value.is_inlined;
        parser.value.is_not_inlined = value.is_not_inlined;

        return .returned;
    }

    fn element_resume(parser: *Parser, state: *Element) Resumed {
        assert(parser.task_count > 0);
        assert(state.kind.is_node());

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            state.head = cursor.span();
            state.origin = cursor.here();
            state.stage = .finish;
            cursor.events.start(state.kind);
            cursor.next();

            if (parser.type_start(&.{}) == .called) return .called;
        }

        cursor.events.finish();

        const shape: Shape = if (state.kind == .pointer_type) .pointer_type else .other;

        parser.value = .of(shape, state.head, state.origin);

        return .returned;
    }

    fn polymorphic_start(parser: *Parser, place: Polymorphic.Place) Resumed {
        assert(parser.cursor.current == .dollar);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const origin = if (place == .constant) cursor.here() else cursor.events.checkpoint();

        if (place == .constant) cursor.events.start(.constant_type);

        cursor.next();

        const held = cursor.span();
        const is_blank = if (cursor.current == .identifier) is_blank_name(cursor.text()) else false;
        const label = cursor.here();

        parser.name();

        if (is_blank) cursor.report_at(held, .polymorphic_name_blank);

        const is_specialized = cursor.current == .slash;
        const is_type = is_specialized or place != .length;

        if (is_type) cursor.enclose(label, .type);

        if (is_specialized) {
            return parser.call(&.{ .polymorphic = .{
                .head = head,
                .label = label,
                .origin = origin,
                .place = place,
            } });
        }

        if (place == .constant) cursor.events.finish();

        parser.value = .of(.polymorphic, head, origin);

        return .continued;
    }

    fn polymorphic_resume(parser: *Parser, state: *Polymorphic) Resumed {
        assert(parser.task_count > 0);
        assert(state.label.index >= state.origin.index);

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            state.stage = .finish;
            cursor.next();

            if (parser.type_start(&.{}) == .called) return .called;
        }

        cursor.enclose(state.label, .specialized_type);
        cursor.enclose(state.label, .type);

        if (state.place == .constant) cursor.events.finish();

        parser.value = .of(.polymorphic, state.head, state.origin);
        parser.value.is_specialized = true;

        return .returned;
    }

    fn array_resume(parser: *Parser, state: *Array) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length == 1);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.next();
                state.stage = .close;

                return if (parser.array_length(state) == .called) .called else .continued;
            },
            .count => {
                cursor.expression_level -= 1;

                continue :stage .close;
            },
            .close => {
                state.stage = .finish;
                cursor.expect(.bracket_close);

                if (parser.type_start(&.{}) == .called) return .called;

                continue :stage .finish;
            },
            .finish => {
                parser.value = .of(state.shape, state.head, state.origin);
                parser.value.wrapper = .array_type;

                return .returned;
            },
        }
    }

    fn array_length(parser: *Parser, state: *Array) Resumed {
        assert(state.stage == .close);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        switch (cursor.current orelse .newline) {
            .bracket_close => return .continued,
            .caret => {
                cursor.next();
                state.shape = .literal_type;

                return .continued;
            },
            .dynamic_keyword => {
                cursor.next();
                state.shape = .dynamic_type;

                if (!parser.separator_allow()) return .continued;
                return parser.expression_start(&.{});
            },
            .question => {
                cursor.next();

                return .continued;
            },
            else => {
                cursor.expression_level += 1;
                state.stage = .count;

                return parser.expression_start(&.{ .mode = .length });
            },
        }
    }

    fn separator_allow(parser: *Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const found = cursor.current orelse return false;

        switch (found) {
            .comma, .newline, .semicolon => cursor.next(),
            else => return false,
        }

        assert(cursor.previous.kind == found);

        if (found != .semicolon) {
            cursor.report_line_end(&.{ .found = found, .tag = .semicolon_in_type_expected });
        }

        return true;
    }

    fn container_resume(parser: *Parser, state: *Container) Resumed {
        assert(parser.task_count > 0);
        assert(state.kind.is_node());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                if (parser.container_open(state) == .called) return .called;

                continue :stage .first;
            },
            .first => {
                cursor.allow_range = state.allow_range;
                state.stage = .close;

                switch (state.kind) {
                    .bit_set_type => {
                        if (parser.value.shape == .none) {
                            cursor.report_at(state.head, .bit_set_type_missing);
                        }

                        if (parser.separator_allow()) {
                            if (parser.type_start(&.{}) == .called) return .called;
                        }
                    },
                    .matrix_type => {
                        cursor.expect(.comma);

                        const started = parser.expression_start(&.{ .is_left = true });

                        if (started == .called) return .called;
                    },
                    else => assert(state.kind == .map_type),
                }

                continue :stage .close;
            },
            .close => {
                state.stage = .finish;
                cursor.expect(.bracket_close);

                if (state.kind != .bit_set_type) {
                    if (parser.type_start(&.{}) == .called) return .called;
                }

                continue :stage .finish;
            },
            .finish => {
                const is_matrix = state.kind == .matrix_type;
                const shape: Shape = if (is_matrix) .matrix_type else .literal_type;

                parser.value = .of(shape, state.head, state.origin);
                parser.value.wrapper = state.kind;

                return .returned;
            },
        }
    }

    fn container_open(parser: *Parser, state: *Container) Resumed {
        assert(state.stage == .start);
        assert(state.kind.is_node());

        const cursor = &parser.cursor;

        cursor.next();
        state.allow_range = cursor.allow_range;
        state.stage = .first;

        if (state.kind == .bit_set_type) {
            cursor.expect(.bracket_open);
            cursor.allow_range = true;
        } else {
            cursor.expect_after(.bracket_open);
        }

        return parser.expression_start(&.{
            .is_left = true,
            .mode = if (state.kind == .map_type) .type else .value,
        });
    }

    fn tag_open(parser: *Parser) TagName {
        assert(parser.cursor.current == .hash);

        const cursor = &parser.cursor;
        const start = cursor.span().offset;

        cursor.events.start(.tag);
        cursor.next();

        const is_named = cursor.current == .identifier;
        const held = cursor.span();

        assert(start < held.end());

        return .{
            .head = .{ .length = held.end() - start, .offset = start },
            .is_named = is_named,
            .name = held,
        };
    }

    fn tag_close(parser: *Parser) void {
        assert(parser.cursor.previous.kind == .hash);

        parser.cursor.expect(.identifier);
        parser.cursor.events.finish();
    }

    fn directive_start(parser: *Parser, state: *const Expression) Resumed {
        assert(parser.cursor.current == .hash);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const origin = cursor.here();
        const tag = parser.tag_open();
        const spelling = tag.name.text(cursor.source);

        const kind: validate.ExpressionDirective = blk: {
            if (!tag.is_named) break :blk .basic;
            break :blk validate.expression_directive_of(spelling);
        };

        parser.tag_close();

        if (kind == .basic) {
            parser.value = .of(.basic_directive, tag.head, origin);

            return .continued;
        }

        parser.chain_count += 1;

        if (parser.chain_count >= chain_count_max) cursor.stop();

        return parser.call(&.{ .directive = .{
            .head = tag.head,
            .is_left = state.is_left,
            .kind = kind,
            .name = tag.name,
            .origin = origin,
        } });
    }

    fn directive_resume(parser: *Parser, state: *Directive) Resumed {
        assert(parser.task_count > 0);
        assert(state.kind != .basic);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                return if (parser.directive_operand(state) == .called) .called else .continued;
            },
            .argument => {
                cursor.enclose(state.origin, .call_expression);
                state.stage = .type;

                if (parser.type_start(&.{}) == .called) return .called;

                continue :stage .type;
            },
            .expression => parser.directive_expression_check(state),
            .inlined => parser.directive_inline_check(state),
            .type => parser.directive_type_check(state),
        }

        parser.chain_count -= 1;

        return .returned;
    }

    fn directive_operand(parser: *Parser, state: *Directive) Resumed {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        switch (state.kind) {
            .basic => unreachable,
            .check, .partial => {
                state.stage = .expression;

                return parser.expression_start(&.{ .is_left = state.is_left });
            },
            .column_major, .row_major, .simd, .soa, .sparse => {
                state.stage = .type;

                return parser.type_start(&.{ .is_wrapped = false });
            },
            .force_inline, .force_no_inline, .must_tail => {
                state.stage = .inlined;

                return parser.expression_start(&.{ .precedence = precedence_unary });
            },
            .relative => {
                const cursor = &parser.cursor;

                if (cursor.current == .paren_open) {
                    state.stage = .argument;

                    return parser.call(&.{ .call = .{ .is_type = false } });
                }

                cursor.report_at(state.head, .relative_expected);
                state.stage = .type;

                return parser.type_start(&.{});
            },
            .type_tag => {
                state.stage = .type;

                return parser.type_start(&.{});
            },
        }
    }

    fn directive_expression_check(parser: *Parser, state: *const Directive) void {
        assert(state.stage == .expression);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const value = &parser.value;

        if (state.kind != .partial) {
            const is_absent = value.shape == .none;

            cursor.report_at(
                state.name,
                if (is_absent) .directive_on_nothing else .directive_on_statement,
            );

            return;
        }

        if (value.inner == .none) {
            cursor.report_at(state.name, .compound_literal_expected);
            parser.value = .of(.bad, state.head, value.origin);
        } else if (value.inner == .compound_literal) {
            assert(value.inner_head.length > 0);
        } else {
            cursor.report_at(value.inner_head, .compound_literal_expected);
        }
    }

    fn directive_inline_check(parser: *Parser, state: *const Directive) void {
        assert(state.stage == .inlined);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const value = &parser.value;
        const is_inline = state.kind == .force_inline;

        switch (value.core) {
            .none => return,
            .call => {},
            .procedure_literal => {
                if (state.kind == .must_tail) {
                    cursor.report_at(value.head, .inline_operand_invalid);
                }
            },
            else => {
                cursor.report_at(value.head, .inline_operand_invalid);
                parser.value = .of(.bad, state.name, value.origin);

                return;
            },
        }

        if (state.kind == .must_tail) return;

        const is_conflict = if (is_inline) value.is_not_inlined else value.is_inlined;

        if (is_conflict) cursor.report_at(value.head, .inline_conflict);

        value.is_inlined = is_inline;
        value.is_not_inlined = !is_inline;
    }

    fn directive_type_check(parser: *Parser, state: *const Directive) void {
        assert(state.stage == .type);
        assert(parser.value.shape != .none);

        const cursor = &parser.cursor;
        const value = parser.value;

        const tag: Tag = switch (state.kind) {
            .column_major, .row_major => switch (value.inner) {
                .matrix_type => return,
                else => .tag_type_matrix,
            },
            .relative => {
                cursor.report_at(state.head, .relative_removed);
                parser.value = .of(.other, state.head, state.origin);

                return;
            },
            .simd => switch (value.inner) {
                .array_type => return,
                else => .tag_type_array,
            },
            .soa => switch (value.inner) {
                .array_type, .dynamic_type, .pointer_type => return,
                else => .tag_type_pointer,
            },
            .sparse => switch (value.inner) {
                .array_type => return,
                else => .tag_type_enumerated,
            },
            .type_tag => {
                parser.value = .of(.other, state.head, value.origin);

                return;
            },
            else => unreachable,
        };

        cursor.report_at(value.inner_head, tag);
    }

    fn postfix(parser: *Parser, state: *Expression) Resumed {
        assert(state.stage == .postfix);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;

        for (0..cursor.count() + 1) |_| {
            const resumed = switch (cursor.current orelse return .returned) {
                .arrow => parser.postfix_arrow(state),
                .brace_open => parser.postfix_literal(state),
                .bracket_open => parser.postfix_index(state),
                .caret => parser.postfix_dereference(state),
                .dot => parser.postfix_dot(state),
                .minus_minus, .plus_plus => parser.postfix_step(state),
                .or_break_keyword, .or_continue_keyword => parser.postfix_branch(state),
                .or_return_keyword => parser.postfix_return(state),
                .paren_open => parser.postfix_call(state),
                else => return .returned,
            };

            if (resumed != .continued) return resumed;

            state.is_left_operand = false;
        }

        return .returned;
    }

    fn postfix_arrow(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .arrow);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;

        parser.branch_check(&state.value);
        parser.settle(&state.value);
        cursor.next();

        const tail = cursor.here();

        parser.name();
        state.value = .of(.selector_arrow, state.value.head, state.value.origin);
        state.value.tail = tail;
        state.value.wrapper = .member_expression;

        return .continued;
    }

    fn postfix_literal(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .brace_open);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;
        if (state.is_left_operand) return .returned;
        if (cursor.expression_level < 0) return .returned;
        if (!state.value.inner.holds_literal()) return .returned;

        const is_flat = if (state.value.wrapper) |kind| switch (kind) {
            .bit_set_type, .map_type, .matrix_type => true,
            .array_type, .member_expression => false,
            else => blk: {
                parser.settle(&state.value);

                break :blk false;
            },
        } else false;

        state.stage = .literal;

        return parser.call(&.{ .literal_value = .{ .is_flat = is_flat } });
    }

    fn postfix_index(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .bracket_open);
        assert(state.value.shape != .none);

        parser.settle(&state.value);
        state.stage = .index;

        return parser.call(&.{ .index = .{} });
    }

    fn postfix_dereference(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .caret);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const origin = state.value.origin;

        parser.branch_check(&state.value);
        parser.settle(&state.value);
        cursor.next();
        cursor.enclose(origin, .address);
        state.value = .of(.other, head, origin);

        return .continued;
    }

    fn postfix_dot(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .dot);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;
        const head = state.value.head;
        const origin = state.value.origin;

        if (state.value.wrapper != .field_type) parser.settle(&state.value);

        cursor.next();

        switch (cursor.current orelse .newline) {
            .identifier => {
                const is_flat = state.mode == .type;

                parser.branch_check(&state.value);

                const tail = cursor.here();

                parser.name();
                state.value = .of(.selector, head, origin);
                state.value.tail = tail;
                state.value.wrapper = if (is_flat) .field_type else .member_expression;
            },
            .paren_open => {
                parser.branch_check(&state.value);
                parser.settle(&state.value);

                return parser.assertion_start(state);
            },
            .question => {
                parser.branch_check(&state.value);
                parser.settle(&state.value);
                cursor.next();
                cursor.enclose(origin, .member_expression);
                state.value = .of(.other, head, origin);
            },
            else => {
                cursor.report(.selector_expected);
                parser.settle(&state.value);
                cursor.next();
                cursor.enclose(origin, .member_expression);
                state.value = .of(.bad, head, origin);
            },
        }

        return .continued;
    }

    fn assertion_start(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .paren_open);
        assert(state.value.wrapper == null);

        const cursor = &parser.cursor;

        state.stage = .assertion;
        state.value.tail = cursor.events.checkpoint();
        cursor.next();
        state.is_cast = is_cast_start(cursor.current);

        const started = parser.type_start(&.{ .is_wrapped = false, .mode = .assertion });

        if (started == .called) return .called;

        parser.assertion_finish(state);

        return .continued;
    }

    fn assertion_finish(parser: *Parser, state: *Expression) void {
        assert(state.stage == .assertion);
        assert(state.value.tail.index >= state.value.origin.index);

        const cursor = &parser.cursor;
        const head = state.value.head;
        const is_cast = state.is_cast and parser.value.shape.is_type();
        const origin = state.value.origin;

        cursor.expect(.paren_close);

        cursor.enclose(
            state.value.tail,
            if (is_cast) .cast_expression else .parenthesized_expression,
        );

        cursor.enclose(origin, .member_expression);
        state.stage = .postfix;
        state.value = .of(.other, head, origin);
    }

    fn postfix_step(parser: *Parser, state: *Expression) Resumed {
        assert(state.value.shape != .none);
        assert(parser.cursor.current != null);

        if (state.is_left_operand) return .returned;

        const cursor = &parser.cursor;

        parser.settle(&state.value);
        cursor.report(.operator_postfix);
        cursor.next();

        return .continued;
    }

    fn postfix_branch(parser: *Parser, state: *Expression) Resumed {
        assert(state.value.shape != .none);
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;
        const kind = cursor.current.?;

        parser.settle(&state.value);
        cursor.next();

        if (cursor.current == .identifier) parser.name();

        parser.postfix_wrap(state, switch (kind) {
            .or_break_keyword => .or_break_expression,
            else => .or_continue_expression,
        });

        return .continued;
    }

    fn postfix_return(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .or_return_keyword);
        assert(state.value.shape != .none);

        parser.settle(&state.value);
        parser.cursor.next();
        parser.postfix_wrap(state, .or_return_expression);

        return .continued;
    }

    fn postfix_wrap(parser: *Parser, state: *Expression, kind: Kind) void {
        assert(kind.is_node());
        assert(state.value.wrapper == null);

        const value = state.value;

        parser.cursor.enclose(value.origin, kind);
        state.value = .of(.or_result, value.head, value.origin);
        state.value.core = value.core;
        state.value.is_inlined = value.is_inlined;
        state.value.is_not_inlined = value.is_not_inlined;
    }

    fn postfix_call(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .paren_open);
        assert(state.value.shape != .none);

        parser.branch_check(&state.value);

        const is_type = state.mode.is_type();

        if (is_type) {
            parser.settle(&state.value);
            parser.cursor.enclose(state.value.origin, .type);
        } else if (state.value.wrapper) |kind| {
            if (kind != .member_expression) parser.settle(&state.value);
        } else {
            assert(state.value.wrapper == null);
        }

        state.stage = .call;

        return parser.call(&.{ .call = .{ .is_type = is_type } });
    }

    fn postfix_finish(parser: *Parser, state: *Expression) void {
        assert(parser.task_count > 0);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;
        const value = state.value;
        const origin = value.origin;

        switch (state.stage) {
            .assertion => {
                parser.assertion_finish(state);

                return;
            },
            .call => parser.call_finish(state),
            .index => {
                const is_slice = parser.value.shape == .bad;

                if (parser.value.shape != .none) parser.branch_check(&value);

                cursor.enclose(origin, if (is_slice) .slice_expression else .index_expression);
                state.value = .of(.other, value.head, origin);
            },
            .literal => {
                const kind = value.wrapper orelse .@"struct";

                if (kind == .member_expression) {
                    cursor.enclose(value.tail, .@"struct");
                    cursor.enclose(origin, .member_expression);
                } else {
                    cursor.enclose(origin, switch (kind) {
                        .bit_set_type => .bit_set,
                        .map_type => .map,
                        .matrix_type => .matrix,
                        else => .@"struct",
                    });
                }

                state.value = .of(.compound_literal, value.head, origin);
            },
            else => unreachable,
        }

        state.is_left_operand = false;
        state.stage = .postfix;
    }

    fn call_finish(parser: *Parser, state: *Expression) void {
        assert(state.stage == .call);
        assert(state.value.shape != .none);

        const cursor = &parser.cursor;
        const value = state.value;
        const is_arrow = value.inner == .selector_arrow;
        const origin = value.origin;

        if (state.mode.is_type()) {
            cursor.enclose(origin, .polymorphic_type);
        } else if (value.wrapper == .member_expression) {
            cursor.enclose(value.tail, .call_expression);
            cursor.enclose(
                origin,
                if (is_arrow) .selector_call_expression else .member_expression,
            );
        } else {
            cursor.enclose(origin, .call_expression);
        }

        state.value = .of(if (is_arrow) .other else .call, value.head, origin);
        state.value.is_directive_call = value.shape == .basic_directive;
    }

    fn call_resume(parser: *Parser, state: *Call) Resumed {
        assert(parser.task_count > 0);
        if (state.is_spread) assert(state.ellipsis != null);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.allow_newline = cursor.allow_newline;
                state.allow_range = cursor.allow_range;
                state.level = cursor.expression_level;
                cursor.allow_newline = true;
                cursor.expression_level = 0;
                cursor.expect(.paren_open);

                continue :stage .argument;
            },
            .argument => {
                switch (cursor.current orelse .paren_close) {
                    .comma, .equal => cursor.report(.call_argument_missing),
                    .paren_close => continue :stage .finish,
                    else => {},
                }

                parser.argument_open(state);

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .next;
            },
            .next => {
                parser.argument_close(state);

                if (cursor.current != .equal) {
                    if (state.is_followed) {
                        cursor.report_at(parser.value.head, .call_argument_positional);
                    }

                    continue :stage .separator;
                }

                if (parser.argument_value(state) == .called) return .called;

                continue :stage .value;
            },
            .value => {
                parser.argument_close(state);
                cursor.allow_range = state.allow_range;

                continue :stage .separator;
            },
            .separator => {
                if (state.ellipsis != null) state.is_followed = true;
                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .argument;

                return .continued;
            },
            .finish => {
                cursor.allow_newline = state.allow_newline;
                cursor.expression_level = state.level;
                cursor.expect_closing(.paren_close);

                return .returned;
            },
        }
    }

    fn argument_open(parser: *Parser, state: *Call) void {
        assert(parser.task_count > 0);
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;

        state.is_spread = cursor.current == .dot_dot;
        state.stage = .next;

        if (state.is_spread) {
            state.argument = cursor.events.checkpoint();
            state.ellipsis = cursor.span();
            cursor.next();
        } else {
            state.argument = cursor.here();
        }

        state.is_bare = parser.is_literal_ahead();
    }

    fn argument_value(parser: *Parser, state: *Call) Resumed {
        assert(parser.cursor.current == .equal);
        assert(state.stage == .next);

        const cursor = &parser.cursor;

        cursor.next();

        if (state.is_spread) cursor.report_at(state.ellipsis.?, .call_ellipsis_on_name);

        cursor.allow_range = true;
        state.argument = cursor.here();
        state.is_bare = parser.is_literal_ahead();
        state.is_spread = false;
        state.stage = .value;

        return parser.expression_start(&.{});
    }

    fn argument_close(parser: *Parser, state: *const Call) void {
        assert(parser.task_count > 0);
        if (state.is_spread) assert(state.ellipsis != null);

        const cursor = &parser.cursor;
        const value = &parser.value;

        if (!state.is_type) {
            if (state.is_spread) cursor.enclose(state.argument, .variadic_expression);

            return;
        }

        if (state.is_spread) {
            if (value.shape == .none) {
                cursor.enclose(state.argument, .variadic_type);
            } else {
                cursor.enclose(value.origin, .type);
                cursor.enclose(state.argument, .variadic_type);
                cursor.enclose(state.argument, .type);
            }

            return;
        }

        if (state.is_bare) return;
        if (value.shape == .none) return;

        const is_named = state.stage == .next and cursor.current == .equal;
        if (is_named) return;

        cursor.enclose(state.argument, .type);
    }

    fn is_literal_ahead(parser: *const Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        return switch (cursor.current orelse return false) {
            .brace_open, .character, .float, .number, .text => true,
            .identifier => blk: {
                if (cursor.is_second_half) break :blk false;
                if (cursor.raw_kind() != .identifier) break :blk true;
                if (cursor.expression_level < 0) break :blk false;
                break :blk cursor.peek(0) == .brace_open;
            },
            else => false,
        };
    }

    fn index_resume(parser: *Parser, state: *Index) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.allow_range = cursor.allow_range;
                state.open = cursor.span();
                state.stage = .first;
                cursor.allow_range = false;
                cursor.expression_level += 1;
                cursor.next();

                if (cursor.current == .bracket_close) {
                    cursor.report(.index_missing);
                    cursor.next();
                    cursor.allow_range = state.allow_range;
                    parser.value = .empty;

                    return .returned;
                }

                if (is_index_separator(cursor.current)) {
                    parser.value = .empty;
                } else {
                    if (parser.expression_start(&.{}) == .called) return .called;
                }

                continue :stage .first;
            },
            .first => {
                state.has_first = parser.value.shape != .none;
                state.stage = .second;
                parser.value = .empty;

                if (parser.index_separator(state) == .called) return .called;

                continue :stage .second;
            },
            .second => {
                cursor.allow_range = state.allow_range;
                cursor.expression_level -= 1;
                cursor.expect(.bracket_close);

                if (state.separator == .comma) {
                    const has_second = parser.value.shape != .none;
                    const is_whole = state.has_first and has_second;

                    if (!is_whole) cursor.report_at(state.open, .column_index_missing);
                }

                const is_slice = if (state.separator) |kind| kind != .comma else false;

                parser.value = .of(if (is_slice) .bad else .other, state.open, cursor.here());

                return .returned;
            },
        }
    }

    fn index_separator(parser: *Parser, state: *Index) Resumed {
        assert(state.stage == .second);
        assert(state.separator == null);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse return .continued;

        switch (kind) {
            .colon, .comma => {},
            .dot_dot, .dot_dot_equal, .dot_dot_less => cursor.report(.index_colon_expected),
            else => return .continued,
        }

        state.separator = kind;
        cursor.next();

        switch (cursor.current orelse .bracket_close) {
            .bracket_close => return .continued,
            else => return parser.expression_start(&.{}),
        }
    }

    fn literal_value_resume(parser: *Parser, state: *LiteralValue) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.expect(.brace_open);
                state.allow_range = cursor.allow_range;
                state.level = cursor.expression_level;
                cursor.expression_level = 0;

                continue :stage .element;
            },
            .element => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .finish,
                    else => {},
                }

                cursor.allow_range = true;
                state.field = cursor.here();
                state.stage = .key;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .key;
            },
            .key => {
                cursor.allow_range = state.allow_range;

                if (cursor.current != .equal) continue :stage .value;

                cursor.next();
                cursor.allow_range = true;
                state.stage = .value;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .value;
            },
            .value => {
                cursor.allow_range = state.allow_range;

                if (!state.is_flat) cursor.enclose(state.field, .struct_field);
                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .element;

                return .continued;
            },
            .finish => {
                cursor.expression_level = state.level;
                cursor.expect_closing(.brace_close);

                if (state.head) |head| {
                    cursor.events.finish();
                    parser.value = .of(.compound_literal, head, state.origin);
                }

                return .returned;
            },
        }
    }

    fn list_start(parser: *Parser, options: *const ListOptions) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const item: ExpressionOptions = .{
            .is_declared = options.is_declared,
            .is_left = options.is_left,
        };

        parser.list = .empty;

        if (parser.leaf_ends(&item)) {
            parser.leaf();

            if (parser.cursor.current != .comma) {
                parser.list = .{ .count = 1, .first = parser.value };

                return .continued;
            }

            return parser.call(&.{ .expression_list = .{
                .allow_newline = parser.cursor.allow_newline,
                .is_declared = options.is_declared,
                .is_left = options.is_left,
                .stage = .item,
            } });
        }

        return parser.call(&.{ .expression_list = .{
            .is_declared = options.is_declared,
            .is_left = options.is_left,
        } });
    }

    fn expression_list_resume(parser: *Parser, state: *ExpressionList) Resumed {
        assert(parser.task_count > 0);
        assert(state.count <= parser.cursor.count());

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            state.allow_newline = cursor.allow_newline;
            state.stage = .item;
            cursor.allow_newline = true;

            const started = parser.expression_start(&.{
                .is_declared = state.is_declared,
                .is_left = state.is_left,
            });

            if (started == .called) return .called;
        }

        for (0..cursor.count() + 1) |_| {
            if (state.count == 0) state.first = parser.value;

            state.count += 1;

            if (cursor.current != .comma) break;
            if (state.count == 1) parser.settle(&state.first);

            cursor.allow_newline = true;
            cursor.next();

            if (parser.expression_start(&.{ .is_left = state.is_left }) == .called) return .called;
        }

        cursor.allow_newline = state.allow_newline;
        parser.list = .{ .count = state.count, .first = state.first };

        return .returned;
    }

    fn record_resume(parser: *Parser, state: *Record) Resumed {
        assert(parser.task_count > 0);
        assert(state.kind.is_node());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => return parser.record_open(state),
            .parameters => {
                parser.record_parameters_finish(state);

                continue :stage .tags_start;
            },
            .tags_start => {
                state.level = cursor.expression_level;

                if (state.kind == .struct_type) cursor.expression_level = -1;

                continue :stage .tag;
            },
            .tag => {
                state.stage = .tag;

                if (cursor.current == .hash) return parser.record_tag(state);

                cursor.expression_level = state.level;
                parser.record_tags_check(state);
                state.stage = .body;

                if (parser.condition_start(state) == .called) return .called;

                continue :stage .body;
            },
            .tag_value => {
                if (parser.value.shape != .none) state.tags.insert(state.tag);

                state.stage = .tag;

                return .continued;
            },
            .body => return parser.record_body(state),
            .variant => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .finish,
                    else => {},
                }

                state.stage = .separator;

                if (parser.type_start(&.{}) == .called) return .called;

                continue :stage .separator;
            },
            .separator => {
                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .variant;

                return .continued;
            },
            .finish => {
                parser.record_finish(state);

                return .returned;
            },
        }
    }

    fn record_body(parser: *Parser, state: *Record) Resumed {
        assert(state.stage == .body);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        parser.condition_finish(state);
        _ = cursor.skip_newline_before_body();
        cursor.expect_after(.brace_open);

        if (state.kind == .struct_type) {
            state.stage = .finish;

            return parser.call(&.{ .field_list = .{ .form = .structure } });
        }

        state.stage = .variant;

        return .continued;
    }

    fn record_finish(parser: *Parser, state: *Record) void {
        assert(state.head.length > 0);
        assert(state.kind.is_node());

        parser.cursor.expect_closing_brace();
        state.mixed.report(&parser.cursor);
        parser.value = .of(.literal_type, state.head, state.origin);
        parser.value.wrapper = state.kind;
    }

    fn record_open(parser: *Parser, state: *Record) Resumed {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.stage = .tags_start;
        cursor.next();

        if (cursor.current != .paren_open) return .continued;

        cursor.events.start(.polymorphic_parameters);
        cursor.next();
        state.list_head = cursor.span();
        state.stage = .parameters;

        return parser.call(&.{ .field_list = .{ .form = .record } });
    }

    fn record_parameters_finish(parser: *Parser, state: *Record) void {
        assert(state.stage == .parameters);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (parser.fields.name_count == 0) {
            cursor.report_at(state.list_head, .polymorphic_parameter_missing);
        } else {
            state.mixed = parser.fields.mixed;
        }

        cursor.expect_after(.paren_close);
        cursor.events.finish();
    }

    fn record_tag(parser: *Parser, state: *Record) Resumed {
        assert(parser.cursor.current == .hash);
        assert(state.stage == .tag);

        const cursor = &parser.cursor;
        const tag = parser.tag_open();
        const is_struct = state.kind == .struct_type;

        const held: ?validate.RecordTag = blk: {
            if (!tag.is_named) break :blk null;

            const spelling = tag.name.text(cursor.source);
            if (is_struct) break :blk validate.struct_tag_of(spelling);
            break :blk validate.union_tag_of(spelling);
        };

        cursor.expect_after(.identifier);
        cursor.events.finish();

        const kind = held orelse {
            if (tag.is_named) {
                cursor.report_at(
                    tag.name,
                    if (is_struct) .struct_tag_unknown else .union_tag_unknown,
                );
            }

            return .continued;
        };

        if (state.tags.contains(kind)) {
            cursor.report_at(
                tag.name,
                if (is_struct) .struct_tag_repeated else .union_tag_repeated,
            );
        }

        if (kind.has_value()) {
            state.stage = .tag_value;
            state.tag = kind;

            const started = parser.expression_start(&.{ .is_left = true });

            return if (started == .called) .called else .continued;
        }

        state.tags.insert(kind);

        return .continued;
    }

    fn record_tags_check(parser: *Parser, state: *const Record) void {
        assert(state.stage == .tag);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (state.tags.supersetOf(.initMany(&.{ .all_or_none, .raw_union }))) {
            cursor.report_at(state.head, .struct_tag_conflict);
        }

        if (state.tags.supersetOf(.initMany(&.{ .no_nil, .shared_nil }))) {
            cursor.report(.union_tag_conflict);
        }

        if (state.tags.contains(.maybe)) cursor.report(.union_tag_maybe);
    }

    fn condition_start(parser: *Parser, state: *Record) Resumed {
        assert(state.stage == .body);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        _ = cursor.skip_newline_before_body();
        state.has_condition = cursor.current == .where_keyword;

        if (!state.has_condition) return .continued;

        state.level = cursor.expression_level;
        cursor.events.start(.where_clause);
        cursor.next();
        cursor.expression_level = -1;

        return parser.list_start(&.{});
    }

    fn condition_finish(parser: *Parser, state: *const Record) void {
        assert(state.stage == .body);
        assert(parser.task_count > 0);

        if (!state.has_condition) return;

        parser.cursor.expression_level = state.level;
        parser.cursor.events.finish();
    }

    fn enumeration_resume(parser: *Parser, state: *Enumeration) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.next();
                state.allow_range = cursor.allow_range;
                state.stage = .body;

                if (cursor.current != .brace_open) {
                    if (parser.type_start(&.{}) == .called) return .called;
                }

                continue :stage .body;
            },
            .body => {
                _ = cursor.skip_newline_before_body();
                cursor.expect(.brace_open);

                continue :stage .name;
            },
            .name => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .finish,
                    else => {},
                }

                cursor.allow_range = true;
                state.stage = .value;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .value;
            },
            .value => {
                state.stage = .next;
                parser.names_settle(parser.value.origin);

                if (cursor.current == .equal) {
                    cursor.next();

                    if (parser.expression_start(&.{}) == .called) return .called;
                }

                continue :stage .next;
            },
            .next => {
                cursor.allow_range = state.allow_range;

                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .name;

                return .continued;
            },
            .finish => {
                cursor.expect_closing_brace();
                parser.value = .of(.literal_type, state.head, state.origin);
                parser.value.wrapper = .enum_type;

                return .returned;
            },
        }
    }

    fn bit_field_resume(parser: *Parser, state: *BitField) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.next();
                state.level = cursor.expression_level;
                state.stage = .body;
                cursor.expression_level = -1;

                if (parser.type_start(&.{ .is_optional = true }) == .called) return .called;

                continue :stage .body;
            },
            .body => {
                if (parser.value.shape == .none) {
                    const head = cursor.span();

                    cursor.next();
                    cursor.report_at(head, .bit_field_type_missing);
                }

                _ = cursor.skip_newline_before_body();
                cursor.expect_after(.brace_open);

                continue :stage .name;
            },
            .name => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .finish,
                    else => {},
                }

                parser.bit_field_names();
                state.stage = .size;

                if (parser.type_start(&.{}) == .called) return .called;

                continue :stage .size;
            },
            .size => {
                cursor.expect(.bar);
                state.stage = .next;

                if (parser.expression_start(&.{ .is_left = true }) == .called) return .called;

                continue :stage .next;
            },
            .next => {
                if (cursor.current == .text) cursor.leaf(.string);
                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .name;

                return .continued;
            },
            .finish => {
                cursor.expect_closing_brace();
                cursor.expression_level = state.level;
                parser.value = .of(.other, state.head, state.origin);
                parser.value.wrapper = .bit_field_type;

                return .returned;
            },
        }
    }

    fn bit_field_names(parser: *Parser) void {
        assert(parser.cursor.current != null);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        parser.name();

        var is_repeated = false;

        for (0..cursor.count() + 1) |_| {
            if (!cursor.allow(.comma)) break;

            const head = cursor.span();

            parser.name();

            if (!is_repeated) cursor.report_at(head, .bit_field_name_repeated);

            is_repeated = true;
        }

        cursor.expect(.colon);
    }

    fn procedure_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .proc_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        if (cursor.peek(0) == .brace_open) return parser.procedure_group_start();

        const origin = cursor.here();

        cursor.events.start(.procedure);
        cursor.next();

        if (cursor.current == .text) {
            if (!validate.is_calling_convention(cursor.text())) {
                cursor.report(.calling_convention_unknown);
            }

            cursor.leaf(.calling_convention);
        }

        return parser.call(&.{ .procedure = .{ .head = head, .origin = origin } });
    }

    fn procedure_group_start(parser: *Parser) Resumed {
        assert(parser.cursor.current != null);
        assert(parser.cursor.peek(0) == .brace_open);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const origin = cursor.events.checkpoint();

        cursor.next();
        cursor.next();

        return parser.call(&.{ .procedure_group = .{ .head = head, .origin = origin } });
    }

    fn procedure_resume(parser: *Parser, state: *Procedure) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => return parser.procedure_open(state),
            .parameters => {
                _ = cursor.allow(.newline);
                cursor.expression_level -= 1;
                cursor.expect_after(.paren_close);
                cursor.events.finish();

                state.stage = if (parser.results_listed()) .results else .condition;

                if (parser.results_start() == .called) return .called;

                continue :stage .condition;
            },
            .results => {
                parser.results_finish();

                continue :stage .condition;
            },
            .condition => {
                state.stage = .tags;
                _ = cursor.skip_newline_before_body();

                if (cursor.current == .where_keyword) {
                    state.condition = cursor.span();
                    state.level = cursor.expression_level;
                    cursor.events.start(.where_clause);
                    cursor.next();
                    cursor.expression_level = -1;

                    if (parser.list_start(&.{}) == .called) return .called;
                }

                continue :stage .tags;
            },
            .tags => {
                if (state.condition != null) {
                    cursor.expression_level = state.level;
                    cursor.events.finish();
                }

                state.has_tags = parser.procedure_tags();

                return parser.procedure_body(state);
            },
            .body => {
                cursor.is_in_procedure = state.is_in_procedure;
                parser.procedure_finish(state, .procedure_literal);

                return .returned;
            },
            .body_do => {
                cursor.is_in_procedure = state.is_in_procedure;
                parser.scope = state.outer;
                parser.body_check();
                cursor.report_at(parser.statement.head, .do_procedure_body);
                parser.procedure_finish(state, .procedure_literal);

                return .returned;
            },
        }
    }

    fn procedure_open(parser: *Parser, state: *Procedure) Resumed {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.events.start(.parameters);
        cursor.expect(.paren_open);
        cursor.expression_level += 1;
        state.stage = .parameters;

        return parser.call(&.{ .field_list = .{ .form = .parameters } });
    }

    fn results_listed(parser: *const Parser) bool {
        assert(parser.task_count > 0);

        if (parser.cursor.current != .arrow) return false;
        return parser.cursor.peek(0) == .paren_open;
    }

    fn results_start(parser: *Parser) Resumed {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (!cursor.allow(.arrow)) return .continued;

        switch (cursor.current orelse .newline) {
            .bang => {
                cursor.events.start(.type);
                cursor.leaf(.empty_type);
                cursor.events.finish();

                return .continued;
            },
            .paren_open => {
                cursor.events.start(.type);
                cursor.events.start(.tuple_type);
                cursor.next();

                return parser.call(&.{ .field_list = .{ .form = .results } });
            },
            else => return parser.type_start(&.{}),
        }
    }

    fn results_finish(parser: *Parser) void {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        _ = cursor.allow(.newline);
        cursor.expect_after(.paren_close);
        cursor.events.finish();
        cursor.events.finish();
    }

    fn procedure_tags(parser: *Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        var held: std.EnumSet(validate.ProcedureTag) = .empty;

        for (0..cursor.count() + 1) |_| {
            if (cursor.current != .hash) break;

            const tag = parser.tag_open();
            const spelling = tag.name.text(cursor.source);
            const kind = if (tag.is_named) validate.procedure_tag_of(spelling) else null;

            parser.tag_close();

            if (kind) |found| {
                if (held.contains(found)) cursor.report_at(tag.head, .procedure_tag_repeated);

                held.insert(found);
            } else {
                cursor.report_at(tag.head, .procedure_tag_unknown);
            }
        }

        if (held.supersetOf(.initMany(&.{ .bounds_check, .no_bounds_check }))) {
            cursor.report(.directive_conflict_bounds);
        }

        if (held.supersetOf(.initMany(&.{ .no_type_assert, .type_assert }))) {
            cursor.report(.directive_conflict_type);
        }

        if (held.contains(.require_results)) {
            cursor.report(.procedure_require_results);
            held.remove(.require_results);
        }

        return !held.eql(.empty);
    }

    fn procedure_body(parser: *Parser, state: *Procedure) Resumed {
        assert(state.stage == .tags);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (cursor.allow_type) {
            if (cursor.expression_level < 0) {
                parser.procedure_type_finish(state);

                return .returned;
            }
        }

        _ = cursor.skip_newline_before_body();
        state.is_in_procedure = cursor.is_in_procedure;

        switch (cursor.current orelse .newline) {
            .brace_open => {
                cursor.is_in_procedure = true;
                state.stage = .body;

                return parser.call(&.{ .block = .{
                    .head = cursor.span(),
                    .scope = .body,
                } });
            },
            .do_keyword => {
                cursor.next();
                cursor.is_in_procedure = true;
                state.outer = parser.scope;
                state.stage = .body_do;
                parser.scope = .body;

                return parser.statement_start(&.{});
            },
            .minus_minus_minus => {
                cursor.leaf(.uninitialized);

                if (state.condition) |held| {
                    cursor.report_at(held, .procedure_undefined_where);
                }

                parser.procedure_finish(state, .procedure_literal);
            },
            else => parser.procedure_type_finish(state),
        }

        return .returned;
    }

    fn procedure_type_finish(parser: *Parser, state: *const Procedure) void {
        assert(state.stage == .tags);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (state.has_tags) cursor.report_at(state.head, .procedure_type_tag);
        if (state.condition) |held| cursor.report_at(held, .procedure_type_where);

        cursor.events.rename(state.origin, .procedure_type);
        parser.procedure_finish(state, .procedure_type);
    }

    fn procedure_finish(parser: *Parser, state: *const Procedure, shape: Shape) void {
        assert(shape != .none);
        assert(parser.task_count > 0);

        parser.cursor.events.finish();
        parser.value = .of(shape, state.head, state.origin);
    }

    fn procedure_group_resume(parser: *Parser, state: *ProcedureGroup) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .item => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .finish,
                    else => {},
                }

                state.count += 1;
                state.stage = .next;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .next;
            },
            .next => {
                if (cursor.current == .where_keyword) {
                    if (parser.member_condition_start(state) == .called) return .called;

                    continue :stage .condition;
                }

                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .item;

                return .continued;
            },
            .condition => {
                cursor.events.finish();

                if (state.value.shape == .none) {
                    cursor.report_at(state.operator, .binary_left_missing);
                }

                if (parser.value.shape == .none) {
                    cursor.report_at(state.operator, .binary_right_missing);
                }

                parser.branch_check(&state.value);
                parser.branch_check(&parser.value);

                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .item;

                return .continued;
            },
            .finish => {
                cursor.expect(.brace_close);

                if (state.count == 0) cursor.report_at(state.head, .procedure_group_empty);

                parser.value = .of(.other, state.head, state.origin);
                parser.value.wrapper = .procedure_group;

                return .returned;
            },
        }
    }

    fn member_condition_start(parser: *Parser, state: *ProcedureGroup) Resumed {
        assert(state.stage == .next);
        assert(parser.cursor.current == .where_keyword);

        const cursor = &parser.cursor;

        state.operator = cursor.span();
        state.stage = .condition;
        state.value = parser.value;
        cursor.events.start(.where_clause);
        cursor.next();

        return parser.expression_start(&.{});
    }

    fn field_list_resume(parser: *Parser, state: *FieldList) Resumed {
        assert(parser.task_count > 0);
        assert(state.invalid.count <= NameSpans.count_max);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                parser.field_list_open(state);

                continue :stage .entry;
            },
            .entry => {
                if (parser.is_entries_end(state)) continue :stage .entries_end;

                state.stage = .entry_type;

                if (parser.entry_start(state) == .called) return .called;

                continue :stage .entry_type;
            },
            .entry_type => {
                if (!state.is_named) parser.entry_finish(state);
                if (!cursor.allow_field_separator()) continue :stage .entries_end;

                state.stage = .entry;

                return .continued;
            },
            .entries_end => {
                if (cursor.current == .colon) {
                    parser.names_convert(state);

                    continue :stage .colon;
                }

                parser.prefixes_check(state, state.prefixes_all);

                continue :stage .finish;
            },
            .names => {
                if (parser.is_names_end(state)) continue :stage .finish;

                parser.names(state);

                continue :stage .colon;
            },
            .colon => {
                if (parser.field_colon(state) == .called) return .called;

                continue :stage .type;
            },
            .type => {
                if (parser.field_value_start(state) == .called) return .called;

                continue :stage .value;
            },
            .value => {
                parser.field_finish(state);

                if (!cursor.allow_field_separator()) continue :stage .finish;

                state.stage = .names;

                return .continued;
            },
            .finish => return parser.field_list_finish(state),
        }
    }

    fn field_list_open(parser: *Parser, state: *FieldList) void {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.allow_newline = cursor.allow_newline;
        state.is_named = cursor.names_ahead();
        cursor.allow_newline = true;
    }

    fn field_list_finish(parser: *Parser, state: *const FieldList) Resumed {
        assert(state.invalid.count <= NameSpans.count_max);
        assert(parser.task_count > 0);

        parser.cursor.allow_newline = state.allow_newline;
        parser.fields = .{ .mixed = state.mixed, .name_count = state.name_total };

        return .returned;
    }

    fn is_entries_end(parser: *const Parser, state: *const FieldList) bool {
        assert(state.form.closer().is_token());
        assert(parser.task_count > 0);

        const kind = parser.cursor.current orelse return true;

        return kind == .colon or kind == state.form.closer();
    }

    fn is_names_end(parser: *const Parser, state: *const FieldList) bool {
        assert(state.form.closer().is_token());
        assert(parser.task_count > 0);

        const kind = parser.cursor.current orelse return true;

        return switch (kind) {
            .newline, .semicolon => true,
            else => kind == state.form.closer(),
        };
    }

    fn field_colon(parser: *Parser, state: *FieldList) Resumed {
        assert(state.invalid.count <= NameSpans.count_max);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        parser.prefixes_check(state, state.prefixes);
        state.stage = .type;
        state.type_form = .plain;
        cursor.expect_after(.colon);
        state.has_type = cursor.current != .equal;

        return if (state.has_type) parser.field_type_start(state) else .continued;
    }

    fn field_value_start(parser: *Parser, state: *FieldList) Resumed {
        assert(state.stage == .type);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (state.has_type) parser.field_type_finish(state);

        state.has_value = cursor.current == .equal;
        state.stage = .value;

        if (!state.has_value) return .continued;

        state.variadic_type = parser.value.head;
        cursor.next();

        return parser.expression_start(&.{});
    }

    fn entry_start(parser: *Parser, state: *FieldList) Resumed {
        assert(state.stage == .entry_type);
        assert(parser.cursor.current != null);

        const origin = parser.entry_open();
        const prefixes = parser.prefixes_parse();

        if (state.name_count == 0) state.prefixes = prefixes;

        state.prefixes_all = state.prefixes_all.unionWith(prefixes);

        if (!state.is_named) {
            state.entry = origin;

            return parser.field_type_start(state);
        }

        if (state.name_count == 0) state.entry = origin;
        if (state.form == .results) state.entry = origin;

        const cursor = &parser.cursor;
        const head = cursor.span();
        const is_polymorphic = cursor.current == .dollar;
        const is_allowed = state.form.has_polymorphic();
        const level = cursor.expression_level;

        cursor.expression_level = -1;

        if (is_polymorphic) parser.name_polymorphic() else parser.name();

        cursor.expression_level = level;

        if (is_polymorphic) {
            if (!is_allowed) state.invalid.push(head, .field_name_polymorphic);
        }

        state.name_add(head, is_polymorphic and is_allowed);

        return .continued;
    }

    fn entry_open(parser: *Parser) Checkpoint {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        return switch (cursor.current orelse .dollar) {
            .dollar, .using_keyword => cursor.events.checkpoint(),
            else => cursor.here(),
        };
    }

    fn entry_finish(parser: *Parser, state: *FieldList) void {
        assert(state.stage == .entry_type);
        assert(!state.is_named);

        const cursor = &parser.cursor;

        parser.field_type_finish(state);

        const value = parser.value;
        const is_variadic = state.type_form == .variadic;

        if (state.has_variadic) {
            cursor.report_at(
                value.head,
                if (is_variadic) .parameter_ellipsis_repeated else .parameter_ellipsis_trailing,
            );
        }

        if (is_variadic) state.has_variadic = true;

        const tag = parser.entry_fault(state);

        if (tag != .none) state.invalid.push(value.head, tag);

        state.name_add(value.head, value.shape == .polymorphic and tag == .none);

        switch (state.form) {
            .asm_template, .parameters => cursor.enclose(state.entry, .parameter),
            .record, .results => {},
            .structure => cursor.enclose(state.entry, .field),
        }
    }

    fn entry_fault(parser: *const Parser, state: *const FieldList) Tag {
        assert(state.stage == .entry_type);
        assert(parser.value.shape != .none);

        if (state.type_form != .plain) return .field_name_expected;

        return switch (parser.value.shape) {
            .bad, .identifier => .none,
            .context => .field_name_keyword,
            .polymorphic => blk: {
                if (!state.form.has_polymorphic()) break :blk .field_name_polymorphic;
                break :blk if (parser.value.is_specialized) .field_name_specialized else .none;
            },
            else => .field_name_expected,
        };
    }

    fn name_polymorphic(parser: *Parser) void {
        assert(parser.cursor.current == .dollar);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.next();

        const head = cursor.span();
        const is_blank = if (cursor.current == .identifier) is_blank_name(cursor.text()) else false;

        parser.name();

        if (is_blank) cursor.report_at(head, .polymorphic_name_blank);
    }

    fn names_convert(parser: *Parser, state: *FieldList) void {
        assert(state.stage != .names);
        assert(parser.cursor.current == .colon);

        const cursor = &parser.cursor;
        const previous = cursor.previous;

        if (previous.kind == .comma) {
            cursor.report_at(
                .{ .length = previous.end - previous.offset, .offset = previous.offset },
                .comma_before_colon,
            );
        }

        state.invalid.report(cursor);

        if (state.name_count == 0) cursor.report(.field_empty);
        if (!state.is_named) state.entry = cursor.events.checkpoint();

        parser.names_finish(state);
    }

    fn names_finish(parser: *Parser, state: *FieldList) void {
        assert(parser.task_count > 0);
        assert(state.name_total <= parser.cursor.count());

        state.name_total += state.name_count;

        const head = state.mixture orelse return;

        parser.cursor.report_at(head, .field_names_mixed);
    }

    fn names(parser: *Parser, state: *FieldList) void {
        assert(parser.cursor.current != null);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.entry = parser.entry_open();
        state.has_polymorphic = false;
        state.mixture = null;
        state.name_count = 0;
        state.prefixes = parser.prefixes_parse();

        for (0..cursor.count() + 1) |_| {
            if (state.form == .results) state.entry = cursor.here();

            const head = cursor.span();
            const is_dollar = cursor.current == .dollar;
            const is_polymorphic = is_dollar and state.form.has_polymorphic();

            if (is_polymorphic) parser.name_polymorphic() else parser.name();

            state.name_add(head, is_polymorphic);

            if (!cursor.allow(.comma)) break;
        }

        parser.names_finish(state);
    }

    fn prefixes_parse(parser: *Parser) Prefixes {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        var found: Prefixes = .empty;
        var is_repeated = false;

        for (0..cursor.count() + 1) |_| {
            const held: validate.FieldPrefix = switch (cursor.current orelse break) {
                .hash => blk: {
                    const spelling = cursor.name_ahead() orelse "";
                    if (validate.is_type_opener_directive(spelling)) break;
                    break :blk parser.prefix_directive() orelse continue;
                },
                .using_keyword => blk: {
                    cursor.next();

                    break :blk .using;
                },
                else => break,
            };

            if (found.contains(held)) is_repeated = true;

            found.insert(held);
        }

        if (is_repeated) cursor.report(.field_directive_repeated);

        return found;
    }

    fn prefix_directive(parser: *Parser) ?validate.FieldPrefix {
        assert(parser.cursor.current == .hash);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const tag = parser.tag_open();
        const spelling = tag.name.text(cursor.source);
        const held = if (tag.is_named) validate.field_prefix_of(spelling) else null;

        if (held == null) cursor.report(.field_directive_unknown);

        cursor.next();
        cursor.events.finish();

        return held;
    }

    fn prefixes_check(parser: *Parser, state: *const FieldList, held: Prefixes) void {
        assert(parser.task_count > 0);
        assert(state.prefixes_all.supersetOf(held) or state.stage != .entry_type);

        const cursor = &parser.cursor;

        if (held.contains(.using)) {
            if (state.name_count > 1) cursor.report(.using_name_repeated);
        }

        if (!held.subsetOf(state.form.prefixes())) cursor.report(.field_prefix_disallowed);
    }

    fn field_type_start(parser: *Parser, state: *FieldList) Resumed {
        assert(parser.task_count > 0);
        assert(state.stage == .entry_type or state.stage == .type);

        const cursor = &parser.cursor;

        state.type_form = .plain;
        state.type_head = cursor.span();
        state.type_origin = cursor.here();

        switch (cursor.current orelse .newline) {
            .dollar => {
                const is_flat = state.stage == .entry_type and state.form == .parameters;

                if (is_flat) {
                    return parser.type_start(&.{ .is_wrapped = false, .mode = .parameter });
                }
            },
            .dot_dot => {
                if (state.form.is_signature()) {
                    state.type_form = .variadic;
                    cursor.events.start(.type);
                    cursor.events.start(.variadic_type);
                    cursor.next();

                    return parser.type_start(&.{ .is_optional = true });
                }
            },
            .typeid_keyword => {
                if (state.form.has_polymorphic()) {
                    cursor.events.start(.type);
                    parser.leaf();
                    cursor.events.finish();

                    if (cursor.current != .slash) return .continued;

                    state.type_form = .specialized;
                    cursor.next();
                }
            },
            else => {},
        }

        return parser.type_start(&.{});
    }

    fn field_type_finish(parser: *Parser, state: *const FieldList) void {
        assert(parser.task_count > 0);
        assert(state.stage == .entry_type or state.stage == .type);

        const cursor = &parser.cursor;

        switch (state.type_form) {
            .plain => return,
            .specialized => {
                cursor.enclose(state.type_origin, .specialized_type);
                cursor.enclose(state.type_origin, .type);

                if (state.stage == .type) {
                    const is_checked = state.form.is_signature() and !state.has_polymorphic;

                    if (is_checked) cursor.report_at(state.type_head, .typeid_specialized);
                }
            },
            .variadic => {
                if (parser.value.shape == .none) {
                    cursor.report_at(state.type_head, .parameter_ellipsis_type);
                }

                cursor.events.finish();
                cursor.events.finish();
            },
        }

        parser.value = .of(.other, state.type_head, state.type_origin);
    }

    fn field_finish(parser: *Parser, state: *FieldList) void {
        assert(state.stage == .value);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        var has_default = false;

        if (state.has_value) {
            const is_default_allowed = state.form.has_default();

            has_default = is_default_allowed and parser.value.shape != .none;

            if (!is_default_allowed) cursor.report(.parameter_default_disallowed);

            if (has_default) {
                if (state.name_count > 1) cursor.report(.parameter_default_repeated);
            }
        }

        parser.variadic_check(state, has_default);

        const is_tagged = state.has_type and !has_default and cursor.current == .text;

        if (is_tagged) {
            if (state.form != .structure) cursor.report(.field_tag_disallowed);

            cursor.leaf(.string);
        }

        const is_default = state.has_value and !state.has_type;

        switch (state.form) {
            .asm_template, .parameters => cursor.enclose(
                state.entry,
                if (is_default) .default_parameter else .parameter,
            ),
            .record => {},
            .results => cursor.enclose(
                state.entry,
                if (is_default) .default_type else .named_type,
            ),
            .structure => cursor.enclose(state.entry, .field),
        }
    }

    fn variadic_check(parser: *Parser, state: *FieldList, has_default: bool) void {
        assert(state.stage == .value);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (state.type_form == .variadic) {
            if (state.has_variadic) {
                cursor.report_at(state.type_head, .parameter_ellipsis_repeated);
            }

            if (state.name_count != 1) {
                cursor.report_at(state.type_head, .parameter_ellipsis_names);
            }

            state.has_variadic = true;

            return;
        }

        if (!state.has_variadic) return;
        if (!has_default) cursor.report(.parameter_ellipsis_trailing);
    }

    fn is_outside(parser: *const Parser) bool {
        assert(parser.cursor.position <= parser.cursor.count());

        if (parser.cursor.is_in_procedure) return false;
        return !parser.cursor.is_muted;
    }

    fn statement_bad(parser: *Parser, head: Span) void {
        assert(head.end() <= parser.cursor.source.len);

        parser.statement = .{ .form = .bad, .head = head };
    }

    fn stuck(parser: *Parser, tag: Tag) Resumed {
        assert(tag != .none);
        assert(!parser.cursor.is_muted);

        parser.cursor.report(tag);
        parser.statement_bad(parser.cursor.span());
        parser.stuck_position = parser.cursor.position;

        return .continued;
    }

    fn is_stuck(parser: *const Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        if (parser.stuck_position != cursor.position) return false;

        return switch (cursor.current orelse return false) {
            .brace_open,
            .comment_tag,
            .defer_keyword,
            .for_keyword,
            .if_keyword,
            .switch_keyword,
            => true,
            else => false,
        };
    }

    fn terminate(parser: *Parser) void {
        assert(parser.statement.form != .none);
        assert(parser.statement.terminator_count <= Statement.terminator_count_max);

        for (0..parser.statement.terminator_count) |_| {
            parser.cursor.expect_semicolon();
        }

        parser.statement.terminator_count = 0;
    }

    fn statement_start(parser: *Parser, options: *const StatementOptions) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        return switch (cursor.current orelse return parser.statement_unexpected()) {
            .ampersand,
            .asm_keyword,
            .bang,
            .caret,
            .character,
            .context_keyword,
            .float,
            .identifier,
            .minus,
            .minus_minus,
            .number,
            .paren_open,
            .plus,
            .plus_plus,
            .proc_keyword,
            .star,
            .text,
            .tilde,
            => parser.call(&.{ .simple = .{ .allows_label = true, .origin = options.origin } }),
            .at => parser.attribute_start(.{ .origin = null }),
            .brace_open => parser.block_start(.body),
            .break_keyword, .continue_keyword, .fallthrough_keyword => parser.branch(),
            .comment_tag => parser.file_tag_stray(),
            .defer_keyword => parser.defer_start(),
            .else_keyword => parser.else_start(),
            .for_keyword => parser.for_start(),
            .foreign_keyword => parser.foreign_start(options.origin),
            .hash => parser.directive_statement_start(options),
            .if_keyword => parser.if_start(false),
            .import_keyword => parser.import(&.{ .origin = options.origin }),
            .newline, .semicolon => parser.statement_empty(),
            .package_keyword => parser.package_stray(),
            .return_keyword => parser.return_start(),
            .switch_keyword => parser.switch_start(),
            .using_keyword => parser.using_start(options.origin),
            .when_keyword => parser.if_start(true),
            else => parser.statement_unexpected(),
        };
    }

    fn statement_unexpected(parser: *Parser) Resumed {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.report(.statement_expected);
        cursor.recover();
        parser.statement_bad(head);

        return .continued;
    }

    fn statement_empty(parser: *Parser) Resumed {
        assert(parser.cursor.at_separator());
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const is_line = cursor.current == .newline;
        const form: Form = if (is_line) .empty_line else .empty_semicolon;

        cursor.next();
        parser.statement = .{ .form = form, .head = head };

        return .continued;
    }

    fn file_tag_stray(parser: *Parser) Resumed {
        assert(parser.cursor.current == .comment_tag);
        assert(parser.task_count > 0);

        if (!parser.cursor.is_muted) return parser.stuck(.file_tag_misplaced);

        parser.statement_bad(parser.cursor.span());
        parser.cursor.next();

        return .continued;
    }

    fn package_stray(parser: *Parser) Resumed {
        assert(parser.cursor.current == .package_keyword);
        assert(parser.task_count > 0);

        if (!parser.cursor.is_muted) return parser.statement_unexpected();

        parser.statement_bad(parser.cursor.span());
        parser.package_clause();

        return .continued;
    }

    fn branch(parser: *Parser) Resumed {
        assert(parser.cursor.current != null);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const kind = cursor.current.?;

        cursor.events.start(switch (kind) {
            .break_keyword => .break_statement,
            .continue_keyword => .continue_statement,
            else => .fallthrough_statement,
        });

        cursor.next();

        if (kind != .fallthrough_keyword) {
            if (cursor.current == .identifier) parser.name();
        }

        cursor.events.finish();
        parser.statement = .{ .form = .branch, .head = head, .terminator_count = 1 };

        return .continued;
    }

    fn block_start(parser: *Parser, scope: Scope) Resumed {
        assert(scope != .file);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        _ = cursor.skip_newline_before_body();

        if (scope == .body) {
            if (parser.is_outside()) return parser.stuck(.block_at_file_scope);
        }

        return parser.call(&.{ .block = .{
            .head = cursor.span(),
            .scope = if (scope == .when_other) .body else scope,
        } });
    }

    fn block_resume(parser: *Parser, state: *Block) Resumed {
        assert(parser.task_count > 0);
        assert(state.scope != .when_other);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.outer = parser.scope;
                state.stage = .next;
                parser.scope = state.scope;

                return if (parser.block_open(state) == .called) .called else .continued;
            },
            .condition => {
                cursor.allow_in = state.allow_in;
                cursor.allow_range = state.allow_range;
                cursor.expect(.colon);

                continue :stage .next;
            },
            .next => {
                if (parser.block_ends(state.scope)) {
                    parser.block_close(state);

                    return .returned;
                }

                if (parser.is_stuck()) cursor.is_muted = true;

                state.stage = .statement;

                if (parser.statement_start(&.{}) == .called) return .called;

                continue :stage .statement;
            },
            .statement => {
                parser.statement_finish();
                state.stage = .next;

                return .continued;
            },
        }
    }

    fn block_open(parser: *Parser, state: *Block) Resumed {
        assert(state.stage == .next);
        assert(parser.scope == state.scope);

        const cursor = &parser.cursor;

        switch (state.scope) {
            .body, .file_when => {
                state.level = cursor.expression_level;
                cursor.events.start(.block);
                cursor.expression_level = 0;
                cursor.expect(.brace_open);
            },
            .clause => {
                state.allow_in = cursor.allow_in;
                state.allow_range = cursor.allow_range;
                state.stage = .condition;
                cursor.events.start(.switch_case);
                cursor.next();
                cursor.allow_in = !state.is_type;
                cursor.allow_range = !state.is_type;

                if (cursor.current != .colon) return parser.list_start(&.{});
            },
            .file => {},
            .foreign => {
                cursor.events.start(.block);
                cursor.expect(.brace_open);
            },
            .when_other => unreachable,
        }

        return .continued;
    }

    fn block_ends(parser: *const Parser, scope: Scope) bool {
        assert(parser.task_count > 0);
        assert(scope != .when_other);

        return switch (parser.cursor.current orelse return true) {
            .brace_close => scope != .file,
            .case_keyword => switch (scope) {
                .file, .foreign => false,
                else => true,
            },
            else => false,
        };
    }

    fn block_close(parser: *Parser, state: *const Block) void {
        assert(parser.task_count > 0);
        assert(parser.scope == state.scope);

        const cursor = &parser.cursor;

        switch (state.scope) {
            .body, .file_when => {
                cursor.expect(.brace_close);
                cursor.events.finish();
                cursor.expression_level = state.level;
            },
            .clause => cursor.events.finish(),
            .file => {},
            .foreign => {
                cursor.expect(.brace_close);
                cursor.events.finish();
            },
            .when_other => unreachable,
        }

        parser.scope = state.outer;
        parser.statement = .{ .form = .block, .head = state.head };
    }

    fn statement_finish(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.statement.form != .none);

        parser.terminate();

        const cursor = &parser.cursor;
        const statement = &parser.statement;

        if (parser.scope == .foreign) {
            if (!statement.form.is_foreign()) {
                cursor.report_at(statement.head, .foreign_block_statement);
            }

            return;
        }

        if (statement.form == .expression) {
            if (statement.value.shape == .procedure_literal) {
                cursor.report_at(statement.head, .literal_statement);
            }
        }

        switch (parser.scope) {
            .file, .file_when => {},
            else => return,
        }

        const is_allowed = switch (statement.form) {
            .expression => statement.value.is_directive_call,
            else => statement.form.is_declaration(),
        };

        if (!is_allowed) cursor.report_at(statement.head, .declaration_only);
    }

    fn do_resume(parser: *Parser, state: *Do) Resumed {
        assert(parser.task_count > 0);
        assert(state.scope != .file);

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            state.allow_newline = cursor.allow_newline;
            state.level = cursor.expression_level;
            state.outer = parser.scope;
            state.stage = .finish;
            cursor.allow_newline = false;
            cursor.expression_level = 0;
            parser.scope = state.scope;

            if (parser.statement_start(&.{}) == .called) return .called;
        }

        parser.body_check();

        const head = parser.statement.head;

        if (state.line) |held| {
            const gap: Span = .between(.{ .start = held.offset, .stop = head.offset });
            if (!cursor.is_line(gap)) cursor.report_at(head, .do_body_line);
        }

        if (state.scope == .file_when) parser.statement_finish();

        cursor.allow_newline = state.allow_newline;
        cursor.expression_level = state.level;
        parser.scope = state.outer;
        parser.statement = .{ .form = .block, .head = head };

        return .returned;
    }

    fn body_check(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.statement.form != .none);

        parser.terminate();

        const cursor = &parser.cursor;
        const statement = &parser.statement;

        switch (statement.form) {
            .block => cursor.report_at(statement.head, .body_block),
            .empty_line, .empty_semicolon => cursor.report_at(statement.head, .body_empty),
            else => {},
        }
    }

    fn body_start(parser: *Parser, options: *const BodyOptions) Resumed {
        assert(parser.task_count > 0);
        assert(options.scope != .file);

        const cursor = &parser.cursor;
        if (!cursor.allow(.do_keyword)) return parser.block_start(options.scope);

        return parser.call(&.{ .do_body = .{
            .line = options.line,
            .scope = if (options.scope == .when_other) .body else options.scope,
        } });
    }

    fn else_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .else_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.report(.else_unattached);
        cursor.next();

        switch (cursor.current orelse .newline) {
            .brace_open => return parser.block_start(.when_other),
            .do_keyword => {
                cursor.next();

                return parser.call(&.{ .do_body = .{ .line = null, .scope = .body } });
            },
            .if_keyword => return parser.if_start(false),
            .when_keyword => return parser.if_start(true),
            else => {},
        }

        cursor.recover();
        parser.statement_bad(head);

        return .continued;
    }

    fn simple_resume(parser: *Parser, state: *Simple) Resumed {
        assert(parser.task_count > 0);
        if (state.is_clause) assert(state.allows_in);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.stage = .names;
                state.start = cursor.here();

                if (parser.list_start(&.{ .is_left = true }) == .called) return .called;

                continue :stage .names;
            },
            .names => return parser.simple_names(state),
            .declared => {
                parser.statement.terminator_count += 1;

                return .returned;
            },
            .labelled => {
                parser.label_finish(state);

                return .returned;
            },
            .member => {
                cursor.allow_range = state.allow_range;

                if (state.is_clause) cursor.enclose(state.start, .in_expression);

                parser.statement = .{ .form = .in_assignment, .head = state.head };

                return .returned;
            },
            .values => {
                cursor.enclose(state.start, state.kind);
                parser.statement = .{
                    .form = .assignment,
                    .head = state.head,
                    .terminator_count = 1,
                };

                return .returned;
            },
        }
    }

    fn simple_names(parser: *Parser, state: *Simple) Resumed {
        assert(state.stage == .names);
        assert(parser.list.count > 0);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse .newline;

        state.head = cursor.span();
        state.list = parser.list;

        if (expression.assignment_of(kind)) |node| {
            if (parser.is_outside()) {
                cursor.report(.simple_at_file_scope);
                parser.statement_bad(state.head);
                parser.statement.terminator_count = 1;

                return .returned;
            }

            state.kind = node;
            state.stage = .values;
            cursor.next();

            return if (parser.list_start(&.{}) == .called) .called else .continued;
        }

        if (kind == .colon) return parser.simple_colon(state);

        if (kind == .in_keyword) {
            if (state.allows_in) {
                const is_overfull = state.is_clause and state.list.count > 1;

                if (is_overfull) cursor.report(.switch_names_count);

                state.allow_range = cursor.allow_range;
                state.stage = .member;
                cursor.next();
                cursor.allow_range = true;

                const started = parser.expression_start(&.{ .is_left = true });

                return if (started == .called) .called else .continued;
            }
        }

        parser.simple_expression(state);

        return .returned;
    }

    fn simple_expression(parser: *Parser, state: *const Simple) void {
        assert(state.stage == .names);
        assert(state.list.count > 0);

        const cursor = &parser.cursor;

        if (state.list.count > 1) {
            cursor.report(.expression_single);
            parser.statement_bad(state.head);
            parser.statement.terminator_count = 1;

            return;
        }

        switch (cursor.current orelse .newline) {
            .minus_minus, .plus_plus => {
                cursor.report(.operator_postfix);
                cursor.next();
            },
            else => {},
        }

        parser.statement = .{
            .form = .expression,
            .head = state.list.first.head,
            .terminator_count = 1,
            .value = state.list.first,
        };
    }

    fn simple_colon(parser: *Parser, state: *Simple) Resumed {
        assert(parser.cursor.current == .colon);
        assert(state.list.count > 0);

        const cursor = &parser.cursor;
        const is_joined = cursor.raw_kind() != .colon;
        const is_label = state.allows_label and state.list.count == 1;

        parser.names_settle(state.start);
        cursor.next();

        if (is_label) {
            parser.label_tag(state);

            switch (cursor.current orelse .newline) {
                .brace_open, .for_keyword, .if_keyword, .switch_keyword => {
                    state.stage = .labelled;

                    return if (parser.statement_start(&.{}) == .called) .called else .continued;
                },
                else => {},
            }
        }

        state.stage = .declared;

        return parser.call(&.{ .declaration = .{
            .head = state.list.first.head,
            .is_joined = is_joined,
            .name_count = state.list.count,
            .origin = state.origin orelse state.start,
        } });
    }

    fn label_tag(parser: *Parser, state: *Simple) void {
        assert(state.allows_label);
        assert(state.directive == null);

        const cursor = &parser.cursor;
        if (cursor.current != .hash) return;

        const spelling = cursor.name_ahead() orelse return;
        const directive = validate.statement_directive_of(spelling) orelse return;

        const wanted: Kind = switch (directive) {
            .partial => .switch_keyword,
            .reverse => .for_keyword,
            else => return,
        };

        if (cursor.peek(1) != wanted) return;

        const tag = parser.tag_open();

        parser.tag_close();
        state.directive = directive;
        state.tag = tag.head;
    }

    fn label_finish(parser: *Parser, state: *const Simple) void {
        assert(state.stage == .labelled);
        assert(parser.statement.form != .none);

        const cursor = &parser.cursor;
        const statement = &parser.statement;

        const is_switch = switch (statement.form) {
            .switch_statement, .type_switch_statement => true,
            else => false,
        };

        const is_target = switch (statement.form) {
            .block, .for_statement, .if_statement, .range_statement => true,
            else => is_switch,
        };

        if (!is_target) cursor.report_at(state.head, .label_target_invalid);

        if (state.directive == .partial) {
            if (!is_switch) cursor.report_at(state.tag, .partial_label);

            statement.flags.insert(.partial);
        }

        if (state.directive == .reverse) {
            if (statement.form != .range_statement) {
                cursor.report_at(state.head, .reverse_target_invalid);
            } else if (statement.flags.contains(.reverse)) {
                cursor.report_at(state.head, .reverse_repeated);
            } else {
                assert(statement.form == .range_statement);
            }

            statement.flags.insert(.reverse);
        }

        cursor.enclose(state.start, .label_statement);
        statement.is_labelled = true;
        statement.terminator_count = 1;
    }

    fn declaration_resume(parser: *Parser, state: *Declaration) Resumed {
        assert(parser.task_count > 0);
        assert(state.name_count > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.stage = .type;
                parser.value = .empty;

                switch (cursor.current orelse .colon) {
                    .colon, .equal => {},
                    else => {
                        const started = parser.type_start(&.{ .is_optional = true });

                        if (started == .called) return .called;
                    },
                }

                continue :stage .type;
            },
            .type => {
                state.has_type = parser.value.shape != .none;
                state.is_constant = cursor.current == .colon;
                parser.list = .empty;

                if (!state.is_constant) {
                    if (cursor.current != .equal) continue :stage .finish;
                }

                const is_single = state.name_count == 1 and !state.has_type;

                cursor.next();
                state.stage = .values;

                const started = parser.list_start(&.{
                    .is_declared = state.is_constant and is_single,
                });

                if (started == .called) return .called;

                continue :stage .values;
            },
            .values => {
                if (parser.list.count > state.name_count) {
                    cursor.report(.declaration_values_excess);
                } else if (parser.list.count < state.name_count) {
                    if (state.is_constant) cursor.report(.constant_undefined);
                } else {
                    assert(parser.list.count > 0);
                }

                continue :stage .finish;
            },
            .finish => {
                parser.declaration_finish(state);

                return .returned;
            },
        }
    }

    fn declaration_finish(parser: *Parser, state: *const Declaration) void {
        assert(state.name_count > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const value_count = parser.list.count;

        if (value_count == 0) {
            if (!state.has_type) {
                cursor.report(.declaration_untyped);
                parser.statement_bad(cursor.span());

                return;
            }
        }

        cursor.enclose(state.origin, parser.declaration_kind(state));

        if (state.using_origin) |held| cursor.enclose(held, .using_statement);

        const is_closed = cursor.current == .brace_close and cursor.is_same_line();
        const is_open = cursor.expression_level >= 0 and !is_closed;

        if (!cursor.is_in_procedure) {
            const is_mismatched = value_count > 0 and value_count != state.name_count;

            if (is_mismatched) {
                cursor.report_at(parser.list.first.head, .declaration_count_mismatched);
            }
        }

        parser.statement = .{
            .form = if (state.is_constant) .constant_declaration else .variable_declaration,
            .head = state.head,
            .terminator_count = if (is_open) 1 else 0,
        };
    }

    fn declaration_kind(parser: *const Parser, state: *const Declaration) Kind {
        assert(state.name_count > 0);
        assert(parser.task_count > 0);

        if (!state.is_constant) {
            if (state.has_type) return .var_declaration;
            if (!state.is_joined) return .var_declaration;
            return if (parser.scope == .file) .variable_declaration else .assignment_statement;
        }

        if (state.has_type) return .const_type_declaration;
        if (state.name_count > 1) return .const_declaration;
        if (parser.list.count > 1) return .const_declaration;

        const value = &parser.list.first;

        const kind = value.wrapper orelse {
            const is_literal = value.shape == .procedure_literal;

            return if (is_literal) .procedure_declaration else .const_declaration;
        };

        return switch (kind) {
            .bit_field_type => .bit_field_declaration,
            .enum_type => .enum_declaration,
            .procedure_group => .overloaded_procedure_declaration,
            .struct_type => .struct_declaration,
            .union_type => .union_declaration,
            else => unreachable,
        };
    }

    fn attribute_start(parser: *Parser, options: struct { origin: ?Checkpoint }) Resumed {
        assert(parser.cursor.current == .at);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const start = options.origin orelse cursor.here();

        if (options.origin == null) cursor.events.start(.attributes);

        return parser.call(&.{ .attribute = .{ .head = cursor.span(), .origin = start } });
    }

    fn attribute_resume(parser: *Parser, state: *Attribute) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length == 1);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                parser.attribute_open(state);

                return .continued;
            },
            .name => {
                switch (cursor.current orelse .paren_close) {
                    .paren_close => continue :stage .close,
                    else => {},
                }

                parser.name();

                if (cursor.current != .equal) continue :stage .separator;

                state.allow_range = cursor.allow_range;
                state.stage = .value;
                cursor.next();
                cursor.allow_range = true;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .value;
            },
            .value => {
                cursor.allow_range = state.allow_range;

                continue :stage .separator;
            },
            .separator => {
                if (!cursor.allow_field_separator()) continue :stage .close;

                state.stage = .name;

                return .continued;
            },
            .close => {
                cursor.expression_level -= 1;
                cursor.expect_closing(.paren_close);
                cursor.events.finish();

                continue :stage .target;
            },
            .target => {
                _ = cursor.allow(.newline);
                state.stage = .statement;

                if (parser.attribute_next(state.origin) == .called) return .called;

                continue :stage .statement;
            },
            .statement => {
                parser.attribute_target_check(state.head);

                return .returned;
            },
        }
    }

    fn attribute_next(parser: *Parser, origin: Checkpoint) Resumed {
        assert(parser.task_count > 0);
        assert(origin.index <= parser.cursor.here().index);

        if (parser.cursor.current == .at) return parser.attribute_start(.{ .origin = origin });

        parser.cursor.events.finish();

        return parser.statement_start(&.{ .origin = origin });
    }

    fn attribute_open(parser: *Parser, state: *Attribute) void {
        assert(state.stage == .start);
        assert(parser.cursor.current == .at);

        const cursor = &parser.cursor;

        cursor.events.start(.attribute);
        cursor.next();

        if (cursor.current == .identifier) {
            parser.name();
            cursor.events.finish();
            state.stage = .target;

            return;
        }

        cursor.expect(.paren_open);
        cursor.expression_level += 1;
        state.stage = .name;
    }

    fn attribute_target_check(parser: *Parser, head: Span) void {
        assert(head.length == 1);
        assert(parser.task_count > 0);
        if (parser.statement.form.has_attributes()) return;

        const terminator_count = parser.statement.terminator_count;

        parser.cursor.report_at(parser.statement.head, .attribute_target_invalid);
        parser.statement_bad(head);
        parser.statement.terminator_count = terminator_count;
    }

    fn directive_statement_start(parser: *Parser, options: *const StatementOptions) Resumed {
        assert(parser.cursor.current == .hash);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const origin = options.tag orelse cursor.here();
        const tag = parser.tag_open();
        const spelling = tag.name.text(cursor.source);
        const kind = if (tag.is_named) validate.statement_directive_of(spelling) else null;

        parser.tag_close();

        if (kind == .unroll) return parser.call(&.{ .unroll = .{ .head = tag.name } });

        return parser.call(&.{ .tagged = .{
            .declaration_origin = options.origin,
            .head = tag.head,
            .is_first = options.tag == null,
            .kind = kind orelse .unknown,
            .name = tag.name,
            .origin = origin,
        } });
    }

    fn tagged_resume(parser: *Parser, state: *Tagged) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                return if (parser.tagged_operand(state) == .called) .called else .continued;
            },
            .call => {
                cursor.enclose(state.origin, .call_expression);
                parser.value = .of(.call, state.head, state.origin);
                parser.value.is_directive_call = true;

                continue :stage .inlined;
            },
            .define => {
                cursor.report_at(state.macro, .define_unsupported);

                continue :stage .finish;
            },
            .define_call => {
                if (parser.tagged_macro_value(state) == .called) return .called;

                continue :stage .define;
            },
            .finish => {
                cursor.recover();
                parser.statement_bad(state.head);
            },
            .inlined => parser.statement = .{
                .form = .expression,
                .head = parser.value.head,
                .terminator_count = 1,
                .value = parser.value,
            },
            .statement => parser.tagged_finish(state),
        }

        return .returned;
    }

    fn tagged_operand(parser: *Parser, state: *Tagged) Resumed {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        switch (state.kind) {
            .assert_or_panic => {
                state.stage = .call;

                return parser.call(&.{ .call = .{ .is_type = false } });
            },
            .define => return parser.tagged_macro(state),
            .force_inline, .force_no_inline, .must_tail => {
                state.stage = .inlined;
                parser.chain_count += 1;

                return parser.call(&.{ .directive = .{
                    .head = state.head,
                    .is_left = false,
                    .kind = switch (state.kind) {
                        .force_inline => .force_inline,
                        .force_no_inline => .force_no_inline,
                        else => .must_tail,
                    },
                    .name = state.name,
                    .origin = state.origin,
                } });
            },
            .include, .unknown => {
                const is_include = state.kind == .include;

                state.stage = .finish;
                parser.cursor.report_at(
                    state.head,
                    if (is_include) .include_unsupported else .directive_unknown,
                );

                return .continued;
            },
            .unroll => unreachable,
            else => {
                state.stage = .statement;

                return parser.statement_start(&.{
                    .origin = state.declaration_origin,
                    .tag = state.origin,
                });
            },
        }
    }

    fn tagged_macro(parser: *Parser, state: *Tagged) Resumed {
        assert(state.kind == .define);
        assert(state.stage == .start);

        const cursor = &parser.cursor;

        state.macro = state.head;
        state.stage = .define;

        if (!cursor.is_same_line()) return .continued;

        state.macro = cursor.span();

        if (!cursor.allow(.identifier)) return .continued;
        if (!cursor.is_same_line()) return .continued;

        if (cursor.current == .paren_open) {
            if (cursor.span().offset == state.macro.end()) {
                state.stage = .define_call;

                return parser.call(&.{ .call = .{ .is_type = false } });
            }
        }

        return parser.tagged_macro_value(state);
    }

    fn tagged_macro_value(parser: *Parser, state: *Tagged) Resumed {
        assert(state.kind == .define);
        assert(state.macro.length > 0);

        const cursor = &parser.cursor;

        state.stage = .define;

        if (cursor.at_separator()) return .continued;
        if (!cursor.is_line(.between(.{
            .start = state.name.offset,
            .stop = cursor.span().offset,
        }))) return .continued;
        return parser.expression_start(&.{});
    }

    fn tagged_finish(parser: *Parser, state: *const Tagged) void {
        assert(state.stage == .statement);
        assert(parser.statement.form != .none);

        const statement = &parser.statement;

        switch (state.kind) {
            .partial => parser.tagged_partial_check(state),
            .reverse => parser.tagged_reverse_check(state),
            else => parser.tagged_flag_check(state),
        }

        if (!state.is_first) return;
        if (statement.form != .block) return;
        if (statement.is_labelled) return;

        parser.cursor.enclose(state.origin, .tagged_block);
    }

    fn tagged_partial_check(parser: *Parser, state: *const Tagged) void {
        assert(state.kind == .partial);
        assert(state.stage == .statement);

        const cursor = &parser.cursor;
        const statement = &parser.statement;

        switch (statement.form) {
            .empty_line => cursor.report_at(state.name, .directive_at_newline),
            .empty_semicolon => cursor.report_at(state.name, .directive_on_empty),
            .switch_statement, .type_switch_statement => {
                if (statement.flags.contains(.partial)) {
                    cursor.report_at(state.head, .partial_repeated);
                }

                statement.flags.insert(.partial);
            },
            else => cursor.report_at(state.head, .partial_target_invalid),
        }
    }

    fn tagged_reverse_check(parser: *Parser, state: *const Tagged) void {
        assert(state.kind == .reverse);
        assert(state.stage == .statement);

        const cursor = &parser.cursor;
        const statement = &parser.statement;

        if (statement.form != .range_statement) {
            cursor.report_at(state.head, .reverse_target_invalid);

            return;
        }

        if (statement.flags.contains(.reverse)) cursor.report_at(state.head, .reverse_repeated);

        statement.flags.insert(.reverse);
    }

    fn tagged_flag_check(parser: *Parser, state: *const Tagged) void {
        assert(state.stage == .statement);
        assert(parser.statement.form != .none);

        const cursor = &parser.cursor;
        const flags = &parser.statement.flags;
        const form = parser.statement.form;

        if (form == .empty_line) cursor.report_at(state.name, .directive_at_newline);
        if (form == .empty_semicolon) cursor.report_at(state.name, .directive_on_empty);

        const flag: Statement.Flag = switch (state.kind) {
            .bounds_check => .bounds_check,
            .no_bounds_check => .no_bounds_check,
            .no_type_assert => .no_type_assert,
            .type_assert => .type_assert,
            else => unreachable,
        };

        if (flags.contains(flag)) cursor.report_at(state.name, .directive_repeated);

        flags.insert(flag);

        if (flags.supersetOf(.initMany(&.{ .bounds_check, .no_bounds_check }))) {
            cursor.report_at(state.name, .directive_conflict_bounds);
        }

        if (flags.supersetOf(.initMany(&.{ .no_type_assert, .type_assert }))) {
            cursor.report_at(state.name, .directive_conflict_type);
        }

        if (form == .constant_declaration) {
            cursor.report_at(state.name, .directive_on_constant);
        } else if (form.has_directive()) {
            assert(form != .expression);
        } else {
            cursor.report_at(state.name, .directive_on_statement);
        }
    }

    fn if_start(parser: *Parser, is_when: bool) Resumed {
        assert(parser.cursor.current != null);
        assert(parser.task_count > 0);

        if (!is_when) {
            if (parser.is_outside()) return parser.stuck(.if_at_file_scope);
        }

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.events.start(if (is_when) .when_statement else .if_statement);

        return parser.call(&.{ .if_statement = .{
            .first = head,
            .is_when = is_when,
            .was_in_when = cursor.is_in_when,
        } });
    }

    fn if_resume(parser: *Parser, state: *If) Resumed {
        assert(parser.task_count > 0);
        assert(state.first.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                return if (parser.if_header(state) == .called) .called else .continued;
            },
            .initializer => {
                state.stage = .condition;

                if (parser.control_separator()) {
                    if (parser.expression_start(&.{}) == .called) return .called;
                } else {
                    parser.statement_convert();
                }

                continue :stage .condition;
            },
            .condition => {
                const is_missing = parser.value.shape == .none;

                cursor.allow_in = state.allow_in;
                cursor.expression_level = state.level;
                state.stage = .body;

                if (is_missing) cursor.report(.condition_expected);
                if (state.is_when) cursor.is_in_when = true;

                const started = parser.body_start(&.{
                    .line = if (is_missing) state.head else parser.value.head,
                    .scope = parser.if_scope(state),
                });

                if (started == .called) return .called;

                continue :stage .body;
            },
            .body => {
                if (state.is_linked) cursor.events.finish();

                state.is_linked = false;
                _ = cursor.skip_newline_before_body();

                if (cursor.current != .else_keyword) continue :stage .close;

                state.stage = .close;

                if (parser.if_else(state) == .called) return .called;
                if (state.stage == .start) return .continued;

                continue :stage .close;
            },
            .last => {
                cursor.events.finish();

                continue :stage .close;
            },
            .close => {
                parser.if_finish(state);

                return .returned;
            },
        }
    }

    fn if_finish(parser: *Parser, state: *const If) void {
        assert(state.first.length > 0);
        assert(parser.task_count > 0);

        parser.cursor.events.finish();
        parser.cursor.is_in_when = state.was_in_when;
        parser.statement = .{
            .form = if (state.is_when) .when_statement else .if_statement,
            .head = state.first,
        };
    }

    fn if_header(parser: *Parser, state: *If) Resumed {
        assert(state.stage == .start);
        assert(parser.cursor.current != null);

        const cursor = &parser.cursor;

        state.head = cursor.span();
        cursor.next();
        state.allow_in = cursor.allow_in;
        state.level = cursor.expression_level;
        cursor.allow_in = true;
        cursor.expression_level = -1;

        const is_direct = if (state.is_when) true else cursor.allow_separator();

        if (is_direct) {
            state.stage = .condition;

            return parser.expression_start(&.{});
        }

        state.stage = .initializer;

        return parser.call(&.{ .simple = .{} });
    }

    fn if_scope(parser: *const Parser, state: *const If) Scope {
        assert(state.stage != .start);
        assert(parser.task_count > 0);

        if (!state.is_when) return .body;

        return switch (parser.scope) {
            .file, .file_when => .file_when,
            else => .when_other,
        };
    }

    fn if_else(parser: *Parser, state: *If) Resumed {
        assert(parser.cursor.current == .else_keyword);
        assert(!state.is_linked);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const held = cursor.events.checkpoint();
        const link: Kind = if (state.is_when) .when_keyword else .if_keyword;

        cursor.next();

        if (cursor.current == link) {
            cursor.events.start_at(
                held,
                if (state.is_when) .else_when_clause else .else_if_clause,
            );

            state.is_linked = true;
            state.stage = .start;

            return .continued;
        }

        switch (cursor.current orelse .newline) {
            .brace_open, .do_keyword => {
                cursor.events.start_at(held, .else_clause);
                state.stage = .last;

                const started = parser.body_start(&.{
                    .line = head,
                    .scope = parser.if_scope(state),
                });

                if (started == .called) return .called;

                cursor.events.finish();
                state.stage = .close;
            },
            else => cursor.report(if (state.is_when) .when_body_expected else .if_body_expected),
        }

        return .continued;
    }

    fn statement_convert(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.statement.form != .none);

        if (parser.statement.form == .expression) {
            parser.value = parser.statement.value;

            return;
        }

        const cursor = &parser.cursor;

        cursor.report(.expression_not_simple);
        parser.value = .of(.bad, cursor.span(), cursor.here());
    }

    fn control_separator(parser: *Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (cursor.peek(0) == .brace_open) return cursor.allow(.semicolon);

        if (cursor.current == .newline) {
            cursor.report_line_end(&.{ .found = .newline, .tag = .semicolon_expected });
        }

        return cursor.allow_separator();
    }

    fn for_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .for_keyword);
        assert(parser.task_count > 0);

        if (parser.is_outside()) return parser.stuck(.for_at_file_scope);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.events.start(.for_statement);
        cursor.next();

        return parser.call(&.{ .for_statement = .{
            .head = head,
            .level = cursor.expression_level,
        } });
    }

    fn for_resume(parser: *Parser, state: *For) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                return if (parser.for_header(state) == .called) .called else .continued;
            },
            .range => {
                cursor.allow_range = state.allow_range;
                state.is_range = true;

                continue :stage .open;
            },
            .first => {
                state.condition = parser.statement.form;
                state.initializer = parser.statement.head;
                state.is_range = parser.statement.form == .in_assignment;

                if (state.is_range) continue :stage .open;

                continue :stage .separator;
            },
            .separator => {
                return if (parser.for_second(state) == .called) .called else .continued;
            },
            .second => {
                state.condition = parser.statement.form;
                state.is_range = parser.statement.form == .in_assignment;

                if (state.is_named) continue :stage .open;

                continue :stage .second_end;
            },
            .second_end => {
                if (!cursor.allow(.semicolon)) cursor.report(.semicolon_expected);
                if (parser.is_body_ahead()) continue :stage .open;

                state.stage = .post;

                return parser.call(&.{ .simple = .{} });
            },
            .post => {
                state.has_post = true;

                continue :stage .open;
            },
            .open => {
                cursor.expression_level = state.level;
                state.stage = .body;

                const started = parser.body_start(&.{ .line = state.head, .scope = .body });

                if (started == .called) return .called;

                continue :stage .body;
            },
            .body => {
                parser.for_finish(state);

                return .returned;
            },
        }
    }

    fn is_body_ahead(parser: *const Parser) bool {
        assert(parser.task_count > 0);

        return switch (parser.cursor.current orelse return false) {
            .brace_open, .do_keyword => true,
            else => false,
        };
    }

    fn for_header(parser: *Parser, state: *For) Resumed {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.stage = .open;

        if (parser.is_body_ahead()) return .continued;

        cursor.expression_level = -1;

        if (cursor.current == .in_keyword) {
            const held = cursor.span();

            cursor.next();
            cursor.report_at(held, .for_in_unnamed);
            state.allow_range = cursor.allow_range;
            state.stage = .range;
            cursor.allow_range = true;

            return parser.expression_start(&.{});
        }

        state.stage = .separator;

        if (cursor.at_separator()) return .continued;

        state.stage = .first;

        return parser.call(&.{ .simple = .{ .allows_in = true } });
    }

    fn for_second(parser: *Parser, state: *For) Resumed {
        assert(state.stage == .first or state.stage == .separator);
        assert(!state.is_range);

        const cursor = &parser.cursor;

        state.stage = .open;

        if (!parser.control_separator()) return .continued;

        state.has_initializer = state.condition != .none;
        state.condition = .none;

        if (parser.is_body_ahead()) {
            cursor.report(.for_semicolon_expected);

            return .continued;
        }

        state.stage = .second_end;

        if (cursor.at_separator()) return .continued;

        state.is_named = cursor.current == .identifier and switch (cursor.peek(0) orelse .dot) {
            .comma, .in_keyword => true,
            else => false,
        };

        state.stage = .second;

        return parser.call(&.{ .simple = .{ .allows_in = state.is_named } });
    }

    fn for_finish(parser: *Parser, state: *const For) void {
        assert(state.stage == .body or state.stage == .open);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.events.finish();
        parser.statement = .{
            .form = if (state.is_range) .range_statement else .for_statement,
            .head = state.head,
        };

        if (state.is_range) return;

        switch (state.condition) {
            .expression => {},
            .none => {
                if (state.has_post) return;
                if (state.has_initializer) {
                    cursor.report_at(state.initializer, .for_initializer_only);
                }
            },
            else => cursor.report(.expression_not_simple),
        }
    }

    fn switch_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .switch_keyword);
        assert(parser.task_count > 0);

        if (parser.is_outside()) return parser.stuck(.switch_at_file_scope);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.events.start(.switch_statement);
        cursor.next();

        return parser.call(&.{ .switch_statement = .{
            .head = head,
            .level = cursor.expression_level,
        } });
    }

    fn switch_resume(parser: *Parser, state: *Switch) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                return if (parser.switch_header(state) == .called) .called else .continued;
            },
            .first => {
                state.condition = parser.statement.form;
                state.is_type = parser.statement.form == .in_assignment;

                if (state.is_type) continue :stage .open;
                if (!parser.control_separator()) continue :stage .open;

                state.condition = .none;

                if (cursor.current == .brace_open) continue :stage .open;

                state.stage = .second;

                return parser.call(&.{ .simple = .{} });
            },
            .second => {
                state.condition = parser.statement.form;

                continue :stage .open;
            },
            .open => {
                cursor.expression_level = state.level;
                _ = cursor.allow(.newline);
                cursor.expect(.brace_open);

                continue :stage .clause;
            },
            .clause => {
                if (cursor.current != .case_keyword) {
                    parser.switch_finish(state);

                    return .returned;
                }

                state.stage = .clause;

                return parser.call(&.{ .block = .{
                    .head = cursor.span(),
                    .is_type = state.is_type,
                    .scope = .clause,
                } });
            },
        }
    }

    fn switch_header(parser: *Parser, state: *Switch) Resumed {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.stage = .open;

        if (cursor.current == .brace_open) return .continued;

        cursor.expression_level = -1;

        if (cursor.current == .in_keyword) {
            const held = cursor.span();

            cursor.next();
            cursor.report_at(held, .switch_in_unnamed);
            state.is_type = true;

            return parser.expression_start(&.{ .is_left = true });
        }

        state.stage = .first;

        return parser.call(&.{ .simple = .{ .allows_in = true, .is_clause = true } });
    }

    fn switch_finish(parser: *Parser, state: *const Switch) void {
        assert(state.head.length > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.expect(.brace_close);
        cursor.events.finish();
        parser.statement = .{
            .form = if (state.is_type) .type_switch_statement else .switch_statement,
            .head = state.head,
        };

        if (state.is_type) return;

        switch (state.condition) {
            .expression, .none => {},
            else => cursor.report(.expression_not_simple),
        }
    }

    fn return_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .return_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.events.start(.return_statement);
        cursor.next();

        const tag: Tag = blk: {
            if (parser.is_outside()) break :blk .return_at_file_scope;
            break :blk if (cursor.expression_level > 0) .return_in_expression else .none;
        };

        if (tag != .none) {
            cursor.report(tag);
            cursor.events.finish();
            parser.statement_bad(head);

            return .continued;
        }

        return parser.call(&.{ .return_statement = .{ .head = head } });
    }

    fn return_resume(parser: *Parser, state: *Return) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        for (0..cursor.count() + 1) |_| {
            if (state.stage == .start) {
                if (cursor.at_separator()) break;
                if (cursor.current == .brace_close) break;

                state.stage = .value;

                if (parser.expression_start(&.{}) == .called) return .called;
            }

            if (!cursor.allow(.comma)) break;

            state.stage = .start;
        }

        cursor.events.finish();
        parser.statement = .{
            .form = .return_statement,
            .head = state.head,
            .terminator_count = 1,
        };

        return .returned;
    }

    fn defer_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .defer_keyword);
        assert(parser.task_count > 0);

        if (parser.is_outside()) return parser.stuck(.defer_at_file_scope);

        const cursor = &parser.cursor;
        const head = cursor.span();

        cursor.events.start(.defer_statement);
        cursor.next();

        return parser.call(&.{ .defer_statement = .{ .head = head } });
    }

    fn defer_resume(parser: *Parser, state: *Defer) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        if (state.stage == .start) {
            state.stage = .finish;

            if (parser.statement_start(&.{}) == .called) return .called;
        }

        switch (parser.statement.form) {
            .defer_statement => cursor.report_at(state.head, .defer_defer),
            .empty_line, .empty_semicolon => cursor.report_at(state.head, .defer_empty),
            .return_statement => cursor.report_at(state.head, .defer_return),
            else => {},
        }

        cursor.events.finish();
        parser.statement = .{
            .form = .defer_statement,
            .head = state.head,
            .terminator_count = parser.statement.terminator_count,
        };

        return .returned;
    }

    fn using_start(parser: *Parser, origin: ?Checkpoint) Resumed {
        assert(parser.cursor.current == .using_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const start = origin orelse cursor.events.checkpoint();

        cursor.next();

        if (cursor.current == .import_keyword) {
            return parser.import(&.{ .is_using = true, .origin = start });
        }

        return parser.call(&.{ .using_statement = .{ .head = head, .origin = start } });
    }

    fn using_resume(parser: *Parser, state: *Using) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.stage = .names;
                state.start = cursor.here();

                if (parser.list_start(&.{ .is_left = true }) == .called) return .called;

                continue :stage .names;
            },
            .names => {
                const is_declared = cursor.current == .colon;
                const is_joined = is_declared and cursor.raw_kind() != .colon;

                if (!cursor.allow(.colon)) {
                    cursor.enclose(state.origin, .using_statement);
                    parser.statement = .{
                        .form = .using_statement,
                        .head = state.head,
                        .terminator_count = 1,
                    };

                    return .returned;
                }

                state.stage = .declared;
                parser.names_settle(state.start);

                return parser.call(&.{ .declaration = .{
                    .head = parser.list.first.head,
                    .is_joined = is_joined,
                    .name_count = parser.list.count,
                    .origin = state.start,
                    .using_origin = state.origin,
                } });
            },
            .declared => {
                if (parser.statement.form == .bad) {
                    cursor.report_at(state.head, .using_invalid);
                    parser.statement_bad(state.head);
                }

                return .returned;
            },
        }
    }

    fn import(parser: *Parser, options: *const ImportOptions) Resumed {
        assert(parser.cursor.current == .import_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const origin = options.origin orelse cursor.events.checkpoint();

        cursor.next();

        const name_head = cursor.span();

        if (cursor.current == .identifier) parser.name();

        var buffer: [path_bytes_max]u8 = undefined;
        const path = parser.import_path(&buffer);

        if (!parser.string_leaf(parser.is_path_checked())) cursor.expect_after(.text);

        cursor.enclose(origin, .import_declaration);

        if (cursor.is_in_procedure) {
            cursor.report_at(name_head, .import_in_procedure);
        } else if (cursor.is_in_when) {
            cursor.report_at(name_head, .import_in_when);
        } else if (options.is_using) {
            cursor.report_at(name_head, .import_using);
        } else {
            assert(origin.index <= cursor.events.count());
        }

        parser.path_check(head, path, .package);

        parser.statement = .{
            .form = if (cursor.is_in_procedure) .bad else .import_declaration,
            .head = if (cursor.is_in_procedure) name_head else head,
            .terminator_count = 1,
        };

        return .continued;
    }

    fn import_path(parser: *Parser, buffer: []u8) []const u8 {
        assert(parser.task_count > 0);
        assert(buffer.len == path_bytes_max);

        const cursor = &parser.cursor;
        if (cursor.current != .text) return "";
        return std.mem.trim(u8, literal.string_value(cursor.text(), buffer), path_spaces);
    }

    fn string_leaf(parser: *Parser, is_checked: bool) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        if (cursor.current != .text) return false;
        if (is_checked) cursor.literal_validate();

        cursor.leaf(.string);

        return true;
    }

    fn is_path_checked(parser: *const Parser) bool {
        assert(parser.task_count > 0);

        if (parser.cursor.is_in_procedure) return false;

        return switch (parser.scope) {
            .file, .file_when => true,
            else => false,
        };
    }

    fn path_check(
        parser: *Parser,
        head: Span,
        path: []const u8,
        kind: validate.ImportKind,
    ) void {
        assert(head.length > 0);
        assert(path.len <= std.math.maxInt(u32));
        if (!parser.is_path_checked()) return;

        const tag = validate.import_path_fault(path, kind) orelse return;

        parser.cursor.report_at(head, tag);
    }

    fn foreign_start(parser: *Parser, origin: ?Checkpoint) Resumed {
        assert(parser.cursor.current == .foreign_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();
        const start = origin orelse cursor.events.checkpoint();

        cursor.next();

        switch (cursor.current orelse .newline) {
            .brace_open, .identifier => {
                if (cursor.current == .identifier) parser.name();

                _ = cursor.skip_newline_before_body();

                return parser.call(&.{ .foreign = .{
                    .head = head,
                    .name = head,
                    .origin = start,
                    .stage = .block,
                } });
            },
            .import_keyword => return parser.foreign_import_start(head, start),
            else => {
                cursor.report_at(head, .foreign_invalid);
                parser.statement_bad(head);

                return .continued;
            },
        }
    }

    fn foreign_import_start(parser: *Parser, head: Span, origin: Checkpoint) Resumed {
        assert(parser.cursor.current == .import_keyword);
        assert(head.length > 0);

        const cursor = &parser.cursor;

        cursor.next();

        const is_named = cursor.current == .identifier;
        const name_head = if (is_named) cursor.span() else head;

        if (is_named) {
            if (is_blank_name(cursor.text())) cursor.report(.foreign_import_blank);

            parser.name();
        }

        const state: Foreign = .{
            .head = head,
            .name = name_head,
            .origin = origin,
            .stage = .path,
        };

        if (cursor.allow(.brace_open)) return parser.call(&.{ .foreign = state });

        var buffer: [path_bytes_max]u8 = undefined;
        const path = parser.import_path(&buffer);

        if (!parser.string_leaf(true)) cursor.expect(.text);

        parser.foreign_import_finish(&state, 1);
        parser.path_check(head, path, .library);

        return .continued;
    }

    fn foreign_import_finish(parser: *Parser, state: *const Foreign, path_count: u32) void {
        assert(state.head.length > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.enclose(state.origin, .import_declaration);

        const tag: Tag = blk: {
            if (path_count == 0) break :blk .foreign_import_empty;
            break :blk if (cursor.is_in_procedure) .foreign_import_in_procedure else .none;
        };

        if (tag != .none) cursor.report_at(state.name, tag);

        parser.statement = .{
            .form = if (tag == .none) .foreign_import else .bad,
            .head = if (tag == .none) state.head else state.name,
            .terminator_count = 1,
        };
    }

    fn foreign_resume(parser: *Parser, state: *Foreign) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .block => {
                state.stage = .finish;

                return parser.call(&.{ .block = .{ .head = cursor.span(), .scope = .foreign } });
            },
            .path => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .close,
                    else => {},
                }

                state.path_count += 1;
                state.stage = .separator;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .separator;
            },
            .separator => {
                if (!cursor.allow_field_separator()) continue :stage .close;

                state.stage = .path;

                return .continued;
            },
            .close => {
                cursor.expect_closing_brace();
                parser.foreign_import_finish(state, state.path_count);

                return .returned;
            },
            .finish => {
                cursor.enclose(state.origin, .foreign_block);
                parser.statement = .{
                    .form = .foreign_block,
                    .head = state.head,
                    .terminator_count = 1,
                };

                return .returned;
            },
        }
    }

    fn unroll_resume(parser: *Parser, state: *Unroll) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                parser.unroll_open(state);

                return .continued;
            },
            .argument => {
                switch (cursor.current orelse .paren_close) {
                    .paren_close => continue :stage .close,
                    else => {},
                }

                if (parser.unroll_argument_start(state) == .called) return .called;

                continue :stage .name;
            },
            .name => {
                cursor.allow_range = state.allow_range;

                if (cursor.current != .equal) continue :stage .separator;
                if (parser.unroll_value_start(state) == .called) return .called;

                continue :stage .value;
            },
            .value => {
                cursor.allow_range = state.allow_range;

                continue :stage .separator;
            },
            .separator => {
                if (!cursor.allow_field_separator()) continue :stage .close;

                state.stage = .argument;

                return .continued;
            },
            .close => {
                cursor.expression_level -= 1;
                cursor.expect_closing(.paren_close);

                continue :stage .loop;
            },
            .loop => {
                if (parser.unroll_range_start(state) == .called) return .called;

                continue :stage .range;
            },
            .range => {
                if (parser.unroll_body_start(state) == .called) return .called;

                continue :stage .body;
            },
            .body => {
                parser.unroll_finish(state);

                return .returned;
            },
        }
    }

    fn unroll_argument_start(parser: *Parser, state: *Unroll) Resumed {
        assert(state.head.length > 0);
        assert(parser.task_count > 0);

        state.allow_range = parser.cursor.allow_range;
        state.stage = .name;
        parser.cursor.allow_range = true;

        return parser.expression_start(&.{});
    }

    fn unroll_value_start(parser: *Parser, state: *Unroll) Resumed {
        assert(state.stage == .name);
        assert(parser.cursor.current == .equal);

        parser.unroll_name_check();
        state.stage = .value;
        parser.cursor.next();
        parser.cursor.allow_range = true;

        return parser.expression_start(&.{});
    }

    fn unroll_body_start(parser: *Parser, state: *Unroll) Resumed {
        assert(state.stage == .range);
        assert(parser.task_count > 0);

        parser.cursor.allow_range = state.allow_range;
        parser.cursor.expression_level = state.level;
        state.stage = .body;

        return parser.body_start(&.{ .line = state.line, .scope = .body });
    }

    fn unroll_finish(parser: *Parser, state: *const Unroll) void {
        assert(state.head.length > 0);
        assert(parser.task_count > 0);

        parser.cursor.events.finish();
        parser.statement = .{
            .form = if (state.is_bad) .bad else .unroll_statement,
            .head = state.head,
        };
    }

    fn unroll_open(parser: *Parser, state: *Unroll) void {
        assert(state.stage == .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.stage = .loop;

        if (!cursor.allow(.paren_open)) return;

        cursor.expression_level += 1;
        state.stage = .argument;

        if (cursor.current == .paren_close) cursor.report(.unroll_argument_missing);
    }

    fn unroll_range_start(parser: *Parser, state: *Unroll) Resumed {
        assert(state.head.length > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        parser.unroll_names(state);
        state.allow_range = cursor.allow_range;
        state.level = cursor.expression_level;
        state.stage = .range;
        cursor.allow_range = true;
        cursor.expression_level = -1;

        return parser.expression_start(&.{});
    }

    fn unroll_name_check(parser: *Parser) void {
        assert(parser.cursor.current == .equal);
        assert(parser.task_count > 0);

        switch (parser.value.shape) {
            .identifier, .none => {},
            else => parser.cursor.report_at(parser.value.head, .unroll_name_expected),
        }
    }

    fn unroll_names(parser: *Parser, state: *Unroll) void {
        assert(state.stage != .body);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.line = cursor.span();
        cursor.events.start(.for_statement);
        cursor.expect(.for_keyword);

        if (cursor.current != .in_keyword) {
            var name_count: u32 = 0;

            for (0..cursor.count() + 1) |_| {
                parser.name();
                name_count += 1;

                if (!cursor.allow(.comma)) break;
            }

            state.is_bad = name_count > 2;

            if (state.is_bad) cursor.report_at(state.line, .for_names_count);
        }

        cursor.expect(.in_keyword);
    }

    fn asm_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .asm_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        if (cursor.peek(0) == .brace_open) return parser.procedure_group_start();

        const head = cursor.span();
        const origin = cursor.here();

        cursor.events.start(.asm_template);
        cursor.next();

        return parser.call(&.{ .asm_template = .{ .head = head, .origin = origin } });
    }

    fn asm_template_resume(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        return switch (state.stage) {
            .open, .parameters, .results, .start => parser.asm_signature(state),
            .clobber,
            .specification_finish,
            .specification_type,
            .specification_value,
            .specifications,
            => parser.asm_specifications(state),
            .instruction, .operand, .operand_next => parser.asm_body(state),
        };
    }

    fn asm_signature(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.parameters);
                cursor.expect(.paren_open);
                cursor.expression_level += 1;
                state.stage = .parameters;

                return parser.call(&.{ .field_list = .{ .form = .asm_template } });
            },
            .parameters => {
                _ = cursor.allow(.newline);
                cursor.expression_level -= 1;
                cursor.expect_after(.paren_close);
                cursor.events.finish();
                state.stage = if (parser.results_listed()) .results else .open;

                if (parser.results_start() == .called) return .called;

                continue :stage .open;
            },
            .results => {
                parser.results_finish();

                continue :stage .open;
            },
            .open => {
                _ = cursor.allow(.newline);

                if (cursor.allow(.bracket_open)) {
                    state.stage = .specifications;

                    return .continued;
                }

                return parser.asm_body_open(state);
            },
            else => unreachable,
        }
    }

    fn asm_specifications(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .specifications => switch (cursor.current orelse .bracket_close) {
                .bracket_close => return parser.asm_specifications_close(state),
                .hash => {
                    state.stage = .clobber;

                    if (parser.asm_clobber(state) == .called) return .called;

                    continue :stage .clobber;
                },
                .identifier => {
                    parser.asm_specification_open(state);

                    if (state.has_type) {
                        if (parser.type_start(&.{}) == .called) return .called;
                    }

                    continue :stage .specification_type;
                },
                else => {
                    cursor.report(.asm_specification_expected);
                    cursor.next();

                    return parser.asm_specification_next(state);
                },
            },
            .clobber => {
                parser.asm_sign_check(state.is_signed);
                state.is_signed = false;

                return parser.asm_specification_next(state);
            },
            .specification_type => {
                if (!cursor.allow(.equal)) continue :stage .specification_finish;

                state.stage = .specification_value;

                if (parser.asm_value(state) == .called) return .called;

                continue :stage .specification_value;
            },
            .specification_value => continue :stage .specification_finish,
            .specification_finish => {
                parser.asm_specification_close(state);

                return parser.asm_specification_next(state);
            },
            else => unreachable,
        }
    }

    fn asm_specification_open(parser: *Parser, state: *AsmTemplate) void {
        assert(parser.cursor.current == .identifier);
        assert(state.stage == .specifications);

        const cursor = &parser.cursor;

        cursor.events.start(.asm_specification);
        cursor.leaf(.identifier_node);
        state.has_value = false;
        state.is_tied = cursor.allow(.arrow);

        if (state.is_tied) parser.name();

        state.has_type = cursor.allow(.colon);
        state.stage = .specification_type;
    }

    fn asm_value(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(state.stage == .specification_value);
        assert(!state.has_value);

        const cursor = &parser.cursor;

        switch (cursor.current orelse .newline) {
            .identifier => cursor.leaf(.identifier_node),
            .percent => parser.asm_register(),
            else => {
                cursor.report(.asm_value_invalid);

                return parser.expression_start(&.{ .is_left = true });
            },
        }

        state.has_value = true;

        return .continued;
    }

    fn asm_specification_close(parser: *Parser, state: *const AsmTemplate) void {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        if (state.is_tied) {
            if (state.has_type) cursor.report(.asm_specification_tied);
        } else if (state.has_type) {
            assert(!state.is_tied);
        } else {
            if (!state.has_value) cursor.report(.asm_specification_untied);
        }

        for (0..cursor.count() + 1) |_| {
            if (!cursor.allow(.hash)) break;

            cursor.expect_after(.identifier);
        }

        cursor.events.finish();
    }

    fn asm_specification_next(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(!state.is_signed);

        if (!parser.cursor.allow(.comma)) return parser.asm_specifications_close(state);

        state.stage = .specifications;

        return .continued;
    }

    fn asm_specifications_close(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(!state.is_signed);

        const cursor = &parser.cursor;

        cursor.expect(.bracket_close);
        _ = cursor.allow(.newline);

        return parser.asm_body_open(state);
    }

    fn asm_clobber(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.cursor.current == .hash);
        assert(state.stage == .clobber);

        const cursor = &parser.cursor;

        cursor.next();

        const head = cursor.span();
        const spelling = head.text(cursor.source);

        cursor.expect(.identifier);

        if (std.mem.eql(u8, spelling, "clobber")) {
            state.is_signed = parser.asm_signs();

            return parser.asm_operand_start(false);
        }

        if (!validate.is_asm_attribute(spelling)) {
            cursor.report_at(head, .asm_specification_name_invalid);
        }

        return .continued;
    }

    fn asm_body_open(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        if (cursor.allow(.brace_open)) {
            state.stage = .instruction;

            return .continued;
        }

        cursor.report(.asm_body_expected);
        cursor.next();

        return parser.asm_finish(state);
    }

    fn asm_body(parser: *Parser, state: *AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .instruction => {
                const kind = cursor.current orelse .brace_close;

                if (kind == .brace_close) {
                    cursor.expect(.brace_close);

                    return parser.asm_finish(state);
                }

                if (parser.asm_instruction(kind)) continue :stage .operand;

                return .continued;
            },
            .operand => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close, .newline, .semicolon => {
                        parser.asm_instruction_close(state);

                        return .continued;
                    },
                    else => {},
                }

                state.is_signed = parser.asm_signs();
                state.stage = .operand_next;

                if (parser.asm_operand_start(!state.is_signed) == .called) return .called;

                continue :stage .operand_next;
            },
            .operand_next => {
                parser.asm_sign_check(state.is_signed);
                state.is_signed = false;
                state.stage = .operand;

                if (!cursor.allow(.comma)) parser.asm_instruction_close(state);

                return .continued;
            },
            else => unreachable,
        }
    }

    fn asm_instruction(parser: *Parser, kind: Kind) bool {
        assert(parser.cursor.current == kind);
        assert(kind != .brace_close);

        const cursor = &parser.cursor;

        switch (kind) {
            .dot => {
                cursor.next();
                cursor.expect(.identifier);
                cursor.expect(.colon);
            },
            .hash => {
                cursor.events.start(.asm_instruction);
                cursor.next();
                cursor.expect(.identifier);

                return true;
            },
            .newline, .semicolon => cursor.next(),
            else => {
                if (names_instruction(kind)) {
                    cursor.events.start(.asm_instruction);
                    cursor.next();

                    return true;
                }

                cursor.report(.asm_instruction_expected);
                cursor.next();
            },
        }

        return false;
    }

    fn asm_instruction_close(parser: *Parser, state: *AsmTemplate) void {
        assert(parser.task_count > 0);
        assert(!state.is_signed);

        parser.cursor.events.finish();
        _ = parser.cursor.allow_separator();
        state.stage = .instruction;
    }

    fn asm_finish(parser: *Parser, state: *const AsmTemplate) Resumed {
        assert(parser.task_count > 0);
        assert(state.head.length > 0);

        parser.cursor.events.finish();
        parser.value = .of(.other, state.head, state.origin);

        return .returned;
    }

    fn asm_signs(parser: *Parser) bool {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        var is_signed = false;

        for (0..cursor.count() + 1) |_| {
            switch (cursor.current orelse .newline) {
                .minus, .plus, .tilde => cursor.next(),
                else => break,
            }

            is_signed = true;
        }

        return is_signed;
    }

    fn asm_sign_check(parser: *Parser, is_signed: bool) void {
        assert(parser.task_count > 0);

        if (is_signed) parser.branch_check(&parser.value);
    }

    fn asm_operand_start(parser: *Parser, has_memory: bool) Resumed {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const head = cursor.span();

        switch (cursor.current orelse .newline) {
            .bracket_open => if (has_memory) return parser.call(&.{ .asm_memory = .{} }),
            .character => {
                parser.leaf();

                return .continued;
            },
            .dot => {
                cursor.next();
                cursor.expect(.identifier);
                parser.value = .of(.other, head, .{ .index = 0 });

                return .continued;
            },
            .float, .number => if (!literal.is_imaginary(cursor.text())) {
                parser.leaf();

                return .continued;
            },
            .identifier => {
                parser.leaf();

                return .continued;
            },
            .paren_open => return parser.expression_start(&.{}),
            .percent => {
                parser.asm_register();
                parser.value = .of(.other, head, .{ .index = 0 });

                return .continued;
            },
            else => {},
        }

        cursor.report(.asm_operand_invalid);
        cursor.next();
        parser.value = .empty;

        return .continued;
    }

    fn asm_register(parser: *Parser) void {
        assert(parser.cursor.current == .percent);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.next();
        cursor.expect(.identifier);

        if (cursor.allow(.dot)) cursor.expect_after(.identifier);
    }

    fn asm_memory_resume(parser: *Parser, state: *AsmMemory) Resumed {
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        parser.asm_sign_check(state.is_signed);

        const started: Resumed = stage: switch (state.stage) {
            .start => {
                cursor.expect(.bracket_open);
                state.head = cursor.span();
                state.is_register = cursor.current == .percent;

                break :stage parser.asm_part_start(state, .segment);
            },
            .segment => {
                parser.asm_segment_check(state);

                if (!cursor.allow(.colon)) continue :stage .base;

                break :stage parser.asm_part_start(state, .base);
            },
            .base => switch (cursor.current orelse .newline) {
                .minus, .plus => {
                    cursor.next();

                    break :stage parser.asm_part_start(state, .index);
                },
                else => continue :stage .close,
            },
            .index => switch (cursor.current orelse .newline) {
                .greater_greater, .less_less, .star => {
                    cursor.next();

                    break :stage parser.asm_part_start(state, .scale);
                },
                else => continue :stage .scale,
            },
            .scale => switch (cursor.current orelse .newline) {
                .minus, .plus => {
                    cursor.next();

                    break :stage parser.asm_part_start(state, .close);
                },
                else => continue :stage .close,
            },
            .close => {
                cursor.expect(.bracket_close);

                if (!cursor.allow(.colon)) continue :stage .finish;

                state.is_signed = false;
                state.stage = .finish;

                break :stage parser.type_start(&.{});
            },
            .finish => {
                parser.value = .of(.other, state.head, .{ .index = 0 });

                return .returned;
            },
        };

        return started;
    }

    fn asm_part_start(parser: *Parser, state: *AsmMemory, stage: AsmMemory.Stage) Resumed {
        assert(parser.task_count > 0);
        assert(stage != .start);

        state.is_signed = parser.asm_signs();
        state.stage = stage;

        return parser.asm_operand_start(false);
    }

    fn asm_segment_check(parser: *Parser, state: *const AsmMemory) void {
        assert(state.stage == .segment);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (cursor.current != .colon) return;
        if (state.is_register) return;

        if (!state.is_signed) {
            if (parser.value.shape == .none) return;
        }

        cursor.report_at(state.head, .asm_segment_invalid);
    }
};

const chain_count_max: u32 = 1_024;
const nest_count_max: u32 = 16_384;
const path_bytes_max: u32 = 1_024;
const path_spaces: []const u8 = " \t\r\n";
const precedence_unary: u8 = 8;
const token_resume_count_max: u32 = 1 << 10;

fn diagnostic_precedes(_: void, first: Diagnostic, second: Diagnostic) bool {
    assert(first.span.length <= std.math.maxInt(u32) - first.span.offset);
    assert(second.span.length <= std.math.maxInt(u32) - second.span.offset);

    return first.span.offset < second.span.offset;
}

fn diagnostics_settle(tree: *Tree, is_muted: bool) void {
    assert(tree.diagnostics.count() <= tree.diagnostics.capacity());

    const held = tree.diagnostics.slice();

    std.sort.block(Diagnostic, held, {}, diagnostic_precedes);

    var kept: u32 = 0;

    for (held) |diagnostic| {
        if (is_muted) {
            if (is_late(.of_u8(diagnostic.detail))) continue;
        }

        if (kept > 0) {
            if (held[kept - 1].span.offset == diagnostic.span.offset) continue;
        }

        held[kept] = diagnostic;
        kept += 1;
    }

    tree.diagnostics.truncate(kept);

    assert(tree.diagnostics.count() == kept);
}

fn is_blank_name(text: []const u8) bool {
    assert(text.len > 0);

    return std.mem.eql(u8, text, "_");
}

fn is_cast_start(kind: ?Kind) bool {
    const held = kind orelse return false;

    assert(held.is_token());

    return switch (held) {
        .bracket_open, .caret, .proc_keyword => true,
        else => false,
    };
}

fn is_index_separator(kind: ?Kind) bool {
    const held = kind orelse return false;

    assert(held.is_token());

    return switch (held) {
        .colon, .dot_dot, .dot_dot_equal, .dot_dot_less => true,
        else => false,
    };
}

fn is_late(tag: Tag) bool {
    assert(@backingInt(tag) <= std.math.maxInt(u8));

    return switch (tag) {
        .declaration_only,
        .import_collection_base,
        .import_collection_missing,
        .import_collection_system,
        .import_path_invalid,
        => true,
        else => false,
    };
}

fn is_leaf(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .character,
        .context_keyword,
        .float,
        .identifier,
        .minus_minus_minus,
        .number,
        .text,
        .typeid_keyword,
        => true,
        else => false,
    };
}

fn is_postfix(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .arrow,
        .bracket_open,
        .caret,
        .dot,
        .or_break_keyword,
        .or_continue_keyword,
        .or_return_keyword,
        .paren_open,
        => true,
        else => false,
    };
}

fn is_record(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .bit_field_type, .enum_type, .procedure_group, .struct_type, .union_type => true,
        else => false,
    };
}

fn names_instruction(kind: Kind) bool {
    assert(kind.is_token());

    if (kind == .identifier) return true;
    return kind.token_kind() == .keyword;
}

fn parse_diagnostics_test(source: []const u8) !u32 {
    assert(source.len <= std.math.maxInt(u32));

    const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
    const Tokens = @import("../tokens.zig");
    const lex = @import("lex.zig").lex;
    const raw_of = @import("../raw.zig").raw_of;
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 1024);
    defer tokens.deinit(gpa);

    try lex(source, &tokens);

    var raw: ArrayType(Kind) = try .init(gpa, 1024);
    defer raw.deinit(gpa);

    try raw_of(Kind, tokens.slice(), &raw);

    var events: Events = undefined;

    try events.init(gpa, 4096);
    defer events.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 64, .node_count_max = 1024 });
    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    const structure = parser.build(source, tokens.slice(), raw.const_slice(), &events, &tree);

    try std.testing.expectEqual(Structure.complete, structure);

    tree.verify(Token, tokens.slice(), source);

    const diagnostics: u32 = @intCast(tree.diagnostic_slice().len);

    assert(diagnostics <= 64);

    return diagnostics;
}

test "a do body must start on the same line as its condition or keyword" {
    const accepted = [_][]const u8{
        "package p\nf :: proc(a: bool) {\n\tif a do work()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do work(\n\t)\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do /* inline */ work()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif x := 1;\n\t\tx > 0 do work()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif\n\t\ta do work()\n}\n",
        "package p\nf :: proc(a, b: bool) {\n\tif a { work() } else do work()\n}\n",
        "package p\nf :: proc(a, b: bool) {\n\tif a { work() } else\n\tif b do work()\n}\n",
        "package p\nf :: proc() {\n\tfor do work()\n}\n",
        "package p\nf :: proc() {\n\tfor i in 0..<3 do work()\n}\n",
        "package p\nf :: proc() {\n\twhen ODIN_OS == .Linux do work()\n}\n",
        "package p\nf :: proc() {\n\twhen\n\t\ttrue do work()\n}\n",
        "package p\nwhen true do x :: 1\n",
        "package p\nf :: proc(b: bool) {\n\t" ++
            "if (proc() -> bool { if b do work(); return true })() do work()\n}\n",
    };

    for (accepted) |source| {
        errdefer std.debug.print("unexpected error for: {s}\n", .{source});

        try std.testing.expectEqual(@as(u32, 0), try parse_diagnostics_test(source));
    }

    const rejected = [_][]const u8{
        "package p\nf :: proc(a: bool) {\n\tif a do\n\t\twork()\n}\n",
        "package p\nf :: proc(a, b: bool) {\n\tif a &&\n\t\tb do work()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do /*\n\t*/ work()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do ; \n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do { work() }\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do }\n",
        "package p\nf :: proc(a: bool) {\n\tif a do\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a { work() } else do\n\t\twork()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a { work() } else\n\t\tdo work()\n}\n",
        "package p\nf :: proc(a, b: bool) {\n\tif a { work() } else if b do\n\t\twork()\n}\n",
        "package p\nf :: proc(a, b, c: bool) {\n" ++
            "\tif a { work() } else if b &&\n\t\tc do work()\n}\n",
        "package p\nf :: proc() {\n\tfor do\n\t\twork()\n}\n",
        "package p\nf :: proc() {\n\tfor i in 0..<3 do\n\t\twork()\n}\n",
        "package p\nf :: proc() {\n\tfor i in\n\t\t0..<3 do work()\n}\n",
        "package p\nf :: proc() {\n\tfor\n\t\ti in 0..<3 do work()\n}\n",
        "package p\nf :: proc() {\n\tfor i := 0;\n\t\ti < 3; i += 1 do work()\n}\n",
        "package p\nf :: proc() {\n\twhen ODIN_OS == .Linux do\n\t\twork()\n}\n",
        "package p\nf :: proc() {\n\twhen ODIN_OS == .Linux &&\n\t\ttrue do work()\n}\n",
        "package p\nwhen true do\n\tx :: 1\n",
        "package p\nf :: proc(b: bool) {\n\t" ++
            "if (proc() -> bool {\n\t\tif b do work()\n\t\treturn true\n\t})() do work()\n}\n",
        "package p\nf :: proc(a: bool) {\n\tif a do",
    };

    for (rejected) |source| {
        errdefer std.debug.print("expected error for: {s}\n", .{source});

        try std.testing.expect(try parse_diagnostics_test(source) > 0);
    }
}

test "an expression list standing as a statement is rejected" {
    const accepted = [_][]const u8{
        "package p\nf :: proc() {\n\ta, b := 1, 2\n\ta, b = 2, 1\n}\n",
        "package p\nf :: proc() {\n\ta, b: int = 1, 2\n}\n",
        "package p\nf :: proc() {\n\tfor x in ([]int{1, 2}) {}\n}\n",
        "package p\nf :: proc() {\n\tfor i := 0; i < 3; i, j = i + 1, j + 1 {}\n}\n",
        "package p\nf :: proc() -> (int, int) {\n\treturn 1, 2\n}\n",
    };

    for (accepted) |source| {
        errdefer std.debug.print("unexpected error for: {s}\n", .{source});

        try std.testing.expectEqual(@as(u32, 0), try parse_diagnostics_test(source));
    }

    const rejected = [_][]const u8{
        "package p\nmain :: proc() {\n\ta := 1\n\tb := 2\n\ta, b\n}\n",
        "package p\nmain :: proc() {\n\tfmt.println(a), fmt.println(a)\n}\n",
        "package p\nmain :: proc() {\n\tfor x in []int{1, 2} {\n\t}\n}\n",
        "package p\nmain :: proc() {\n\tfor i := 0; i < 3; i, i {}\n}\n",
        "package p\nmain :: proc() {\n\tfor a, b {}\n}\n",
        "package p\nmain :: proc() {\n\tfor i := 0; i, j {}\n}\n",
        "package p\nmain :: proc() {\n\tfor i := 0; i, j; i += 1 {}\n}\n",
        "package p\nmain :: proc() {\n\tfor ; a, {}\n}\n",
        "for;e,",
        "package p\nmain :: proc() {\n\tif a, b; true {}\n}\n",
        "package p\nmain :: proc() {\n\tif a, b {}\n}\n",
        "package p\nmain :: proc() {\n\tswitch a, b { case 1: }\n}\n",
        "package p\nmain :: proc() {\n\tswitch a, b in v { case int: }\n}\n",
    };

    for (rejected) |source| {
        errdefer std.debug.print("expected error for: {s}\n", .{source});

        try std.testing.expect(try parse_diagnostics_test(source) > 0);
    }
}

test "a header whose last clause is a declaration or assignment is rejected" {
    const accepted = [_][]const u8{
        "package p\nf :: proc() {\n\tif x := 1; x > 0 {}\n}\n",
        "package p\nf :: proc() {\n\tif x = 1; x > 0 {}\n}\n",
        "package p\nf :: proc() {\n\tif ; true {}\n}\n",
        "package p\nf :: proc() {\n\tif work(); true {}\n}\n",
        "package p\nf :: proc() {\n\tif p := (Point{1}); p.a > 0 {}\n}\n",
        "package p\nf :: proc() {\n\tfor {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 0; x < 10; x += 1 {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 0; x < 10; {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 0; ; x += 1 {}\n}\n",
        "package p\nf :: proc() {\n\tfor ; x < 10; {}\n}\n",
        "package p\nf :: proc() {\n\tfor ; ; {}\n}\n",
        "package p\nf :: proc() {\n\tfor x in xs {}\n}\n",
        "package p\nf :: proc() {\n\tfor x, i in xs {}\n}\n",
        "package p\nf :: proc() {\n\tfor &x, i in xs {}\n}\n",
        "package p\nf :: proc() {\n\tfor y := 1; x in 0..<3 {}\n}\n",
        "package p\nf :: proc() {\n\tfor y := 1; x, i in xs {}\n}\n",
        "package p\nf :: proc() {\n\tswitch { case true: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x := v; x { case 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x := v; { case x == 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x = 1; { case x == 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x in v { case int: }\n}\n",
        "package p\nf :: proc() {\n\tswitch &x in v { case int: }\n}\n",
        "package p\nf :: proc() {\n\twhen true {}\n}\n",
    };

    for (accepted) |source| {
        errdefer std.debug.print("unexpected error for: {s}\n", .{source});

        try std.testing.expectEqual(@as(u32, 0), try parse_diagnostics_test(source));
    }

    const rejected = [_][]const u8{
        "package p\nf :: proc() {\n\tif x := 1 {\n\t}\n}\n",
        "package p\nf :: proc() {\n\tif x: int = 1 {}\n}\n",
        "package p\nf :: proc() {\n\tif x :: 1 {}\n}\n",
        "package p\nf :: proc() {\n\tif x = 1 {}\n}\n",
        "package p\nf :: proc() {\n\tif x += 1 {}\n}\n",
        "package p\nf :: proc() {\n\tif x := 1; {}\n}\n",
        "package p\nf :: proc() {\n\tif {}\n}\n",
        "package p\nf :: proc() {\n\tif x := 1; y := 2; y > 0 {}\n}\n",
        "package p\nf :: proc() {\n\tif x := 1; y := 2 {}\n}\n",
        "package p\nf :: proc() {\n\tif x := 1; y = 2 {}\n}\n",
        "package p\nf :: proc() {\n\tif p := Point{1}; p.a > 0 {}\n}\n",
        "package p\nf :: proc() {\n\twhen x := 1 {}\n}\n",
        "package p\nf :: proc() {\n\twhen x := 1; true {}\n}\n",
        "package p\nf :: proc() {\n\twhen x = 1 {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 1 {\n\t}\n}\n",
        "package p\nf :: proc() {\n\tfor x = 1 {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 1; {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 1; ; {}\n}\n",
        "package p\nf :: proc() {\n\tfor x := 0; x < 10 {}\n}\n",
        "package p\nf :: proc() {\n\tfor ; x := 1; {}\n}\n",
        "package p\nf :: proc() {\n\tfor ; x = 1; {}\n}\n",
        "package p\nf :: proc() {\n\tswitch x := 1 { case 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x = 1 { case 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x := 1; y := 2 { case 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch x := 1; y = 2 { case 1: }\n}\n",
        "package p\nf :: proc() {\n\tswitch ; { case true: }\n}\n",
        "package p\nf :: proc() {\n\tswitch y := v; x in y { case int: }\n}\n",
    };

    for (rejected) |source| {
        errdefer std.debug.print("expected error for: {s}\n", .{source});

        try std.testing.expect(try parse_diagnostics_test(source) > 0);
    }
}

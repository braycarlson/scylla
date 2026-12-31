const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Checkpoint = @import("../tree.zig").Checkpoint;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Stream = @import("stream.zig");
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const check = @import("check.zig").check;
const expression = @import("expression.zig");
const lex = @import("lex.zig").lex;
const raw_of = @import("../raw.zig").raw_of;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);
const combinator_node = expression.combinator_node;
const is_layout = Stream.is_layout;
const is_combinator = expression.is_combinator;
const is_loose_postfix = expression.is_loose_postfix;
const is_tight_postfix = expression.is_tight_postfix;
const is_value_operator = expression.is_value_operator;
const opens_a_selector = expression.opens_a_selector;
const word_in_folded = expression.word_in_folded;

pub const Parser = struct {
    custom_value: bool,
    declarations: bool,
    events: *Events,
    nesting: u32,
    outcome: Structure,
    position: u32,
    raw: []const Kind,
    returned: bool,
    significant_next: u32,
    source: []const u8,
    task_count: u32,
    tasks: [task_count_max]Task,
    tokens: []const Token,
    tree: *Tree,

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

        return parser.build_with(source, tokens, raw, events, tree, false);
    }

    pub fn build_declarations(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        return parser.build_with(source, tokens, raw, events, tree, true);
    }

    fn build_with(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        declarations: bool,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);
        assert(raw.len < std.math.maxInt(u32));

        events.clear();
        tree.clear();

        parser.* = .{
            .custom_value = false,
            .declarations = declarations,
            .events = events,
            .nesting = 0,
            .outcome = .complete,
            .position = 0,
            .raw = raw,
            .returned = false,
            .significant_next = 0,
            .source = source,
            .task_count = 0,
            .tasks = undefined,
            .tokens = tokens,
            .tree = tree,
        };

        parser.significant_next = parser.significant_scan(0);

        parser.run();

        assert(parser.task_count == 0);
        assert(parser.nesting == 0);
        assert(!parser.custom_value);

        const recorded = parser.outcome;
        const buffered = events.outcome;
        const replayed = events.replay(tree);
        const checked = check(&parser.view(), tree, declarations);

        if (recorded != .complete) return recorded;
        if (buffered != .complete) return buffered;
        if (replayed != .complete) return replayed;
        return checked;
    }

    fn run(parser: *Parser) void {
        assert(parser.position == 0);
        assert(parser.task_count == 0);

        parser.events.start(.stylesheet);

        var iteration: u32 = 0;

        while (iteration < item_iteration_max) : (iteration += 1) {
            parser.skip_top_layout();

            if (parser.current() == null) break;

            const before = parser.position;
            const task = parser.item_task(true);

            parser.drive(&task);

            if (parser.position == before) parser.emit();

            assert(parser.position > before);
            assert(parser.nesting == 0);
        }

        parser.skip_top_layout();
        parser.events.finish();

        assert(parser.position == parser.count());
    }

    fn drive(parser: *Parser, task: *const Task) void {
        assert(parser.task_count == 0);
        assert(task.* == .at_statement or task.* == .declaration or task.* == .rule_set);
        if (task.* == .at_statement) assert(task.at_statement.top);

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

    fn call(parser: *Parser, task: *const Task) Resumed {
        assert(parser.task_count < task_count_max);
        assert(parser.nesting <= nest_depth_max);

        parser.tasks[parser.task_count] = task.*;
        parser.task_count += 1;

        return .called;
    }

    fn task_resume(parser: *Parser, task: *Task) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());
        assert(task == &parser.tasks[parser.task_count - 1]);

        return switch (task.*) {
            .arguments => |*state| parser.arguments_resume(state),
            .at_statement => |*state| parser.at_statement_resume(state),
            .block => |*state| parser.block_resume(state),
            .call_expression => |*state| parser.call_expression_resume(state),
            .declaration => |*state| parser.declaration_resume(state),
            .grouped_value => |*state| parser.grouped_value_resume(state),
            .keyframe_blocks => |*state| parser.keyframe_blocks_resume(state),
            .loose_suffix => |*state| parser.loose_suffix_resume(state),
            .query => |*state| parser.query_resume(state),
            .query_group => |*state| parser.query_group_resume(state),
            .query_list => |*state| parser.query_list_resume(state),
            .rule_set => |*state| parser.rule_set_resume(state),
            .selector => |*state| parser.selector_resume(state),
            .selector_arguments => |*state| parser.selector_arguments_resume(state),
            .selector_operand => |*state| parser.selector_operand_resume(state),
            .selector_tail => |*state| parser.selector_tail_resume(state),
            .value => |*state| parser.value_resume(state),
            .value_list => |*state| parser.value_list_resume(state),
        };
    }

    fn item_task(parser: *Parser, top: bool) Task {
        assert(parser.position <= parser.count());

        const stream = parser.view();
        const start = parser.significant(parser.position);

        if (!top) assert(parser.kind_at(start) != .brace_close);

        if (stream.at_named(start)) return .{ .at_statement = .{ .top = top } };
        if (parser.declares(start)) return .{ .declaration = .{} };
        return .{ .rule_set = .{} };
    }

    fn declares(parser: *const Parser, start: u32) bool {
        assert(start < parser.count());

        const stream = parser.view();

        if (parser.declarations) {
            if (parser.nesting == 0) {
                const colon = stream.kind_at(stream.next(start + 1));
                const named = stream.raw[start] == .identifier and colon == .colon;

                if (named) return true;
            }
        }

        if (parser.nesting == 0) {
            if (stream.kind_at(stream.next(start + 1)) == .colon_colon) return false;

            if (stream.is_custom(start)) {
                if (parser.braced(start)) return false;
            }
        }

        return stream.opens_a_declaration(start);
    }

    fn braced(parser: *const Parser, start: u32) bool {
        assert(start < parser.count());

        const stream = parser.view();

        const held = stream.extent(start, .{
            .brace_close = true,
            .brace_open = true,
            .semicolon = true,
        });

        return stream.kind_at(held.end) == .brace_open;
    }

    fn view(parser: *const Parser) Stream {
        assert(parser.raw.len == parser.tokens.len);

        return .{ .raw = parser.raw, .source = parser.source, .tokens = parser.tokens };
    }

    fn advance_to(parser: *Parser, end: u32) void {
        assert(end <= parser.count());

        for (0..parser.steps()) |_| {
            if (parser.significant(parser.position) >= end) break;

            parser.bump();
        }
    }

    fn rule_set_resume(parser: *Parser, state: *RuleSet) Resumed {
        if (state.stage == .selector) assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        switch (state.stage) {
            .start => {
                const nested = parser.nesting > 0;
                const start = parser.significant(parser.position);

                const extent = parser.view().extent(start, .{
                    .brace_close = nested,
                    .brace_open = true,
                    .semicolon = nested,
                });

                state.end = extent.end;

                parser.open(.rule_set);
                parser.open(.selectors);
            },
            .selector => {
                if (parser.position == state.before) return parser.rule_set_block(state);
                if (!parser.eat(.comma)) return parser.rule_set_block(state);
            },
            .block => {
                parser.events.finish();

                return .returned;
            },
        }

        if (!parser.iterate(&state.iteration)) return parser.rule_set_block(state);

        state.before = parser.position;
        state.stage = .selector;

        return parser.call(&.{ .selector = .{} });
    }

    fn rule_set_block(parser: *Parser, state: *RuleSet) Resumed {
        assert(state.stage != .block);
        assert(state.end <= parser.count());

        parser.events.finish();
        parser.advance_to(state.end);

        if (parser.at(.brace_open)) {
            state.stage = .block;

            return parser.call(&.{ .block = .{} });
        }

        parser.events.finish();

        return .returned;
    }

    fn declaration_resume(parser: *Parser, state: *Declaration) Resumed {
        if (state.stage == .start) assert(parser.at(.identifier));
        assert(parser.task_count > 0);

        switch (state.stage) {
            .start => {
                assert(!parser.custom_value);

                parser.custom_value = expression.is_custom_name(parser.text_current());

                parser.open(.declaration);
                parser.wrap(.property_name);

                assert(parser.at(.colon) or parser.at(.colon_colon));

                parser.bump();

                state.stage = .values;

                return parser.call(&.{ .value_list = .{ .stop = .declaration } });
            },
            .values => {
                parser.custom_value = false;
                _ = parser.eat(.semicolon);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn block_resume(parser: *Parser, state: *Block) Resumed {
        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                parser.open(.block);
                parser.bump();
            },
            .item => {
                assert(parser.nesting > 0);

                if (parser.position == state.before) {
                    parser.bump();
                }
            },
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_layout();

            const kind = parser.current() orelse break;
            if (kind == .brace_close) break;

            if (kind == .semicolon) {
                parser.bump();

                continue;
            }

            state.before = parser.position;
            state.stage = .item;

            return parser.call(&parser.item_task(false));
        }

        _ = parser.eat(.brace_close);

        parser.events.finish();
        parser.ascend();

        return .returned;
    }

    fn selector_resume(parser: *Parser, state: *Selector) Resumed {
        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                state.left = parser.anchor();
                state.stage = .operand;

                return parser.call(&.{ .selector_operand = .{} });
            },
            .operand => {
                if (!parser.returned) {
                    parser.ascend();

                    return .returned;
                }
            },
            .suffix => assert(state.left != null),
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            const spaced = parser.separated();
            const kind = parser.current() orelse break;

            if (is_combinator(kind)) {
                parser.bump();
                state.stage = .suffix;

                return parser.call(&.{
                    .selector_tail = .{ .left = state.left.?, .kind = combinator_node(kind) },
                });
            }

            if (spaced) {
                if (!opens_a_selector(kind)) break;

                state.stage = .suffix;

                return parser.call(&.{
                    .selector_tail = .{ .left = state.left.?, .kind = .descendant_selector },
                });
            }

            if (is_tight_postfix(kind)) {
                parser.class_suffix(state.left.?);

                continue;
            }

            if (!is_loose_postfix(kind)) break;

            state.stage = .suffix;

            return parser.call(&.{ .loose_suffix = .{ .checkpoint = state.left.?, .kind = kind } });
        }

        parser.ascend();

        return .returned;
    }

    fn selector_tail_resume(parser: *Parser, state: *SelectorTail) Resumed {
        assert(state.kind.is_node());

        switch (state.stage) {
            .start => {
                state.right = parser.anchor();
                state.stage = .operand;

                return parser.call(&.{ .selector_operand = .{} });
            },
            .operand => {
                parser.tight_suffixes(state.right.?);
                parser.enclose(state.left, state.kind);

                return .returned;
            },
        }
    }

    fn selector_operand_resume(parser: *Parser, state: *SelectorOperand) Resumed {
        assert(parser.task_count > 0);

        switch (state.stage) {
            .start => {
                const kind = parser.current() orelse {
                    parser.returned = false;

                    return .returned;
                };

                if (is_combinator(kind)) {
                    state.chain = parser.anchor();
                    state.position_first = parser.position;

                    return parser.chain_advance(state);
                }

                if (parser.operand_inline(kind)) {
                    parser.returned = true;

                    return .returned;
                }

                if (!is_loose_postfix(kind)) {
                    parser.returned = false;

                    return .returned;
                }

                state.stage = .loose;

                return parser.call(&.{
                    .loose_suffix = .{ .checkpoint = parser.anchor(), .kind = kind },
                });
            },
            .loose => assert(state.levels == 0),
            .chain_loose => parser.chain_close(state),
        }

        parser.returned = true;

        return .returned;
    }

    fn operand_inline(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(!is_combinator(kind));

        switch (kind) {
            .ampersand => parser.wrap(.nesting_selector),
            .identifier => parser.wrap(.tag_name),
            .star => parser.wrap(.universal_selector),
            .dot => parser.class_suffix(parser.anchor()),
            else => return false,
        }

        return true;
    }

    fn chain_advance(parser: *Parser, state: *SelectorOperand) Resumed {
        assert(state.stage == .start);
        assert(state.chain != null);

        for (0..parser.steps()) |_| {
            state.levels += 1;
            state.position_last = parser.position;

            parser.bump();
            state.right = parser.anchor();

            const kind = parser.current() orelse break;

            if (is_combinator(kind)) {
                _ = parser.anchor();

                continue;
            }

            if (parser.operand_inline(kind)) break;
            if (!is_loose_postfix(kind)) break;

            state.stage = .chain_loose;

            return parser.call(&.{
                .loose_suffix = .{ .checkpoint = parser.anchor(), .kind = kind },
            });
        }

        parser.chain_close(state);
        parser.returned = true;

        return .returned;
    }

    fn chain_close(parser: *Parser, state: *SelectorOperand) void {
        assert(state.levels > 0);
        assert(state.position_first <= state.position_last);

        parser.tight_suffixes(state.right.?);

        var position = state.position_last;
        var level = state.levels;

        for (0..state.levels) |_| {
            level -= 1;

            const offset: u64 = position - state.position_first;
            const index = state.chain.?.index + offset + 2 * @as(u64, level);
            const held = @min(index, parser.events.count());
            const checkpoint: Checkpoint = .{ .index = @intCast(held) };

            parser.enclose(checkpoint, combinator_node(parser.raw[position]));

            if (level == 0) break;

            position = parser.significant_before(position);
        }

        assert(level == 0);
        assert(position == state.position_first);
    }

    fn significant_before(parser: *const Parser, position: u32) u32 {
        assert(position > 0);
        assert(position < parser.count());

        var held = position - 1;

        while (held > 0) : (held -= 1) {
            if (!is_layout(parser.raw[held])) break;
        }

        assert(is_combinator(parser.raw[held]));

        return held;
    }

    fn loose_suffix_resume(parser: *Parser, state: *LooseSuffix) Resumed {
        assert(is_loose_postfix(state.kind));

        switch (state.stage) {
            .start => return parser.loose_suffix_open(state),
            .arguments => {
                const node: Kind = if (state.kind == .colon)
                    .pseudo_class_selector
                else
                    .pseudo_element_selector;

                parser.enclose(state.checkpoint, node);
            },
            .value => {
                if (parser.at(.identifier)) {
                    if (word_in_folded(&attribute_flags, parser.text_current())) parser.bump();
                }

                _ = parser.eat(.bracket_close);

                parser.enclose(state.checkpoint, .attribute_selector);
            },
        }

        return .returned;
    }

    fn loose_suffix_open(parser: *Parser, state: *LooseSuffix) Resumed {
        assert(state.stage == .start);
        assert(parser.current() == state.kind);

        parser.bump();

        switch (state.kind) {
            .hash => {
                if (parser.at(.identifier)) parser.wrap(.id_name);

                parser.enclose(state.checkpoint, .id_selector);

                return .returned;
            },
            .colon => {
                const text = parser.text_current();
                const literal = word_in_folded(&expression.selector_literals, text);
                const mode = pseudo_argument_mode(text);

                parser.class_name(literal);
                state.stage = .arguments;

                return parser.call(&.{ .selector_arguments = .{ .mode = mode } });
            },
            .colon_colon => {
                if (parser.at(.identifier)) parser.wrap(.tag_name);

                state.stage = .arguments;

                return parser.call(&.{ .selector_arguments = .{ .mode = .plain } });
            },
            else => return parser.loose_suffix_attribute(state),
        }
    }

    fn loose_suffix_attribute(parser: *Parser, state: *LooseSuffix) Resumed {
        assert(state.stage == .start);
        assert(state.kind == .bracket_open);

        parser.attribute_name();

        const operator = parser.current() orelse .error_token;

        if (is_attribute_operator(operator)) {
            parser.bump();
            state.stage = .value;

            return parser.call(&.{ .value = .{} });
        }

        _ = parser.eat(.bracket_close);

        parser.enclose(state.checkpoint, .attribute_selector);

        return .returned;
    }

    fn selector_arguments_resume(parser: *Parser, state: *SelectorArguments) Resumed {
        assert(state.iteration <= parser.steps());

        switch (state.stage) {
            .start => {
                if (parser.separated()) return .returned;
                if (!parser.at(.paren_open)) return .returned;

                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                parser.open(.arguments);
                parser.bump();

                if (state.mode == .nth_of) parser.nth_head();
            },
            .item, .of => {
                if (parser.position == state.before) parser.bump();
            },
        }

        if (state.mode == .nth_of) return parser.nth_arguments_next(state);
        return parser.selector_arguments_next(state);
    }

    fn selector_arguments_next(parser: *Parser, state: *SelectorArguments) Resumed {
        assert(state.mode != .nth_of);
        assert(parser.nesting > 0);

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse break;
            if (kind == .paren_close) break;

            const plus = state.mode == .nth_plain and parser.nth_plain_leading_plus();
            const separates = plus or kind == .comma;

            if (separates) {
                parser.bump();

                continue;
            }

            const plain_binary = state.mode == .nth_plain and parser.nth_plain_binary();
            const selects = !plain_binary and (opens_a_selector(kind) or is_combinator(kind));

            state.before = parser.position;
            state.stage = .item;

            if (selects) return parser.call(&.{ .selector = .{} });
            return parser.call(&.{ .value = .{} });
        }

        return parser.arguments_close();
    }

    fn nth_plain_leading_plus(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        if (!parser.at(.plus)) return false;
        if (parser.ahead(1) != .identifier) return false;

        const sign = parser.ahead(2);
        return sign == .minus or sign == .plus;
    }

    fn nth_plain_binary(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        if (!parser.at(.identifier)) return false;

        const sign = parser.ahead(1);
        return sign == .minus or sign == .plus;
    }

    fn nth_arguments_next(parser: *Parser, state: *SelectorArguments) Resumed {
        assert(state.mode == .nth_of);
        assert(parser.nesting > 0);

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse break;
            if (kind == .paren_close) break;

            if (state.saw_of) {
                if (kind == .comma) {
                    parser.bump();

                    continue;
                }

                state.before = parser.position;
                state.stage = .of;

                return parser.call(&.{ .selector = .{} });
            }

            if (kind == .identifier) {
                state.saw_of = expression.word_is(&.{
                    .text = parser.text_current(),
                    .word = "of",
                });
            }

            parser.bump();
        }

        return parser.arguments_close();
    }

    fn arguments_close(parser: *Parser) Resumed {
        assert(parser.nesting > 0);
        assert(parser.task_count > 0);

        _ = parser.eat(.paren_close);

        parser.events.finish();
        parser.ascend();

        return .returned;
    }

    fn nth_head(parser: *Parser) void {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        if (parser.at(.number)) {
            if (parser.ahead(1) == .paren_close) {
                parser.numeric(.integer_value);

                return;
            }
        }

        parser.nth_notation();
    }

    fn nth_notation(parser: *Parser) void {
        assert(parser.nesting > 0);

        const start = parser.significant(parser.position);
        const end = parser.nth_notation_end(start);

        if (start >= end) return;

        parser.open(.plain_value);

        for (0..parser.steps()) |_| {
            if (parser.significant(parser.position) >= end) break;

            parser.bump();
        }

        parser.events.finish();

        assert(parser.position <= parser.count());
    }

    fn nth_notation_end(parser: *const Parser, start: u32) u32 {
        assert(start <= parser.count());

        const held = parser.view();

        const extent = held.extent(start, .{
            .brace_close = true,
            .brace_open = true,
            .semicolon = true,
        });

        var end = start;

        while (end < extent.end) : (end += 1) {
            if (held.raw[end] == .paren_close) break;
            if (held.names(end, "of")) break;
        }

        assert(end >= start);
        assert(end <= parser.count());

        return end;
    }

    fn value_list_resume(parser: *Parser, state: *ValueList) Resumed {
        if (state.depth > 0) assert(parser.custom_value or state.grouped);

        if (state.stage == .value) {
            assert(state.before <= parser.position);

            if (parser.position == state.before) {
                parser.bump();
            }
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse break;
            const allows_brace = parser.custom_value or state.grouped;

            if (allows_brace) {
                if (parser.value_brace(state, kind)) continue;
            }

            if (state.depth == 0) {
                if (state.stop.holds(kind)) break;

                if (state.stop == .declaration) {
                    if (kind == .bang) {
                        parser.important();

                        continue;
                    }
                }
            }

            if (kind == .comma) {
                parser.bump();

                continue;
            }

            state.before = parser.position;
            state.stage = .value;

            return parser.call(&.{ .value = .{} });
        }

        return .returned;
    }

    fn value_brace(parser: *Parser, state: *ValueList, kind: Kind) bool {
        assert(parser.custom_value or state.grouped);
        assert(kind.is_token());

        switch (kind) {
            .brace_open => state.depth += 1,
            .brace_close => {
                if (state.depth == 0) return false;

                state.depth -= 1;
            },
            .semicolon => {
                if (state.depth == 0) return false;
            },
            else => return false,
        }

        parser.bump();

        return true;
    }

    fn value_resume(parser: *Parser, state: *Value) Resumed {
        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                state.checkpoint = parser.anchor();

                switch (parser.value_atom()) {
                    .none => {
                        parser.ascend();

                        return .returned;
                    },
                    .done => {},
                    .call => |task| {
                        state.stage = .atom;

                        return parser.call(&task);
                    },
                }
            },
            .atom => assert(state.checkpoint != null),
            .operand => parser.enclose(state.checkpoint.?, .binary_expression),
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            const kind = parser.current() orelse break;
            if (!is_value_operator(kind)) break;

            parser.bump();

            switch (parser.value_atom()) {
                .none, .done => {},
                .call => |task| {
                    state.stage = .operand;

                    return parser.call(&task);
                },
            }

            parser.enclose(state.checkpoint.?, .binary_expression);
        }

        parser.ascend();

        return .returned;
    }

    fn value_atom(parser: *Parser) Atom {
        assert(parser.nesting > 0);

        const kind = parser.current() orelse return .none;

        assert(kind.is_token());

        switch (kind) {
            .bracket_open => return .{ .call = .{ .grouped_value = .{ .node = .grid_value } } },
            .dot => {
                if (!parser.follows_number_dot()) return .none;

                parser.wrap(.plain_value);
            },
            .float => parser.numeric(.float_value),
            .hash => {
                if (!parser.opens_a_color()) return .none;

                parser.color_value();
            },
            .identifier => return parser.plain_or_call(),
            .number => parser.numeric(.integer_value),
            .paren_open => return .{
                .call = .{ .grouped_value = .{ .node = .parenthesized_value } },
            },
            .slash => {
                if (!parser.opens_a_plain_value()) return .none;
                return parser.plain_or_call();
            },
            .star => parser.wrap(.plain_value),
            .text => parser.wrap(.string_value),
            .url => parser.wrap(.plain_value),
            else => return .none,
        }

        return .done;
    }

    fn follows_number_dot(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        const position = parser.significant(parser.position);
        if (position == 0) return false;
        if (position >= parser.count()) return false;
        if (!parser.adjacent(position)) return false;
        return parser.raw[position - 1] == .number;
    }

    fn numeric(parser: *Parser, kind: Kind) void {
        assert(parser.current() != null);
        assert(kind.is_node());

        parser.open(kind);
        parser.bump();

        if (parser.kind_at(parser.position) == .unit) parser.wrap(.unit_node);

        parser.events.finish();
    }

    fn important(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.at(.bang));

        parser.open(.important);
        parser.bump();

        if (parser.at(.identifier)) {
            if (expression.word_is(&.{ .text = parser.text_current(), .word = "important" })) {
                parser.bump();
            }
        }

        parser.events.finish();
    }

    fn opens_a_color(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.at(.hash));

        const next = parser.significant(parser.position) + 1;
        if (next >= parser.count()) return false;
        if (!parser.adjacent(next)) return false;

        return switch (parser.raw[next]) {
            .float, .identifier, .number, .unit => true,
            else => false,
        };
    }

    fn color_value(parser: *Parser) void {
        assert(parser.nesting > 0);
        assert(parser.at(.hash));

        parser.open(.color_value);
        parser.bump();

        const start: u32 = if (parser.position < parser.tokens.len)
            parser.tokens[parser.position].offset
        else
            @intCast(parser.source.len);

        if (expression.hex_end(parser.source, start)) |end| {
            parser.consume_through(end);
        } else {
            parser.bump();
        }

        parser.events.finish();
    }

    fn grouped_value_resume(parser: *Parser, state: *GroupedValue) Resumed {
        if (state.stage == .values) assert(parser.nesting > 0);
        assert(state.node == .grid_value or state.node == .parenthesized_value);

        const grid = state.node == .grid_value;

        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                parser.open(state.node);
                parser.bump();
                state.stage = .values;

                const stop: Stop = if (grid) .bracket else .paren;
                return parser.call(&.{ .value_list = .{ .grouped = true, .stop = stop } });
            },
            .values => {
                const closer: Kind = if (grid) .bracket_close else .paren_close;

                _ = parser.eat(closer);

                parser.events.finish();
                parser.ascend();

                return .returned;
            },
        }
    }

    fn opens_a_plain_value(parser: *Parser) bool {
        assert(parser.at(.slash));

        const position = parser.significant(parser.position);

        assert(position < parser.tokens.len);

        const start = parser.tokens[position].offset;
        const end = expression.plain_value_end(parser.source, start) orelse return false;

        return end > start;
    }

    fn plain_or_call(parser: *Parser) Atom {
        assert(parser.nesting > 0);

        const position = parser.significant(parser.position);

        assert(position < parser.tokens.len);

        const start = parser.tokens[position].offset;
        const plain = expression.plain_value_end(parser.source, start) orelse 0;
        const name_end = expression.identifier_end(parser.source, start) orelse 0;

        if (name_end >= plain) {
            if (name_end < parser.source.len) {
                if (parser.source[name_end] == '(') return .{ .call = .{ .call_expression = .{} } };
            }
        }

        parser.open(.plain_value);
        parser.consume_through(@max(plain, name_end));
        parser.events.finish();

        return .done;
    }

    fn call_expression_resume(parser: *Parser, state: *CallExpression) Resumed {
        assert(parser.task_count > 0);

        switch (state.stage) {
            .start => {
                assert(parser.at(.identifier));

                const locates = expression.word_is(&.{
                    .text = parser.text_current(),
                    .word = "url",
                });

                parser.open(.call_expression);
                parser.wrap(.function_name);

                state.stage = .arguments;

                const argument_kind: CallArgKind = if (locates)
                    .url
                else if (state.is_query)
                    .query
                else
                    .value;

                return parser.call(&.{ .arguments = .{ .kind = argument_kind } });
            },
            .arguments => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn arguments_resume(parser: *Parser, state: *Arguments) Resumed {
        if (state.brace_depth > 0) assert(state.kind != .url);

        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                parser.open(.arguments);
                parser.bump();
            },
            .value => {
                assert(parser.nesting > 0);

                if (parser.position == state.before) parser.bump();
            },
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse break;

            if (state.kind != .url) {
                if (parser.arguments_brace(state, kind)) continue;
            }

            switch (kind) {
                .paren_close => {
                    if (state.brace_depth == 0) break;

                    parser.bump();

                    continue;
                },
                .comma, .semicolon => {
                    parser.bump();

                    continue;
                },
                else => {},
            }

            state.before = parser.position;
            state.stage = .value;

            return parser.call(&.{ .value = .{} });
        }

        return parser.arguments_close();
    }

    fn arguments_brace(parser: *Parser, state: *Arguments, kind: Kind) bool {
        assert(state.kind != .url);
        assert(kind.is_token());

        switch (kind) {
            .brace_open => state.brace_depth += 1,
            .brace_close => {
                if (state.brace_depth == 0) return false;

                state.brace_depth -= 1;
            },
            else => return false,
        }

        parser.bump();

        return true;
    }

    fn at_statement_resume(parser: *Parser, state: *AtStatement) Resumed {
        assert(parser.task_count > 0);
        if (state.stage != .start) assert(parser.nesting > 0);

        stage: switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                const mark = parser.significant(parser.position);

                const extent = parser.view().extent(mark + 2, .{
                    .brace_close = !state.top,
                    .brace_open = true,
                    .semicolon = true,
                });

                state.end = extent.end;
                state.form = parser.form_of(state.top);

                parser.statement_head(state.form);
                state.stage = .first;

                if (parser.statement_first(state.form)) |task| return parser.call(&task);

                continue :stage .first;
            },
            .first => {
                state.stage = .second;

                if (state.form == .import) {
                    return parser.call(&.{
                        .query_list = .{ .mode = .import_tail, .stop = .declaration },
                    });
                }

                continue :stage .second;
            },
            .second => if (parser.at_statement_close(state)) |task| return parser.call(&task),
            .tail => {},
        }

        parser.events.finish();
        parser.ascend();

        return .returned;
    }

    fn at_statement_close(parser: *Parser, state: *AtStatement) ?Task {
        assert(state.stage == .second);
        assert(parser.nesting > 0);

        const framed = state.form == .keyframes or state.form == .keyframes_vendor;

        if (framed) {
            if (parser.raw[parser.position - 1] == .brace_close) return null;
        }

        parser.advance_to(state.end);

        if (parser.at(.brace_open)) {
            state.stage = .tail;

            return .{ .block = .{} };
        }

        _ = parser.eat(.semicolon);

        return null;
    }

    fn form_of(parser: *Parser, top: bool) Form {
        assert(parser.at(.at));
        assert(parser.nesting > 0);

        const text = parser.text_at(parser.significant(parser.position) + 1);

        for (forms) |held| {
            if (expression.word_is(&.{ .text = text, .word = held.name })) return held.form;
        }

        if (expression.names_keyframes(text)) return .keyframes_vendor;
        if (top) return .at_rule;
        if (parser.opens_a_postcss_statement()) return .postcss;
        return .at_rule;
    }

    fn statement_head(parser: *Parser, form: Form) void {
        assert(parser.at(.at));
        assert(form.node().is_node());

        parser.open(form.node());

        switch (form) {
            .charset, .import, .media, .supports => parser.at_mark(),
            .namespace => {
                parser.at_mark();

                if (parser.at(.identifier)) {
                    if (!parser.names_a_call()) parser.wrap(.namespace_name);
                }
            },
            .keyframes, .keyframes_vendor => {
                if (form == .keyframes) {
                    parser.at_mark();
                } else {
                    parser.skip_trivia();
                    parser.at_keyword();
                }

                if (parser.at(.identifier)) parser.wrap(.keyframes_name);
                if (parser.at(.text)) parser.keyframes_string();
            },
            .at_rule, .postcss => parser.at_keyword(),
        }
    }

    fn statement_first(parser: *Parser, form: Form) ?Task {
        assert(parser.nesting > 0);
        assert(parser.task_count > 0);

        return switch (form) {
            .charset, .import, .namespace => parser.statement_value_first(),
            .media => .{ .query_list = .{ .mode = .media, .stop = .query } },
            .at_rule => .{ .query_list = .{ .mode = .generic, .stop = .query } },
            .supports => .{ .query = .{ .mode = .supports } },
            .keyframes, .keyframes_vendor => parser.keyframes_first(),
            .postcss => .{ .value_list = .{ .stop = .block } },
        };
    }

    fn statement_value_first(parser: *Parser) ?Task {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse return null;

        return switch (kind) {
            .brace_close, .brace_open, .semicolon => null,
            else => .{ .value = .{} },
        };
    }

    fn keyframes_string(parser: *Parser) void {
        assert(parser.at(.text));
        assert(parser.nesting > 0);

        parser.open(.keyframes_name);
        parser.wrap(.string_value);
        parser.events.finish();
    }

    fn keyframes_first(parser: *Parser) ?Task {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        if (parser.at(.brace_open)) return .{ .keyframe_blocks = .{} };
        return null;
    }

    fn at_mark(parser: *Parser) void {
        assert(parser.nesting > 0);
        assert(parser.at(.at));

        parser.bump();
        _ = parser.eat(.identifier);
    }

    fn at_keyword(parser: *Parser) void {
        assert(parser.at(.at));
        assert(parser.position <= parser.count());

        parser.open(.at_keyword);
        parser.emit();

        if (parser.kind_at(parser.position) == .identifier) parser.emit();

        parser.events.finish();
    }

    fn names_a_call(parser: *Parser) bool {
        assert(parser.at(.identifier));
        assert(parser.position <= parser.count());

        return parser.view().calls(parser.significant(parser.position));
    }

    fn opens_a_postcss_statement(parser: *Parser) bool {
        assert(parser.at(.at));
        assert(parser.nesting > 0);

        var depth: u32 = 0;
        var position = parser.significant(parser.position) +| 2;
        var carried = false;
        var candidate = false;

        for (0..scan_step_max) |_| {
            const kind = parser.kind_at(position) orelse break;

            position += 1;

            if (closes_a_group(kind)) {
                depth -|= 1;

                continue;
            }

            if (opens_a_group(kind)) {
                if (depth == 0) {
                    if (carried) candidate = true;
                }

                carried = depth == 0;
                depth += 1;

                continue;
            }

            if (is_layout(kind)) continue;
            if (kind == .brace_open) return false;

            if (depth == 0) {
                if (kind == .brace_close) break;
                if (kind == .semicolon) break;

                if (kind == .comma) {
                    carried = false;

                    continue;
                }
            }

            if (!postcss_value_token(kind)) return false;
            if (depth > 0) continue;

            if (kind != .identifier) {
                candidate = true;
                carried = true;

                continue;
            }

            if (is_query_link(parser.text_at(position - 1))) {
                carried = false;

                continue;
            }

            if (carried) candidate = true;

            carried = true;
        }

        return candidate;
    }

    fn keyframe_blocks_resume(parser: *Parser, state: *KeyframeBlocks) Resumed {
        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                parser.open(.keyframe_block_list);
                parser.bump();
            },
            .block => {
                parser.events.finish();

                if (parser.position == state.before) parser.bump();
            },
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_layout();

            const kind = parser.current() orelse break;
            if (kind == .brace_close) break;

            state.before = parser.position;

            parser.keyframe_head();

            if (parser.at(.brace_open)) {
                state.stage = .block;

                return parser.call(&.{ .block = .{} });
            }

            parser.events.finish();

            if (parser.position == state.before) parser.bump();
        }

        _ = parser.eat(.brace_close);

        parser.events.finish();
        parser.ascend();

        return .returned;
    }

    fn keyframe_head(parser: *Parser) void {
        assert(parser.nesting > 0);

        const kind = parser.current().?;

        assert(kind != .brace_close);

        parser.open(.keyframe_block);

        switch (kind) {
            .identifier => parser.keyframe_selector(),
            .number => parser.numeric(.integer_value),
            .brace_open => {},
            else => parser.bump(),
        }
    }

    fn keyframe_selector(parser: *Parser) void {
        assert(parser.at(.identifier));

        const text = parser.text_current();

        assert(text.len > 0);

        if (expression.word_is(&.{ .text = text, .word = "from" })) {
            parser.wrap(.from);

            return;
        }

        if (expression.word_is(&.{ .text = text, .word = "to" })) {
            parser.wrap(.to);

            return;
        }

        parser.bump();
    }

    fn query_list_resume(parser: *Parser, state: *QueryList) Resumed {
        if (state.depth > 0) {
            assert(state.mode == .generic);
            assert(state.stop == .paren);
        }

        if (state.stage != .start) {
            if (parser.position == state.before) parser.bump();
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse break;

            if (parser.query_list_delim(state, kind)) |stop| {
                if (stop) break;

                continue;
            }

            if (parser.query_list_next(state, kind)) |task| return parser.call(&task);
        }

        return .returned;
    }

    fn query_list_delim(parser: *Parser, state: *QueryList, kind: Kind) ?bool {
        assert(parser.nesting > 0);
        assert(kind.is_token());

        if (state.mode == .generic) {
            if (state.stop == .paren) {
                if (parser.query_list_brace(state, kind)) return false;
            }
        }

        const closes = state.depth > 0 and kind == .paren_close;
        const passes = closes or kind == .comma;

        if (state.depth == 0) {
            if (state.stop.holds(kind)) return true;
        }

        if (passes) {
            parser.bump();

            return false;
        }

        return null;
    }

    fn query_list_brace(parser: *Parser, state: *QueryList, kind: Kind) bool {
        assert(state.mode == .generic);
        assert(state.stop == .paren);

        switch (kind) {
            .brace_open => state.depth += 1,
            .brace_close => {
                if (state.depth == 0) return false;

                state.depth -= 1;
            },
            else => return false,
        }

        parser.bump();

        return true;
    }

    fn query_list_next(parser: *Parser, state: *QueryList, kind: Kind) ?Task {
        assert(parser.nesting > 0);
        assert(kind.is_token());

        if (state.mode == .generic) {
            if (kind == .bracket_open) {
                state.before = parser.position;
                state.stage = .query;

                return .{ .grouped_value = .{ .node = .grid_value } };
            }
        }

        if (state.mode == .import_tail) {
            if (state.import_stage != .media) {
                switch (parser.import_modifier_step(state, kind)) {
                    .consumed => return null,
                    .call => |task| return task,
                    .none => {},
                }
            }
        }

        const query_mode: QueryMode = if (state.mode == .generic) .generic else .media;

        state.before = parser.position;
        state.stage = .query;

        return .{ .query = .{ .mode = query_mode } };
    }

    fn import_modifier_step(parser: *Parser, state: *QueryList, kind: Kind) ImportStep {
        assert(state.mode == .import_tail);
        assert(state.import_stage != .media);

        if (kind == .identifier) {
            const text = parser.text_current();

            if (state.import_stage == .layer) {
                if (expression.word_is(&.{ .text = text, .word = "layer" })) {
                    state.import_stage = .supports;

                    if (parser.names_a_call()) {
                        state.before = parser.position;
                        state.stage = .modifier;

                        return .{ .call = .{
                            .call_expression = .{ .is_query = true },
                        } };
                    }

                    parser.wrap(.keyword_query);

                    return .consumed;
                }
            }

            if (parser.names_a_call()) {
                if (expression.word_is(&.{ .text = text, .word = "supports" })) {
                    state.import_stage = .media;
                    state.before = parser.position;
                    state.stage = .modifier;

                    return .{ .call = .{
                        .query_group = .{
                            .mode = .supports,
                            .node = .parenthesized_query,
                            .prefixed = true,
                        },
                    } };
                }
            }
        }

        state.import_stage = .media;

        return .none;
    }

    fn query_resume(parser: *Parser, state: *Query) Resumed {
        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.bump();

                    return .returned;
                }

                state.checkpoint = parser.anchor();

                if (parser.query_unary_open(state)) |task| {
                    state.stage = .first;

                    return parser.call(&task);
                }

                parser.query_unary_close(state);
            },
            .first => parser.query_unary_close(state),
            .joined => {
                parser.query_unary_close(state);
                parser.enclose(state.checkpoint.?, .binary_query);
            },
        }

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            if (parser.current() != .identifier) break;
            if (!word_in_folded(&expression.query_joins, parser.text_current())) break;

            parser.bump();

            if (parser.query_unary_open(state)) |task| {
                state.stage = .joined;

                return parser.call(&task);
            }

            parser.query_unary_close(state);
            parser.enclose(state.checkpoint.?, .binary_query);
        }

        parser.ascend();

        return .returned;
    }

    fn query_unary_open(parser: *Parser, state: *Query) ?Task {
        assert(parser.nesting > 0);
        assert(state.checkpoint != null);

        state.unary = null;

        if (parser.current() == .identifier) {
            if (word_in_folded(&expression.query_prefixes, parser.text_current())) {
                state.unary = parser.anchor();
                parser.bump();
            }
        }

        return parser.query_atom(state.mode);
    }

    fn query_unary_close(parser: *Parser, state: *Query) void {
        assert(state.checkpoint != null);
        assert(parser.nesting > 0);

        const unary = state.unary orelse return;

        parser.enclose(unary, .unary_query);
        state.unary = null;
    }

    fn query_atom(parser: *Parser, mode: QueryMode) ?Task {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse return null;

        assert(kind.is_token());

        switch (kind) {
            .identifier => return parser.query_atom_ident(mode),
            .paren_open => {
                const node: Kind = if (parser.opens_a_feature())
                    .feature_query
                else
                    .parenthesized_query;

                return .{ .query_group = .{ .mode = mode, .node = node } };
            },
            else => return null,
        }
    }

    fn query_atom_ident(parser: *Parser, mode: QueryMode) ?Task {
        assert(parser.at(.identifier));
        assert(parser.nesting > 0);

        if (!parser.names_a_call()) {
            parser.wrap(.keyword_query);

            return null;
        }

        const text = parser.text_current();

        if (mode == .supports) {
            if (expression.word_is(&.{ .text = text, .word = "selector" })) {
                return .{ .query_group = .{ .mode = mode, .node = .selector_query } };
            }
        }

        if (expression.word_is(&.{ .text = text, .word = "supports" })) {
            return .{
                .query_group = .{
                    .mode = .supports,
                    .node = .parenthesized_query,
                    .prefixed = true,
                },
            };
        }

        return .{ .call_expression = .{ .is_query = true } };
    }

    fn opens_a_feature(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.at(.paren_open));

        if (parser.ahead(1) != .identifier) return false;

        const colon = parser.ahead(2) orelse return false;
        if (colon == .colon) return true;

        const name = parser.view().next(parser.significant(parser.position) + 1);
        return colon == .colon_colon and parser.view().is_custom(name);
    }

    fn query_group_resume(parser: *Parser, state: *QueryGroup) Resumed {
        assert(state.node.is_node());
        assert(parser.nesting > 0);

        switch (state.stage) {
            .start => return parser.query_group_start(state),
            .inner => return parser.query_group_close(state),
            .range => {
                if (parser.position == state.before) parser.bump();
                return parser.query_range_next(state);
            },
        }
    }

    fn query_group_close(parser: *Parser, state: *const QueryGroup) Resumed {
        assert(state.end <= parser.count());
        assert(parser.nesting > 0);

        parser.advance_to(state.end);

        _ = parser.eat(.paren_close);

        parser.events.finish();

        return .returned;
    }

    fn query_group_start(parser: *Parser, state: *QueryGroup) Resumed {
        assert(state.stage == .start);
        assert(parser.nesting > 0);

        parser.open(state.node);
        parser.bump();

        const named = state.prefixed or state.node == .selector_query;

        if (named) parser.bump();

        assert(parser.raw[parser.position - 1] == .paren_open);

        state.end = parser.view().closer(parser.position - 1) orelse parser.count();
        state.stage = .inner;

        switch (state.node) {
            .selector_query => return parser.call(&.{ .selector = .{} }),
            .feature_query => return parser.query_feature_values(state),
            else => {
                if (state.prefixed) {
                    if (parser.at(.identifier)) {
                        const colon = parser.ahead(1);
                        const custom = expression.is_custom_name(parser.text_current());
                        const declared = colon == .colon or (custom and colon == .colon_colon);

                        if (declared) return parser.query_feature_values(state);
                    }
                }

                if (parser.opens_a_range()) {
                    state.stage = .range;

                    return parser.query_range_next(state);
                }

                if (state.mode == .generic) {
                    return parser.call(&.{
                        .query_list = .{ .mode = .generic, .stop = .paren },
                    });
                }

                return parser.call(&.{ .query = .{ .mode = state.mode } });
            },
        }
    }

    fn query_feature_values(parser: *Parser, state: *QueryGroup) Resumed {
        assert(parser.nesting > 0);
        assert(parser.at(.identifier));

        parser.wrap(.feature_name);

        assert(parser.at(.colon) or parser.at(.colon_colon));

        parser.bump();

        return parser.call(&.{
            .value_list = .{ .grouped = state.mode == .generic, .stop = .paren },
        });
    }

    fn opens_a_range(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        var depth: u32 = 0;
        var position = parser.significant(parser.position);

        for (0..scan_step_max) |_| {
            const kind = parser.kind_at(position) orelse return false;

            switch (kind) {
                .bracket_open, .paren_open => depth += 1,
                .bracket_close, .paren_close => {
                    if (depth == 0) return false;

                    depth -= 1;
                },
                .equal, .greater, .less => if (depth == 0) return true,
                .brace_close, .brace_open, .semicolon => if (depth == 0) return false,
                else => {},
            }

            position = parser.significant(position + 1);
        }

        return false;
    }

    fn query_range_next(parser: *Parser, state: *QueryGroup) Resumed {
        assert(state.node == .parenthesized_query);
        assert(parser.nesting > 0);

        while (parser.iterate(&state.iteration)) {
            assert(state.iteration <= parser.steps());

            parser.skip_trivia();

            const kind = parser.current() orelse break;

            switch (kind) {
                .brace_close, .brace_open, .paren_close, .semicolon => break,
                .equal, .greater, .less => {
                    parser.bump();

                    continue;
                },
                else => {},
            }

            state.before = parser.position;

            return parser.call(&.{ .value = .{} });
        }

        return parser.query_group_close(state);
    }

    fn class_suffix(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.at(.dot));
        assert(checkpoint.index <= parser.events.count());

        parser.bump();

        parser.class_name(false);
        parser.enclose(checkpoint, .class_selector);
    }

    fn class_name(parser: *Parser, literal: bool) void {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        parser.open(.class_name);

        if (parser.at(.identifier)) {
            const escaped = std.mem.findScalar(u8, parser.text_current(), '\\') != null;
            const verbatim = literal or escaped;

            if (verbatim) {
                parser.bump();
            } else {
                parser.wrap(.identifier_node);
            }
        }

        parser.events.finish();
    }

    fn tight_suffixes(parser: *Parser, checkpoint: Checkpoint) void {
        assert(checkpoint.index <= parser.events.count());

        for (0..parser.steps()) |_| {
            if (parser.separated()) break;

            const kind = parser.current() orelse break;
            if (!is_tight_postfix(kind)) break;

            parser.class_suffix(checkpoint);
        }
    }

    fn attribute_name(parser: *Parser) void {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        parser.open(.attribute_name);

        if (parser.attribute_namespaced()) {
            switch (parser.current().?) {
                .identifier => parser.wrap(.tag_name),
                .star => parser.wrap(.universal_selector),
                .pipe => {},
                else => unreachable,
            }

            assert(parser.at(.pipe));

            parser.bump();

            assert(parser.at(.identifier));

            parser.wrap(.tag_name);
        } else {
            if (parser.at(.identifier)) parser.bump();
        }

        parser.events.finish();
    }

    fn attribute_namespaced(parser: *Parser) bool {
        assert(parser.nesting > 0);
        assert(parser.position <= parser.count());

        const first = parser.current() orelse return false;

        return switch (first) {
            .pipe => parser.ahead(1) == .identifier,
            .identifier, .star => parser.ahead(1) == .pipe and parser.ahead(2) == .identifier,
            else => false,
        };
    }

    fn wrap(parser: *Parser, kind: Kind) void {
        assert(parser.current() != null);
        assert(kind.is_node());

        parser.open(kind);
        parser.emit();
        parser.events.finish();
    }

    fn consume_through(parser: *Parser, end: u32) void {
        assert(parser.position <= parser.count());
        assert(end <= parser.source.len);

        parser.skip_trivia();

        const before = parser.position;

        for (0..parser.steps()) |_| {
            if (parser.position >= parser.tokens.len) break;
            if (parser.tokens[parser.position].end() > end) break;

            parser.emit();
        }

        if (parser.position == before) parser.emit();
    }

    fn enclose(parser: *Parser, checkpoint: Checkpoint, kind: Kind) void {
        assert(kind.is_node());
        assert(checkpoint.index <= parser.events.count());

        parser.events.start_at(checkpoint, kind);
        parser.events.finish();
    }

    fn descend(parser: *Parser) bool {
        assert(parser.task_count > 0);
        assert(parser.nesting <= nest_depth_max);

        if (parser.nesting >= nest_depth_max) {
            parser.outcome = .too_deep;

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

    fn iterate(parser: *const Parser, iteration: *u32) bool {
        assert(parser.count() < std.math.maxInt(u32));
        assert(iteration.* <= parser.steps());

        if (iteration.* == parser.steps()) return false;

        iteration.* += 1;

        return true;
    }

    fn eat(parser: *Parser, kind: Kind) bool {
        assert(parser.position <= parser.count());
        assert(kind.is_token());

        if (!parser.at(kind)) return false;

        parser.bump();

        return true;
    }

    fn bump(parser: *Parser) void {
        assert(parser.position <= parser.count());

        parser.skip_trivia();

        const before = parser.position;

        parser.emit();

        if (before < parser.count()) assert(parser.position == before + 1);
    }

    fn open(parser: *Parser, kind: Kind) void {
        assert(parser.position <= parser.count());
        assert(kind.is_node());

        parser.settle();
        parser.events.start(kind);
    }

    fn anchor(parser: *Parser) Checkpoint {
        parser.settle();

        const checkpoint = parser.events.checkpoint();

        assert(checkpoint.index <= parser.events.count());

        return checkpoint;
    }

    fn settle(parser: *Parser) void {
        assert(parser.significant_next <= parser.count());
        assert(parser.position <= parser.significant_next);

        if (parser.current() == null) return;

        parser.skip_trivia();
    }

    fn skip_top_layout(parser: *Parser) void {
        assert(parser.nesting == 0);
        assert(parser.position <= parser.count());

        for (0..parser.steps()) |_| {
            parser.skip_layout();

            if (parser.at_cdo()) {
                parser.emit_layout();
                parser.emit_layout();
                parser.emit_layout();

                continue;
            }

            if (parser.at_cdc()) {
                parser.emit_layout();
                parser.emit_layout();

                continue;
            }

            break;
        }
    }

    fn at_cdo(parser: *const Parser) bool {
        assert(parser.raw.len == parser.tokens.len);
        assert(parser.position <= parser.count());

        const position = parser.position;
        if (parser.kind_at(position) != .less) return false;
        if (parser.kind_at(position + 1) != .bang) return false;
        if (!parser.adjacent(position + 1)) return false;
        if (parser.kind_at(position + 2) != .identifier) return false;
        if (!parser.adjacent(position + 2)) return false;
        return std.mem.eql(u8, parser.text_at(position + 2), "--");
    }

    fn at_cdc(parser: *const Parser) bool {
        assert(parser.raw.len == parser.tokens.len);
        assert(parser.position <= parser.count());

        const position = parser.position;
        if (parser.kind_at(position) != .identifier) return false;
        if (!std.mem.eql(u8, parser.text_at(position), "--")) return false;
        if (parser.kind_at(position + 1) != .greater) return false;
        return parser.adjacent(position + 1);
    }

    fn skip_layout(parser: *Parser) void {
        assert(parser.position <= parser.significant_next);
        assert(parser.position <= parser.count());

        for (0..parser.steps()) |_| {
            parser.skip_trivia();

            if (!parser.at_line_comment()) break;

            parser.skip_line_comment();
        }
    }

    fn at_line_comment(parser: *Parser) bool {
        assert(parser.raw.len == parser.tokens.len);
        assert(parser.position <= parser.count());

        if (parser.kind_at(parser.position) != .slash) return false;
        if (parser.kind_at(parser.position + 1) != .slash) return false;
        return parser.adjacent(parser.position + 1);
    }

    fn skip_line_comment(parser: *Parser) void {
        assert(parser.at_line_comment());

        const start = parser.tokens[parser.position].offset;
        const line_end = std.mem.findScalarPos(u8, parser.source, start, '\n');
        const end: u32 = @intCast(line_end orelse parser.source.len);

        for (0..parser.steps()) |_| {
            if (parser.position >= parser.count()) break;
            if (parser.tokens[parser.position].offset >= end) break;

            parser.emit_layout();
        }

        assert(parser.position <= parser.count());
    }

    fn skip_trivia(parser: *Parser) void {
        assert(parser.position <= parser.significant_next);

        for (parser.position..parser.raw.len) |_| {
            if (!is_layout(parser.raw[parser.position])) break;

            parser.emit();
        }

        assert(parser.position == parser.significant_next);
    }

    fn emit(parser: *Parser) void {
        assert(parser.significant_next >= parser.position);
        assert(parser.position <= parser.count());

        const kind = parser.kind_at(parser.position) orelse return;

        if (is_layout(kind)) {
            parser.events.layout(parser.position);
        } else {
            parser.events.token(parser.position);
        }

        parser.advance();
    }

    fn emit_layout(parser: *Parser) void {
        assert(parser.kind_at(parser.position) != .newline);
        assert(parser.position < parser.count());

        parser.events.layout(parser.position);
        parser.advance();
    }

    fn advance(parser: *Parser) void {
        assert(parser.position < parser.count());

        parser.position += 1;

        if (parser.position > parser.significant_next) {
            parser.significant_next = parser.significant_scan(parser.position);
        }

        assert(parser.significant_next >= parser.position);
        assert(parser.significant_next <= parser.count());
    }

    fn separated(parser: *Parser) bool {
        assert(parser.significant_next <= parser.count());

        const held = parser.significant(parser.position);

        assert(held >= parser.position);

        if (held > parser.position) return true;
        if (held == 0) return false;
        if (held >= parser.tokens.len) return false;
        return parser.tokens[held].offset > parser.tokens[held - 1].end();
    }

    fn adjacent(parser: *const Parser, position: u32) bool {
        assert(position <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        if (position == 0) return false;
        if (position >= parser.tokens.len) return false;
        return parser.tokens[position].offset == parser.tokens[position - 1].end();
    }

    fn text_at(parser: *const Parser, position: u32) []const u8 {
        assert(position <= parser.count());
        assert(parser.tokens.len == parser.raw.len);

        if (position >= parser.tokens.len) return "";
        return parser.tokens[position].text(parser.source);
    }

    fn text_current(parser: *Parser) []const u8 {
        const position = parser.significant(parser.position);

        assert(position >= parser.position);
        assert(position <= parser.count());

        return parser.text_at(position);
    }

    fn at(parser: *Parser, kind: Kind) bool {
        assert(parser.position <= parser.count());
        assert(kind.is_token());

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

        const held = parser.kind_at(parser.significant(parser.position));

        if (held) |kind| assert(!is_layout(kind));

        return held;
    }

    fn significant(parser: *Parser, from: u32) u32 {
        assert(parser.significant_next >= parser.position);
        assert(from >= parser.position);

        if (from == parser.position) return parser.significant_next;
        return parser.significant_scan(from);
    }

    fn significant_scan(parser: *const Parser, from: u32) u32 {
        assert(from < std.math.maxInt(u32));

        var position = from;

        while (position < parser.raw.len) : (position += 1) {
            if (!is_layout(parser.raw[position])) break;
        }

        assert(position >= from);
        if (position < parser.raw.len) assert(!is_layout(parser.raw[position]));

        return position;
    }

    fn kind_at(parser: *const Parser, position: u32) ?Kind {
        assert(parser.raw.len == parser.tokens.len);

        if (position >= parser.raw.len) return null;
        return parser.raw[position];
    }

    fn count(parser: *const Parser) u32 {
        assert(parser.raw.len < std.math.maxInt(u32));
        assert(parser.tokens.len == parser.raw.len);

        return @intCast(parser.raw.len);
    }

    fn steps(parser: *const Parser) u32 {
        assert(parser.raw.len < std.math.maxInt(u32));
        assert(parser.tokens.len == parser.raw.len);

        return parser.count() + 1;
    }
};

const Resumed = enum {
    called,
    returned,
};

const Atom = union(enum) {
    none,
    done,
    call: Task,
};

const Form = enum {
    at_rule,
    charset,
    import,
    keyframes,
    keyframes_vendor,
    media,
    namespace,
    postcss,
    supports,

    fn node(form: Form) Kind {
        const kind: Kind = switch (form) {
            .at_rule => .at_rule,
            .charset => .charset_statement,
            .import => .import_statement,
            .keyframes, .keyframes_vendor => .keyframes_statement,
            .media => .media_statement,
            .namespace => .namespace_statement,
            .postcss => .postcss_statement,
            .supports => .supports_statement,
        };

        assert(kind.is_node());

        return kind;
    }
};

const Stop = enum {
    block,
    bracket,
    declaration,
    paren,
    query,

    fn holds(stop: Stop, kind: Kind) bool {
        assert(kind.is_token());

        return switch (stop) {
            .block, .query => kind == .brace_close or kind == .brace_open or kind == .semicolon,
            .bracket => kind == .bracket_close,
            .declaration => kind == .brace_close or kind == .semicolon,
            .paren => kind == .paren_close,
        };
    }
};

const Task = union(enum) {
    arguments: Arguments,
    at_statement: AtStatement,
    block: Block,
    call_expression: CallExpression,
    declaration: Declaration,
    grouped_value: GroupedValue,
    keyframe_blocks: KeyframeBlocks,
    loose_suffix: LooseSuffix,
    query: Query,
    query_group: QueryGroup,
    query_list: QueryList,
    rule_set: RuleSet,
    selector: Selector,
    selector_arguments: SelectorArguments,
    selector_operand: SelectorOperand,
    selector_tail: SelectorTail,
    value: Value,
    value_list: ValueList,
};

const Arguments = struct {
    stage: enum { start, value } = .start,
    kind: CallArgKind = .value,
    iteration: u32 = 0,
    before: u32 = 0,
    brace_depth: u32 = 0,
};

const AtStatement = struct {
    stage: enum { start, first, second, tail } = .start,
    end: u32 = 0,
    form: Form = .at_rule,
    top: bool,
};

const Block = struct {
    stage: enum { start, item } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
};

const ArgMode = enum {
    nth_of,
    nth_plain,
    plain,
};

const CallArgKind = enum {
    query,
    url,
    value,
};

const CallExpression = struct {
    stage: enum { start, arguments } = .start,
    is_query: bool = false,
};

const Declaration = struct {
    stage: enum { start, values } = .start,
};

const GroupedValue = struct {
    stage: enum { start, values } = .start,
    node: Kind,
};

const ImportStage = enum {
    layer,
    media,
    supports,
};

const ImportStep = union(enum) {
    call: Task,
    consumed,
    none,
};

const KeyframeBlocks = struct {
    stage: enum { start, block } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
};

const LooseSuffix = struct {
    stage: enum { start, arguments, value } = .start,
    checkpoint: Checkpoint,
    kind: Kind,
};

const Query = struct {
    stage: enum { start, first, joined } = .start,
    mode: QueryMode = .generic,
    checkpoint: ?Checkpoint = null,
    unary: ?Checkpoint = null,
    iteration: u32 = 0,
};

const QueryGroup = struct {
    stage: enum { start, inner, range } = .start,
    mode: QueryMode = .generic,
    node: Kind,
    prefixed: bool = false,
    end: u32 = 0,
    iteration: u32 = 0,
    before: u32 = 0,
};

const QueryList = struct {
    stage: enum { start, modifier, query } = .start,
    mode: QueryMode = .generic,
    import_stage: ImportStage = .layer,
    stop: Stop,
    iteration: u32 = 0,
    before: u32 = 0,
    depth: u32 = 0,
};

const QueryMode = enum {
    generic,
    import_tail,
    media,
    supports,
};

const RuleSet = struct {
    stage: enum { start, selector, block } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
    end: u32 = 0,
};

const Selector = struct {
    stage: enum { start, operand, suffix } = .start,
    left: ?Checkpoint = null,
    iteration: u32 = 0,
};

const SelectorArguments = struct {
    stage: enum { start, item, of } = .start,
    mode: ArgMode,
    iteration: u32 = 0,
    before: u32 = 0,
    saw_of: bool = false,
};

const SelectorOperand = struct {
    stage: enum { start, loose, chain_loose } = .start,
    chain: ?Checkpoint = null,
    right: ?Checkpoint = null,
    position_first: u32 = 0,
    position_last: u32 = 0,
    levels: u32 = 0,
};

const SelectorTail = struct {
    stage: enum { start, operand } = .start,
    left: Checkpoint,
    right: ?Checkpoint = null,
    kind: Kind,
};

const Value = struct {
    stage: enum { start, atom, operand } = .start,
    checkpoint: ?Checkpoint = null,
    iteration: u32 = 0,
};

const ValueList = struct {
    stage: enum { start, value } = .start,
    stop: Stop,
    grouped: bool = false,
    iteration: u32 = 0,
    before: u32 = 0,
    depth: u32 = 0,
};

const Fixture = struct {
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture) !void {
        const gpa = std.testing.allocator;

        try fixture.events.init(gpa, 1 << 10);
        errdefer fixture.events.deinit(gpa);

        fixture.raw = try .init(gpa, 1 << 8);
        errdefer fixture.raw.deinit(gpa);

        fixture.tokens = try .init(gpa, 1 << 8);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 8,
        });

        assert(fixture.raw.empty());
        assert(fixture.tree.count() == 0);
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = std.testing.allocator;

        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());
        assert(fixture.events.items.capacity() > 0);

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.raw.deinit(gpa);
        fixture.events.deinit(gpa);
    }

    fn kinds(fixture: *Fixture, source: []const u8, declarations: bool) ![]const Tree.Node {
        assert(source.len <= std.math.maxInt(u32));

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        assert(fixture.tokens.count() == fixture.raw.count());

        const built = if (declarations)
            fixture.parser.build_declarations(
                source,
                fixture.tokens.slice(),
                fixture.raw.const_slice(),
                &fixture.events,
                &fixture.tree,
            )
        else
            fixture.parser.build(
                source,
                fixture.tokens.slice(),
                fixture.raw.const_slice(),
                &fixture.events,
                &fixture.tree,
            );

        try std.testing.expectEqual(Structure.complete, built);

        return fixture.tree.slice();
    }
};

const forms = [_]struct { form: Form, name: []const u8 }{
    .{ .form = .charset, .name = "charset" },
    .{ .form = .import, .name = "import" },
    .{ .form = .keyframes, .name = "keyframes" },
    .{ .form = .media, .name = "media" },
    .{ .form = .namespace, .name = "namespace" },
    .{ .form = .supports, .name = "supports" },
};

const nest_depth_max: u32 = expression.nest_depth_max;
const task_chain_max: u32 = 4;
const task_count_max: u32 = (nest_depth_max + 1) * task_chain_max;
const scan_step_max: u32 = expression.scan_step_max;
const item_iteration_max: u32 = std.math.maxInt(u32);
const resume_count_max: u64 = std.math.maxInt(u32);
const attribute_flags = [_][]const u8{ "i", "s" };

comptime {
    assert(task_count_max > nest_depth_max);
    assert(scan_step_max > nest_depth_max);
}

fn opens_a_group(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .bracket_open or kind == .paren_open;
}

fn closes_a_group(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .bracket_close or kind == .paren_close;
}

fn is_attribute_operator(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .bar_equal, .caret_equal, .dollar_equal, .equal, .star_equal, .tilde_equal => true,
        else => false,
    };
}

fn pseudo_argument_mode(text: []const u8) ArgMode {
    assert(text.len <= std.math.maxInt(u32));

    if (word_in_folded(&expression.nth_literals, text)) return .nth_of;
    if (word_in_folded(&expression.nth_type_literals, text)) return .nth_plain;
    return .plain;
}

fn is_query_link(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (word_in_folded(&expression.query_joins, text)) return true;
    return word_in_folded(&expression.query_prefixes, text);
}

fn postcss_value_token(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .escape, .float, .hash, .identifier, .number, .text, .unit => true,
        else => false,
    };
}

fn kind_count_of(nodes: []const Tree.Node, kind: Kind) u32 {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(kind.is_node());

    var held: u32 = 0;

    for (nodes) |node| {
        if (node.kind == kind) held += 1;
    }

    assert(held <= nodes.len);

    return held;
}

test "a style value reads as declarations" {
    var fixture: Fixture = undefined;

    try fixture.init();
    defer fixture.deinit();

    const nodes = try fixture.kinds("color: red; margin: 0", true);

    try std.testing.expectEqual(2, kind_count_of(nodes, .declaration));
    try std.testing.expectEqual(0, kind_count_of(nodes, .rule_set));
}

test "a pseudo class prefix stays a declaration in a declaration list" {
    var fixture: Fixture = undefined;

    try fixture.init();
    defer fixture.deinit();

    const list = try fixture.kinds("a:hover {color: red}", true);

    try std.testing.expectEqual(Kind.declaration, list[1].kind);

    const sheet = try fixture.kinds("a:hover {color: red}", false);

    try std.testing.expectEqual(Kind.rule_set, sheet[1].kind);
}

test "a custom property takes a braced value up to its own semicolon" {
    var fixture: Fixture = undefined;

    try fixture.init();
    defer fixture.deinit();

    const source = "a { --x: { color: red; }; --y: blue; --z: {b:c;} --w: d; }";
    const nodes = try fixture.kinds(source, false);

    try std.testing.expectEqual(3, kind_count_of(nodes, .declaration));
    try std.testing.expectEqual(1, kind_count_of(nodes, .rule_set));
    try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);
}

test "a custom value with a closer it never opened is an error" {
    var fixture: Fixture = undefined;

    try fixture.init();
    defer fixture.deinit();

    const sources = [_][]const u8{ "a { --x: ); }", "a { --x: ]; }", "a { --x: (b }" };

    for (sources) |source| {
        _ = try fixture.kinds(source, false);

        try std.testing.expect(fixture.tree.diagnostic_slice().len > 0);
    }

    _ = try fixture.kinds("a { --x: (b; c) [d; e]; }", false);

    try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);
}

test "a nested rule inside a declaration list keeps the sheet reading" {
    var fixture: Fixture = undefined;

    try fixture.init();
    defer fixture.deinit();

    const nodes = try fixture.kinds("@media print { a:hover { color: red } }", true);

    try std.testing.expect(kind_count_of(nodes, .rule_set) > 0);
}

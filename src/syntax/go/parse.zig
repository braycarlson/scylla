const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Cursor = @import("cursor.zig").Cursor;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Events = @import("cursor.zig").Events;
const Kind = @import("kind.zig").Kind;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tree = @import("cursor.zig").Tree;
const expression = @import("expression.zig");
const is_separator = @import("cursor.zig").is_separator;
const repeats = @import("cursor.zig").repeats;

pub const Parser = struct {
    cursor: Cursor,
    expression_level: i32,
    is_list_empty: bool,
    is_right: bool,
    nest_count: u32,
    simple: Simple,
    task_count: u32,
    tasks: [task_count_max]Task,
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

        parser.expression_level = 0;
        parser.is_list_empty = true;
        parser.is_right = false;
        parser.nest_count = 0;
        parser.simple = .empty;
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

        diagnostics_settle(tree, @intCast(source.len));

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

        cursor.events.start(.file);

        const start = cursor.events.mark();

        cursor.begin();
        cursor.mute_on_error();

        const is_packaged = if (cursor.current) |kind| !opens_declaration(kind) else true;

        if (cursor.current != .package_keyword) cursor.report(.unexpected_token);

        cursor.next();
        cursor.name();
        cursor.terminate();
        cursor.mute_on_error();

        if (!is_packaged) cursor.restart(&start);

        var previous: Kind = .import_keyword;

        for (0..cursor.count() + 1) |_| {
            const kind = cursor.current orelse break;

            if (kind == .import_keyword) {
                if (previous != .import_keyword) cursor.report(.invalid_import);
            }

            previous = kind;

            const before = cursor.position;

            parser.declaration(kind);

            assert(cursor.position > before);
        }

        cursor.events.finish();
    }

    fn declaration(parser: *Parser, kind: Kind) void {
        assert(parser.task_count == 0);
        assert(parser.cursor.current == kind);

        switch (kind) {
            .const_keyword, .import_keyword, .type_keyword, .var_keyword => {
                parser.drive(&.{ .general_declaration = .{ .keyword = kind } });
            },
            .func_keyword => parser.drive(&.{ .function_declaration = .{} }),
            else => {
                parser.cursor.report(.unexpected_token);
                parser.cursor.advance(.declaration);
            },
        }

        assert(parser.task_count == 0);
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

                    parser.task_count = depth - 1;
                },
            }
        }

        assert(parser.task_count == 0);
        if (parser.cursor.outcome != .too_deep) assert(parser.nest_count == 0);
    }

    fn call(parser: *Parser, task: *const Task) Resumed {
        assert(parser.task_count < task_count_max);
        assert(parser.nest_count <= nest_count_max + nest_excess_max);

        parser.tasks[parser.task_count] = task.*;
        parser.task_count += 1;

        if (parser.task_count == task_count_max) parser.cursor.stop();

        return .called;
    }

    fn task_resume(parser: *Parser, task: *Task) Resumed {
        assert(parser.task_count > 0);
        assert(task == &parser.tasks[parser.task_count - 1]);

        return switch (task.*) {
            .block => |*state| parser.block_resume(state),
            .call_statement => |*state| parser.call_statement_resume(state),
            .expression => |*state| parser.expression_resume(state),
            .for_statement => |*state| parser.for_resume(state),
            .function_declaration => |*state| parser.function_declaration_resume(state),
            .function_type => |*state| parser.function_type_resume(state),
            .general_declaration => |*state| parser.general_declaration_resume(state),
            .if_statement => |*state| parser.if_resume(state),
            .index => |*state| parser.index_resume(state),
            .interface_type => |*state| parser.interface_type_resume(state),
            .literal_value => |*state| parser.literal_value_resume(state),
            .name_bracket => |*state| parser.name_bracket_resume(state),
            .return_statement => |*state| parser.return_resume(state),
            .select_statement => |*state| parser.select_resume(state),
            .signature => |*state| parser.signature_resume(state),
            .simple_statement => |*state| parser.simple_statement_resume(state),
            .struct_type => |*state| parser.struct_type_resume(state),
            .switch_statement => |*state| parser.switch_resume(state),
            .type_expression => |*state| parser.type_resume(state),
            .type_specification => |*state| parser.type_specification_resume(state),
            .type_union => |*state| parser.type_union_resume(state),
            .value_specification => |*state| parser.value_specification_resume(state),
        };
    }

    fn general_declaration_resume(parser: *Parser, state: *GeneralDeclaration) Resumed {
        assert(parser.task_count > 0);
        assert(state.keyword.is_token());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.gen_decl);
                cursor.next();
                state.stage = .finish;

                if (cursor.current != .paren_open) return parser.specification_call(state);

                cursor.next();
                state.stage = .group;

                continue :stage .group;
            },
            .group => {
                switch (cursor.current orelse .paren_close) {
                    .paren_close => {},
                    else => return parser.specification_call(state),
                }

                cursor.expect(.paren_close);
                cursor.terminate();

                continue :stage .finish;
            },
            .finish => {
                cursor.events.finish();
                if (state.is_statement) cursor.events.finish();

                return .returned;
            },
        }
    }

    fn specification_call(parser: *Parser, state: *const GeneralDeclaration) Resumed {
        assert(parser.task_count > 0);
        assert(state.stage != .start);

        return switch (state.keyword) {
            .const_keyword => parser.call(&.{ .value_specification = .{ .is_constant = true } }),
            .type_keyword => parser.call(&.{ .type_specification = .{} }),
            .var_keyword => parser.call(&.{ .value_specification = .{ .is_constant = false } }),
            .import_keyword => parser.call(&.{ .value_specification = .{ .stage = .import } }),
            else => unreachable,
        };
    }

    fn import_specification(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.nest_count <= nest_count_max);

        const cursor = &parser.cursor;

        cursor.events.start(.import_spec);

        switch (cursor.current orelse .error_token) {
            .dot, .identifier => cursor.leaf(.ident),
            else => {},
        }

        switch (cursor.current orelse .error_token) {
            .string_literal => cursor.leaf(.basic_lit),
            .identifier, .number, .rune_literal => {
                cursor.report(.invalid_import);
                cursor.next();
            },
            else => {
                cursor.report(.invalid_import);
                cursor.advance(.expression);
            },
        }

        cursor.events.finish();
        cursor.terminate();
    }

    fn value_specification_resume(parser: *Parser, state: *ValueSpecification) Resumed {
        assert(parser.task_count > 0);
        if (state.stage == .import) assert(!state.is_constant);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .import => {
                parser.import_specification();

                return .returned;
            },
            .start => {
                cursor.events.start(.value_spec);
                parser.name_list();
                state.stage = .assignment;

                if (parser.value_type_is_absent(state)) continue :stage .assignment;
                if (parser.type_start() == .called) return .called;

                continue :stage .assignment;
            },
            .assignment => {
                if (cursor.current != .equal) continue :stage .finish;

                cursor.next();
                state.stage = .values;

                if (parser.expression_start(&.right) == .called) return .called;

                continue :stage .values;
            },
            .values => {
                if (cursor.current != .comma) continue :stage .finish;

                cursor.next();

                return parser.expression_start(&.right);
            },
            .finish => {
                cursor.events.finish();
                cursor.terminate();

                return .returned;
            },
        }
    }

    fn value_type_is_absent(parser: *Parser, state: *const ValueSpecification) bool {
        assert(state.stage == .assignment);
        assert(parser.task_count > 0);

        if (state.is_constant) return !parser.type_follows();
        return parser.cursor.current == .equal;
    }

    fn name_list(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        cursor.name();

        for (cursor.position..cursor.count() + 1) |_| {
            if (cursor.current != .comma) return;

            cursor.next();
            cursor.name();
        }

        assert(cursor.current != .comma);
    }

    fn type_specification_resume(parser: *Parser, state: *TypeSpecification) Resumed {
        assert(parser.task_count > 0);
        assert(parser.nest_count <= nest_count_max);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => return parser.type_specification_start(state),
            .bracketed => {
                parser.expression_level -= 1;

                continue :stage .decision;
            },
            .decision => return parser.type_specification_decide(state),
            .element => {
                cursor.events.finish();

                continue :stage .finish;
            },
            .parameters => {
                if (cursor.current == .equal) cursor.next();

                state.stage = .finish;

                if (parser.type_start() == .called) return .called;

                continue :stage .finish;
            },
            .finish => {
                cursor.events.finish();
                cursor.terminate();

                return .returned;
            },
        }
    }

    fn type_specification_start(parser: *Parser, state: *TypeSpecification) Resumed {
        assert(parser.task_count > 0);
        assert(state.stage == .start);

        const cursor = &parser.cursor;

        cursor.events.start(.type_spec);
        cursor.name();

        if (cursor.current != .bracket_open) {
            state.stage = .parameters;

            return .continued;
        }

        if (cursor.peek() != .identifier) {
            state.stage = .finish;

            return parser.call(&.{ .type_expression = .{
                .head = cursor.position,
                .origin = cursor.here(),
                .stage = .array,
            } });
        }

        state.anchor = cursor.events.checkpoint();
        cursor.next();
        state.head = cursor.position;
        state.name = cursor.here();
        cursor.leaf(.ident);
        parser.value = .of(.ident, state.head, state.name);

        if (cursor.current == .bracket_open) {
            state.stage = .decision;

            return .continued;
        }

        parser.expression_level += 1;
        state.stage = .bracketed;

        if (parser.operand_ends(expression.precedence_lowest)) {
            parser.nest_check(1);

            return .continued;
        }

        return parser.call(&.{ .expression = .{
            .head = state.head,
            .operand = state.name,
            .operand_head = state.head,
            .origin = state.name,
            .stage = .postfix,
            .was_right = parser.is_right,
        } });
    }

    fn type_specification_decide(parser: *Parser, state: *TypeSpecification) Resumed {
        assert(parser.task_count > 0);
        assert(state.stage == .bracketed or state.stage == .decision);

        const cursor = &parser.cursor;

        const is_generic = switch (parser.value.split) {
            .always => true,
            .needs_comma => cursor.current == .comma,
            .none => parser.value.kind == .ident and cursor.current != .bracket_close,
        };

        if (is_generic) {
            const is_named = parser.value.kind != .ident;

            if (is_named) parser.type_constraint_release(state);

            cursor.events.start_at(state.anchor, .field_list);
            state.stage = .parameters;

            return parser.call(&.{ .signature = .{
                .entry = state.name,
                .entry_head = state.head,
                .head = state.head,
                .role = .type_parameters,
                .stage = if (is_named) .named else .name,
            } });
        }

        cursor.events.start_at(state.anchor, .array_type);

        if (cursor.current == .comma) {
            cursor.report_expected(.bracket_close);
            cursor.next();
        }

        cursor.expect(.bracket_close);
        state.stage = .element;

        return parser.type_start();
    }

    fn type_constraint_release(parser: *Parser, state: *const TypeSpecification) void {
        assert(parser.value.split != .none);
        assert(state.head < parser.cursor.count());

        const events = parser.cursor.events;
        const released = events.wrappers_release(state.name) orelse return;

        const kind: Kind = switch (events.slice()[released.index].start.kind) {
            .binary_expr => .star_expr,
            .call_expr => .paren_expr,
            else => unreachable,
        };

        events.rename(released, kind);
        parser.value.origin = released;
    }

    fn function_declaration_resume(parser: *Parser, state: *FunctionDeclaration) Resumed {
        assert(parser.task_count == 1);
        assert(parser.nest_count == 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.func_decl);
                cursor.events.start(.func_type);
                cursor.next();

                state.has_receiver = cursor.current == .paren_open;
                state.stage = .name;

                if (!state.has_receiver) continue :stage .name;
                return parser.call(&.{ .signature = .{ .role = .receiver } });
            },
            .name => {
                cursor.name();
                state.bracket = cursor.position;
                state.stage = .type_parameters;

                if (cursor.current != .bracket_open) continue :stage .parameters;
                return parser.call(&.{ .signature = .{ .role = .type_parameters } });
            },
            .type_parameters => {
                if (state.has_receiver) {
                    if (!parser.is_list_empty) cursor.report_at(state.bracket, .unexpected_token);
                }

                continue :stage .parameters;
            },
            .parameters => {
                state.stage = .body;

                return parser.call(&.{ .signature = .{ .is_wrapped = true } });
            },
            .body => {
                const kind = cursor.current orelse .error_token;

                if (is_separator(kind)) {
                    cursor.next();
                    if (cursor.current != .brace_open) continue :stage .finish;

                    cursor.report(.unexpected_token);
                }

                state.stage = .terminator;

                if (cursor.current != .brace_open) continue :stage .terminator;
                return parser.call(&.{ .block = .{} });
            },
            .terminator => {
                cursor.terminate();

                continue :stage .finish;
            },
            .finish => {
                cursor.events.finish();

                return .returned;
            },
        }
    }

    fn function_type_start(parser: *Parser) Resumed {
        assert(parser.cursor.current == .func_keyword);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.events.start(.func_type);
        cursor.next();

        if (cursor.current == .bracket_open) {
            return parser.call(&.{ .function_type = .{ .bracket = cursor.position } });
        }

        return parser.call(&.{ .signature = .{ .is_wrapped = true } });
    }

    fn function_type_resume(parser: *Parser, state: *FunctionType) Resumed {
        assert(parser.task_count > 0);
        assert(state.bracket < parser.cursor.count());

        switch (state.stage) {
            .type_parameters => {
                state.stage = .parameters;

                return parser.call(&.{ .signature = .{ .role = .type_parameters } });
            },
            .parameters => {
                if (!parser.is_list_empty) {
                    parser.cursor.report_at(state.bracket, .unexpected_token);
                }

                state.stage = .finish;

                return parser.call(&.{ .signature = .{ .is_wrapped = true } });
            },
            .finish => return .returned,
        }
    }

    fn signature_resume(parser: *Parser, state: *Signature) Resumed {
        assert(parser.task_count > 0);
        if (state.is_wrapped) assert(state.role != .type_parameters);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.field_list);
                cursor.expect(state.role.opener());
                state.head = cursor.position;

                continue :stage .entry;
            },
            .entry => {
                const kind = cursor.current orelse continue :stage .close;

                if (kind == state.role.closer()) continue :stage .close;

                return parser.entry_start(state, kind);
            },
            .name => return parser.entry_name_resume(state),
            .bracket => {
                state.stage = if (parser.value.kind == .array_type) .named else .typed;

                return .continued;
            },
            .dots, .dots_named => {
                cursor.events.finish();
                parser.value = .of(.ellipsis, state.dots, state.entry);
                state.stage = if (state.stage == .dots) .typed else .named;

                return .continued;
            },
            .named, .typed => {
                if (parser.entry_union_start(state) == .called) return .called;

                parser.entry_finish(state);

                continue :stage .separator;
            },
            .separator => {
                if (!cursor.at_comma(state.role.closer())) continue :stage .close;

                cursor.next();
                state.stage = .entry;

                return .continued;
            },
            .close => {
                parser.entries_close(state);

                if (state.role == .parameters) return parser.result_start(state);

                continue :stage .finish;
            },
            .result => {
                cursor.events.finish();
                cursor.events.finish();

                continue :stage .finish;
            },
            .finish => {
                if (state.is_wrapped) cursor.events.finish();

                return .returned;
            },
        }
    }

    fn entry_start(parser: *Parser, state: *Signature, kind: Kind) Resumed {
        assert(state.stage == .entry or state.stage == .start);
        assert(parser.cursor.current == kind);

        const cursor = &parser.cursor;

        state.entry = cursor.here();
        state.entry_head = cursor.position;

        if (kind == .identifier) {
            cursor.leaf(.ident);
            state.stage = .name;

            return parser.entry_name_resume(state);
        }

        if (expression.starts_type(kind)) {
            state.stage = .typed;

            return parser.type_start();
        }

        if (kind == .dot_dot_dot) {
            state.stage = .dots;

            return parser.dots_start(state);
        }

        if (kind == .tilde) {
            if (state.role == .type_parameters) {
                state.stage = .typed;

                return parser.call(&.{ .type_union = .{} });
            }
        }

        cursor.report_expected(.paren_close);
        cursor.advance(.expression);
        state.stage = .separator;

        return .continued;
    }

    fn dots_start(parser: *Parser, state: *Signature) Resumed {
        assert(parser.cursor.current == .dot_dot_dot);
        assert(state.stage == .dots or state.stage == .dots_named);

        state.dots = parser.cursor.position;
        parser.cursor.events.start(.ellipsis);
        parser.cursor.next();

        return parser.type_start();
    }

    fn entry_name_resume(parser: *Parser, state: *Signature) Resumed {
        assert(state.stage == .name);
        assert(parser.task_count > 0);

        const has_type_sets = state.role == .type_parameters;
        const kind = parser.cursor.current orelse .error_token;

        switch (kind) {
            .bar => if (has_type_sets) {
                state.stage = .typed;

                return parser.call(&.{ .type_union = .{
                    .head = state.entry_head,
                    .origin = state.entry,
                    .stage = .operator,
                } });
            },
            .bracket_open => {
                state.stage = .bracket;

                return parser.call(&.{ .name_bracket = .{
                    .head = state.entry_head,
                    .origin = state.entry,
                } });
            },
            .dot => {
                state.stage = .typed;

                return parser.selector_type_resume(state.entry_head, state.entry);
            },
            .dot_dot_dot => {
                state.stage = .dots_named;

                return parser.dots_start(state);
            },
            .tilde => if (has_type_sets) {
                state.stage = .named;

                return parser.call(&.{ .type_union = .{} });
            },
            else => if (expression.starts_type(kind)) {
                state.stage = .named;

                return parser.type_start();
            },
        }

        parser.entry_name_finish(state);
        state.stage = .separator;

        return .continued;
    }

    fn entry_union_start(parser: *Parser, state: *const Signature) Resumed {
        assert(state.stage == .named or state.stage == .typed);
        assert(parser.task_count > 0);

        if (state.role != .type_parameters) return .continued;
        if (parser.cursor.current != .bar) return .continued;
        if (parser.value.kind == .ellipsis) return .continued;

        return parser.call(&.{ .type_union = .{
            .head = parser.value.head,
            .origin = parser.value.origin,
            .stage = .operator,
        } });
    }

    fn entry_name_finish(parser: *Parser, state: *Signature) void {
        assert(state.stage == .name);
        assert(state.entry_head < parser.cursor.count());

        parser.cursor.enclose(state.entry, .field);

        if (state.names == null) state.names = state.entry;
        if (state.variadic != sentinel) state.is_followed = true;

        state.has_entries = true;
    }

    fn entry_finish(parser: *Parser, state: *Signature) void {
        assert(state.stage == .named or state.stage == .typed);
        assert(state.entry_head < parser.cursor.count());

        const is_named = state.stage == .named;
        const names = if (is_named) state.names else null;

        if (names) |first| parser.names_unwrap(&.{ .first = first, .limit = state.entry });

        parser.cursor.enclose(names orelse state.entry, .field);

        if (is_named) {
            state.has_named = true;
        } else {
            if (state.unnamed == sentinel) state.unnamed = state.entry_head;
        }

        if (state.variadic != sentinel) {
            state.is_followed = true;
        } else if (parser.value.kind == .ellipsis) {
            state.is_followed = state.has_named and state.names != null;
            state.variadic = parser.value.head;
        } else {}

        state.has_entries = true;
        state.names = null;
    }

    fn names_unwrap(parser: *Parser, run: *const NameRun) void {
        assert(run.first.index <= run.limit.index);
        assert(run.limit.index <= parser.cursor.events.count());

        const events = parser.cursor.events;
        var name = run.first;

        for (run.first.index..run.limit.index) |_| {
            if (name.index >= run.limit.index) return;

            const wrapper = events.unwrap(name) orelse return;

            name = .{ .index = wrapper.index + 1 };

            for (events.slice()[name.index..run.limit.index]) |event| {
                switch (event) {
                    .layout, .token => name.index += 1,
                    .anchor, .finish, .start, .tombstone => break,
                }
            }
        }

        assert(name.index >= run.limit.index);
    }

    fn entries_close(parser: *Parser, state: *const Signature) void {
        assert(parser.task_count > 0);
        if (state.has_named) assert(state.has_entries);

        const cursor = &parser.cursor;

        if (state.has_entries) {
            parser.entries_check(state);
        } else {
            if (state.role == .type_parameters) cursor.report(.expected_identifier);
        }

        cursor.expect(state.role.closer());
        cursor.events.finish();
        parser.is_list_empty = !state.has_entries;
    }

    fn entries_check(parser: *Parser, state: *const Signature) void {
        assert(state.has_entries);
        assert(state.head < parser.cursor.count());

        const cursor = &parser.cursor;
        const has_unnamed = state.unnamed != sentinel;
        const is_generic = state.role == .type_parameters;

        if (state.has_named) {
            if (has_unnamed) {
                cursor.report_at(state.unnamed, .missing_parameter_name);
            } else {
                if (state.names != null) cursor.report(.expected_type);
            }
        } else if (is_generic) {
            if (has_unnamed) {
                cursor.report_at(state.head, .missing_parameter_name);
            } else {
                cursor.report(.expected_type);
            }
        } else {}

        if (state.variadic == sentinel) return;

        const is_allowed = state.role.is_variadic() and !state.is_followed;

        if (!is_allowed) cursor.report_at(state.variadic, .rest_must_be_last);
    }

    fn result_start(parser: *Parser, state: *Signature) Resumed {
        assert(state.role == .parameters);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (cursor.current == .paren_open) {
            state.* = .{ .is_wrapped = state.is_wrapped, .role = .results };

            return .continued;
        }

        if (!parser.type_follows()) {
            state.stage = .finish;

            return .continued;
        }

        cursor.events.start(.field_list);
        cursor.events.start(.field);
        state.stage = .result;

        return parser.type_start();
    }

    fn name_bracket_resume(parser: *Parser, state: *NameBracket) Resumed {
        assert(parser.task_count > 0);
        assert(state.head < parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.anchor = cursor.events.checkpoint();
                state.bracket = cursor.position;
                cursor.next();

                if (cursor.current == .bracket_close) continue :stage .close;

                parser.expression_level += 1;
                state.stage = .argument;

                if (parser.expression_start(&.right) == .called) return .called;

                continue :stage .argument;
            },
            .argument => {
                state.argument_count += 1;

                if (parser.name_bracket_continues(state)) return parser.expression_start(&.right);

                parser.expression_level -= 1;

                continue :stage .close;
            },
            .close => {
                cursor.expect(.bracket_close);

                if (parser.name_bracket_is_array(state)) return parser.name_element_start(state);

                const kind: Kind = if (state.argument_count > 1) .index_list_expr else .index_expr;

                cursor.enclose(state.origin, kind);
                parser.value = .of(kind, state.head, state.origin);

                return .returned;
            },
            .element => {
                cursor.events.finish();
                parser.value = .of(.array_type, state.bracket, state.anchor);

                return .returned;
            },
        }
    }

    fn name_element_start(parser: *Parser, state: *NameBracket) Resumed {
        assert(state.argument_count <= 1);
        assert(state.anchor.index <= parser.cursor.events.count());

        const cursor = &parser.cursor;

        if (state.comma != sentinel) {
            cursor.report_with(&.{
                .expected = .bracket_close,
                .kind = .unexpected_token,
                .position = state.comma,
            });
        }

        cursor.events.start_at(state.anchor, .array_type);
        state.stage = .element;

        return parser.type_start();
    }

    fn name_bracket_continues(parser: *Parser, state: *NameBracket) bool {
        assert(state.argument_count > 0);
        assert(state.comma == sentinel);

        const cursor = &parser.cursor;
        const comma = cursor.position;

        if (cursor.current != .comma) return false;

        cursor.next();

        if (cursor.current != .bracket_close) return true;

        state.comma = comma;

        return false;
    }

    fn name_bracket_is_array(parser: *Parser, state: *const NameBracket) bool {
        assert(state.stage == .argument or state.stage == .start);
        assert(parser.task_count > 0);

        if (state.argument_count == 0) return true;
        if (state.argument_count > 1) return false;
        return parser.type_follows();
    }

    fn type_start(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(parser.task_count < task_count_max);

        const cursor = &parser.cursor;

        if (cursor.current == .identifier) return parser.type_nested();

        const depth = parser.task_count;

        _ = parser.call(&.{ .type_expression = .{
            .head = cursor.position,
            .origin = cursor.here(),
        } });

        switch (parser.type_resume(&parser.tasks[depth].type_expression)) {
            .called, .continued => return .called,
            .returned => {
                assert(parser.task_count == depth + 1);

                parser.task_count = depth;

                return .continued;
            },
        }
    }

    fn type_follows(parser: *Parser) bool {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const kind = parser.cursor.current orelse .error_token;
        const result = expression.starts_type(kind);

        if (!result) parser.nest_check(1);

        return result;
    }

    fn type_nested(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(parser.nest_count <= nest_count_max + nest_excess_max);

        const cursor = &parser.cursor;
        const head = cursor.position;
        const origin = cursor.here();

        if (cursor.current != .identifier) {
            return parser.call(&.{ .type_expression = .{ .head = head, .origin = origin } });
        }

        parser.nest_check(1);
        parser.value = .of(parser.type_name(), head, origin);

        if (cursor.current != .bracket_open) return .continued;

        parser.nest_enter();

        return parser.call(&.{ .type_expression = .{
            .head = head,
            .name = origin,
            .nest_count = 1,
            .origin = origin,
            .stage = .instance,
        } });
    }

    fn type_name(parser: *Parser) Kind {
        assert(parser.cursor.position <= parser.cursor.count());
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const origin = cursor.here();

        cursor.name();

        if (cursor.current != .dot) return .ident;

        cursor.next();
        cursor.name();
        cursor.enclose(origin, .selector_expr);

        return .selector_expr;
    }

    fn selector_type_resume(parser: *Parser, head: u32, origin: Checkpoint) Resumed {
        assert(parser.cursor.current == .dot);
        assert(head < parser.cursor.count());
        assert(origin.index <= parser.cursor.events.count());

        const cursor = &parser.cursor;

        cursor.next();
        cursor.name();
        cursor.enclose(origin, .selector_expr);
        parser.value = .of(.selector_expr, head, origin);

        if (cursor.current != .bracket_open) return .continued;
        return parser.instance_call(head, origin);
    }

    fn instance_call(parser: *Parser, head: u32, origin: Checkpoint) Resumed {
        assert(parser.cursor.current == .bracket_open);
        assert(head < parser.cursor.count());
        assert(origin.index <= parser.cursor.events.count());

        return parser.call(&.{ .type_expression = .{
            .head = head,
            .name = origin,
            .origin = origin,
            .stage = .instance,
        } });
    }

    fn type_resume(parser: *Parser, state: *TypeExpression) Resumed {
        assert(parser.task_count > 0);
        assert(state.head <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .array => {
                if (parser.array_length_start(state) == .called) return .called;

                continue :stage .start;
            },
            .length => {
                parser.array_length_finish();

                continue :stage .start;
            },
            .key => {
                cursor.expect(.bracket_close);

                continue :stage .start;
            },
            .start => {
                if (parser.type_prefixes_run(state) == .called) return .called;
                if (parser.type_core(state) == .called) return .called;
                if (state.stage == .instance) continue :stage .instance;

                continue :stage .finish;
            },
            .paren => {
                cursor.expect(.paren_close);

                continue :stage .finish;
            },
            .argument, .instance => {
                if (parser.instance_resume(state) == .called) return .called;

                continue :stage .finish;
            },
            .finish => {
                for (0..state.open_count) |_| cursor.events.finish();

                parser.nest_leave(state.nest_count);
                parser.value = .of(state.kind, state.head, state.origin);

                return .returned;
            },
        }
    }

    fn type_open(parser: *Parser, state: *TypeExpression, kind: Kind) void {
        assert(kind.is_node());
        assert(state.open_count <= parser.cursor.count());

        parser.cursor.events.start(kind);
        parser.type_set(state, kind);
        state.open_count += 1;
    }

    fn type_set(parser: *const Parser, state: *TypeExpression, kind: Kind) void {
        assert(kind.is_node());
        assert(parser.task_count > 0);

        if (state.open_count == 0) state.kind = kind;
    }

    fn type_prefixes_run(parser: *Parser, state: *TypeExpression) Resumed {
        assert(parser.task_count > 0);
        assert(state.open_count <= parser.cursor.count());

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 2) |_| {
            state.nest_count += 1;
            parser.nest_enter();
            state.stage = .start;

            switch (parser.type_prefix(state)) {
                .called => return .called,
                .continued => {},
                .returned => return .continued,
            }
        }

        unreachable;
    }

    fn type_prefix(parser: *Parser, state: *TypeExpression) Resumed {
        assert(state.nest_count > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        switch (cursor.current orelse .error_token) {
            .arrow => {
                parser.type_open(state, .chan_type);
                cursor.next();
                cursor.expect(.chan_keyword);

                return .continued;
            },
            .bracket_open => return parser.array_length_start(state),
            .chan_keyword => {
                parser.type_open(state, .chan_type);
                cursor.next();

                if (cursor.current == .arrow) {
                    _ = cursor.events.checkpoint();

                    cursor.next();
                }

                return .continued;
            },
            .map_keyword => {
                parser.type_open(state, .map_type);
                cursor.next();
                cursor.expect(.bracket_open);
                state.stage = .key;

                if (parser.type_nested() == .called) return .called;

                cursor.expect(.bracket_close);

                return .continued;
            },
            .star => {
                parser.type_open(state, .star_expr);
                cursor.next();

                return .continued;
            },
            else => return .returned,
        }
    }

    fn type_core(parser: *Parser, state: *TypeExpression) Resumed {
        assert(state.nest_count > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        state.stage = .finish;

        switch (cursor.current orelse .error_token) {
            .func_keyword => {
                parser.type_set(state, .func_type);

                return parser.function_type_start();
            },
            .identifier => {
                state.name = cursor.here();
                parser.type_set(state, parser.type_name());

                if (cursor.current == .bracket_open) state.stage = .instance;

                return .continued;
            },
            .interface_keyword => {
                parser.type_set(state, .interface_type);

                return parser.call(&.{ .interface_type = .{} });
            },
            .paren_open => {
                parser.type_open(state, .paren_expr);
                cursor.next();
                state.stage = .paren;

                return parser.call(&.{ .type_expression = .{
                    .head = cursor.position,
                    .origin = cursor.here(),
                } });
            },
            .struct_keyword => {
                parser.type_set(state, .struct_type);

                return parser.call(&.{ .struct_type = .{} });
            },
            else => {
                cursor.report(.expected_type);

                _ = cursor.events.checkpoint();

                cursor.recover(.expression);

                return .continued;
            },
        }
    }

    fn array_length_start(parser: *Parser, state: *TypeExpression) Resumed {
        assert(state.stage == .array or state.stage == .start);
        assert(parser.cursor.current == .bracket_open);

        const cursor = &parser.cursor;

        parser.type_open(state, .array_type);
        cursor.next();
        parser.expression_level += 1;
        state.stage = .length;

        switch (cursor.current orelse .error_token) {
            .bracket_close => {},
            .dot_dot_dot => cursor.leaf(.ellipsis),
            else => if (parser.expression_start(&.right) == .called) return .called,
        }

        parser.array_length_finish();
        state.stage = .start;

        return .continued;
    }

    fn array_length_finish(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        parser.expression_level -= 1;

        if (cursor.current == .comma) {
            cursor.report_expected(.bracket_close);
            cursor.next();
        }

        cursor.expect(.bracket_close);
    }

    fn instance_resume(parser: *Parser, state: *TypeExpression) Resumed {
        assert(state.name.index <= parser.cursor.events.count());
        assert(state.stage == .argument or state.stage == .instance);

        const cursor = &parser.cursor;

        if (state.stage == .instance) {
            cursor.next();
            parser.expression_level += 1;
        }

        for (cursor.position..cursor.count() + 2) |_| {
            if (state.stage == .argument) {
                state.argument_count += 1;

                if (!cursor.at_comma(.bracket_close)) break;

                cursor.next();
            }

            state.stage = .argument;

            switch (cursor.current orelse .bracket_close) {
                .bracket_close => break,
                else => if (parser.type_nested() == .called) return .called,
            }
        }

        parser.expression_level -= 1;

        const kind: Kind = if (state.argument_count > 1) .index_list_expr else .index_expr;
        const position = cursor.expect_closing(.bracket_close);

        if (state.argument_count == 0) cursor.report_at(position, .expected_type);

        cursor.enclose(state.name, kind);
        parser.type_set(state, kind);

        return .continued;
    }

    fn struct_type_resume(parser: *Parser, state: *StructType) Resumed {
        assert(parser.task_count > 0);
        if (state.is_parenthesized) assert(state.stage != .start);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.struct_type);
                cursor.next();
                cursor.events.start(.field_list);
                cursor.expect(.brace_open);

                continue :stage .field;
            },
            .field => switch (cursor.current orelse .error_token) {
                .identifier => return parser.field_names_start(state),
                .paren_open, .star => return parser.field_embedded_start(state),
                else => {
                    cursor.expect(.brace_close);
                    cursor.events.finish();
                    cursor.events.finish();

                    return .returned;
                },
            },
            .embedded => {
                if (state.is_star) cursor.events.finish();

                if (state.is_parenthesized) {
                    if (cursor.current == .paren_close) cursor.next();
                }

                continue :stage .tag;
            },
            .tag => {
                if (cursor.current == .string_literal) cursor.leaf(.basic_lit);

                cursor.events.finish();
                cursor.terminate();
                state.stage = .field;

                return .continued;
            },
        }
    }

    fn field_names_start(parser: *Parser, state: *StructType) Resumed {
        assert(parser.cursor.current == .identifier);
        assert(state.stage == .field or state.stage == .start);

        const cursor = &parser.cursor;

        cursor.events.start(.field);
        state.stage = .tag;

        const head = cursor.position;
        const origin = cursor.here();

        cursor.name();

        switch (cursor.current orelse .error_token) {
            .brace_close, .newline, .semicolon, .string_literal => return .continued,
            .bracket_open => {
                return parser.call(&.{ .name_bracket = .{ .head = head, .origin = origin } });
            },
            .comma => {
                cursor.next();
                parser.name_list();

                return parser.type_start();
            },
            .dot => return parser.selector_type_resume(head, origin),
            else => return parser.type_start(),
        }
    }

    fn field_embedded_start(parser: *Parser, state: *StructType) Resumed {
        assert(parser.cursor.current == .paren_open or parser.cursor.current == .star);
        assert(state.stage == .field or state.stage == .start);

        const cursor = &parser.cursor;

        cursor.events.start(.field);
        state.is_parenthesized = false;
        state.is_star = false;
        state.stage = .embedded;

        for (0..2) |_| {
            switch (cursor.current orelse .error_token) {
                .paren_open => {
                    if (state.is_parenthesized) break;

                    cursor.report(.invalid_expression);
                    cursor.next();
                    state.is_parenthesized = true;
                },
                .star => {
                    if (state.is_star) break;

                    cursor.events.start(.star_expr);
                    cursor.next();
                    state.is_star = true;
                },
                else => break,
            }
        }

        const head = cursor.position;
        const origin = cursor.here();

        parser.value = .of(parser.type_name(), head, origin);

        if (cursor.current != .bracket_open) return .continued;
        return parser.instance_call(head, origin);
    }

    fn interface_type_resume(parser: *Parser, state: *InterfaceType) Resumed {
        assert(parser.task_count > 0);
        assert(state.bracket <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.interface_type);
                cursor.next();
                cursor.events.start(.field_list);
                cursor.expect(.brace_open);

                continue :stage .element;
            },
            .element => {
                const is_tilde = cursor.current == .tilde;
                const is_element = is_tilde or parser.type_follows();

                if (is_element) return parser.element_start(state);

                cursor.expect(.brace_close);
                cursor.events.finish();
                cursor.events.finish();

                return .returned;
            },
            .argument => {
                parser.expression_level -= 1;

                return parser.element_bracket_resume(state);
            },
            .parameters => {
                cursor.report_at(state.bracket, .unexpected_token);
                state.stage = .element_end;

                return parser.method_type_call();
            },
            .type_union => {
                state.stage = .element_end;

                if (cursor.current != .bar) continue :stage .element_end;

                return parser.call(&.{ .type_union = .{
                    .head = parser.value.head,
                    .origin = parser.value.origin,
                    .stage = .operator,
                } });
            },
            .element_end => {
                cursor.events.finish();
                cursor.terminate();
                state.stage = .element;

                return .continued;
            },
        }
    }

    fn method_type_call(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        parser.cursor.events.start(.func_type);

        return parser.call(&.{ .signature = .{ .is_wrapped = true } });
    }

    fn element_start(parser: *Parser, state: *InterfaceType) Resumed {
        assert(parser.cursor.current != null);
        assert(state.stage == .element or state.stage == .start);

        const cursor = &parser.cursor;
        const kind = cursor.current.?;

        cursor.events.start(.field);
        state.stage = .type_union;

        if (kind == .tilde) return parser.call(&.{ .type_union = .{} });
        if (kind != .identifier) return parser.type_start();

        const head = cursor.position;
        const origin = cursor.here();

        parser.value = .of(parser.type_name(), head, origin);

        switch (cursor.current orelse .error_token) {
            .bracket_open => {
                if (parser.value.kind != .ident) return parser.instance_call(head, origin);

                state.bracket = cursor.position;
                state.head = head;
                state.origin = origin;
                state.stage = .argument;
                cursor.next();
                parser.expression_level += 1;

                return parser.expression_start(&.{ .is_right = parser.is_right });
            },
            .paren_open => {
                if (parser.value.kind != .ident) return .continued;

                state.stage = .element_end;

                return parser.method_type_call();
            },
            else => return .continued,
        }
    }

    fn element_bracket_resume(parser: *Parser, state: *InterfaceType) Resumed {
        assert(state.stage == .argument);
        assert(state.head < state.bracket);

        const cursor = &parser.cursor;

        const closes = switch (cursor.current orelse .error_token) {
            .bracket_close, .comma => true,
            else => false,
        };

        const names = parser.value.kind == .ident and !closes;

        if (names) {
            const held = parser.value;

            cursor.events.start(.field_list);
            state.stage = .parameters;

            return parser.call(&.{ .signature = .{
                .entry = held.origin,
                .entry_head = held.head,
                .head = held.head,
                .role = .type_parameters,
                .stage = .name,
            } });
        }

        parser.expression_level += 1;
        state.stage = .type_union;

        return parser.call(&.{ .type_expression = .{
            .head = state.head,
            .name = state.origin,
            .origin = state.origin,
            .stage = .argument,
        } });
    }

    fn type_union_resume(parser: *Parser, state: *TypeUnion) Resumed {
        assert(parser.task_count > 0);
        assert(state.head <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.head = cursor.position;
                state.origin = cursor.here();
                state.stage = .first;

                if (parser.term_start(state) == .called) return .called;

                continue :stage .first;
            },
            .first => {
                if (state.is_tilde) cursor.events.finish();

                continue :stage .operator;
            },
            .operator => {
                if (cursor.current != .bar) {
                    parser.value = .of(.binary_expr, state.head, state.origin);

                    return .returned;
                }

                cursor.events.start_at(state.origin, .binary_expr);
                cursor.next();
                state.stage = .second;

                if (parser.term_start(state) == .called) return .called;

                continue :stage .second;
            },
            .second => {
                if (state.is_tilde) cursor.events.finish();

                cursor.events.finish();
                state.stage = .operator;

                return .continued;
            },
        }
    }

    fn term_start(parser: *Parser, state: *TypeUnion) Resumed {
        assert(state.stage == .first or state.stage == .second);
        assert(parser.task_count > 0);

        state.is_tilde = parser.cursor.current == .tilde;

        if (state.is_tilde) {
            parser.cursor.events.start(.unary_expr);
            parser.cursor.next();
        }

        return parser.type_start();
    }

    fn block_resume(parser: *Parser, state: *Block) Resumed {
        assert(parser.task_count > 0);
        if (state.stage == .statement) assert(parser.nest_count > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.block_stmt);
                cursor.expect(.brace_open);

                continue :stage .statements;
            },
            .statement => {
                parser.nest_leave(1);

                continue :stage .statements;
            },
            .statements => {
                state.stage = .statement;

                if (parser.statements_run() == .called) return .called;

                const end = cursor.end;
                const is_closed = cursor.current == .brace_close;

                cursor.expect(.brace_close);

                if (!is_closed) cursor.end = end;

                cursor.events.finish();

                if (state.is_statement) cursor.terminate();

                return .returned;
            },
        }
    }

    fn statements_run(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(parser.nest_count <= nest_count_max + nest_excess_max);

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 1) |_| {
            switch (cursor.current orelse .brace_close) {
                .brace_close, .case_keyword, .default_keyword => return .continued,
                else => {},
            }

            const before = cursor.position;

            parser.nest_enter();

            if (parser.statement_start() == .called) return .called;

            assert(cursor.position > before);

            parser.nest_leave(1);
        }

        unreachable;
    }

    fn statement_start(parser: *Parser) Resumed {
        assert(parser.nest_count > 0);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse .error_token;

        switch (kind) {
            .brace_close => {
                cursor.end_here();

                return .continued;
            },
            .brace_open => return parser.call(&.{ .block = .{ .is_statement = true } }),
            .break_keyword, .continue_keyword, .fallthrough_keyword, .goto_keyword => {
                parser.branch_statement(kind);

                return .continued;
            },
            .const_keyword, .type_keyword, .var_keyword => {
                cursor.events.start(.decl_stmt);

                return parser.call(&.{ .general_declaration = .{
                    .is_statement = true,
                    .keyword = kind,
                } });
            },
            .defer_keyword, .go_keyword => return parser.call(&.{ .call_statement = .{} }),
            .for_keyword => return parser.call(&.{ .for_statement = .{} }),
            .if_keyword => return parser.call(&.{ .if_statement = .{} }),
            .newline => {
                cursor.end_here();
                cursor.terminate();

                return .continued;
            },
            .return_keyword => return parser.call(&.{ .return_statement = .{} }),
            .select_keyword => return parser.call(&.{ .select_statement = .{} }),
            .semicolon => {
                cursor.events.start(.empty_stmt);
                cursor.next_token();
                cursor.events.finish();

                return .continued;
            },
            .switch_keyword => return parser.call(&.{ .switch_statement = .{} }),
            else => {
                if (starts_simple(kind)) {
                    return parser.call(&.{ .simple_statement = .{ .mode = .statement } });
                }

                cursor.report(.unexpected_token);
                cursor.recover(.statement);

                return .continued;
            },
        }
    }

    fn branch_statement(parser: *Parser, kind: Kind) void {
        assert(parser.cursor.current == kind);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        cursor.events.start(.branch_stmt);
        cursor.next();

        const is_labeled = switch (kind) {
            .break_keyword, .continue_keyword => cursor.current == .identifier,
            .goto_keyword => true,
            else => false,
        };

        if (is_labeled) cursor.name();

        cursor.events.finish();
        cursor.terminate();
    }

    fn simple_statement_resume(parser: *Parser, state: *SimpleStatement) Resumed {
        assert(parser.task_count > 0);
        assert(state.head <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                state.head = cursor.position;
                state.origin = cursor.here();
                state.stage = .left;

                if (parser.expression_start(&.{}) == .called) return .called;

                continue :stage .left;
            },
            .left => {
                parser.simple_left_finish(state);

                if (cursor.current != .comma) return parser.simple_operator_resume(state);

                cursor.next();

                return parser.expression_start(&.{});
            },
            .right => {
                state.right_count += 1;

                if (cursor.current != .comma) {
                    cursor.enclose(state.origin, .assign_stmt);
                    parser.simple_set(state, .assign_stmt);

                    continue :stage .finish;
                }

                cursor.next();

                return parser.expression_start(&.right);
            },
            .range => {
                parser.simple_set(state, .range_stmt);

                continue :stage .finish;
            },
            .value => {
                cursor.enclose(state.origin, .send_stmt);
                parser.simple_set(state, .send_stmt);

                continue :stage .finish;
            },
            .labeled => {
                parser.nest_leave(1);
                cursor.events.finish();

                return .returned;
            },
            .finish => {
                if (state.mode != .statement) return .returned;

                parser.simple_wrap();
                cursor.terminate();

                return .returned;
            },
        }
    }

    fn simple_left_finish(parser: *const Parser, state: *SimpleStatement) void {
        assert(state.stage == .left);
        assert(state.left_count < parser.cursor.count());

        if (state.left_count == 0) {
            state.is_name = parser.value.kind == .ident;
            state.left_end = parser.cursor.end;
        }

        state.left_count += 1;
    }

    fn simple_operator_resume(parser: *Parser, state: *SimpleStatement) Resumed {
        assert(state.stage == .left or state.stage == .start);
        assert(state.left_count > 0);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse .error_token;

        if (expression.assigns(kind)) return parser.simple_assignment_start(state, kind);
        if (state.left_count > 1) cursor.report_at(state.head, .expected_expression);

        switch (kind) {
            .arrow => {
                cursor.next();
                state.stage = .value;

                return parser.expression_start(&.right);
            },
            .colon => return parser.label_resume(state),
            .minus_minus, .plus_plus => {
                cursor.next();
                cursor.enclose(state.origin, .inc_dec_stmt);
                parser.simple_set(state, .inc_dec_stmt);
            },
            else => {
                cursor.end = state.left_end;
                parser.simple_set(state, .expr_stmt);
            },
        }

        state.stage = .finish;

        return .continued;
    }

    fn simple_assignment_start(parser: *Parser, state: *SimpleStatement, kind: Kind) Resumed {
        assert(state.stage == .left);
        assert(parser.cursor.current == kind);

        const cursor = &parser.cursor;

        state.operator = cursor.position;
        state.left_last = parser.value.head;
        cursor.next();

        const may_range = switch (kind) {
            .colon_equal, .equal => state.mode == .range,
            else => false,
        };

        const ranges = may_range and cursor.current == .range_keyword;

        if (ranges) cursor.next();

        state.stage = if (ranges) .range else .right;

        return parser.expression_start(&.right);
    }

    fn label_resume(parser: *Parser, state: *SimpleStatement) Resumed {
        assert(state.left_count > 0);
        assert(parser.cursor.current == .colon);

        const cursor = &parser.cursor;
        const colon = cursor.position;
        const is_label = state.is_name and state.mode == .statement;

        if (is_label) {
            cursor.events.start_at(state.origin, .labeled_stmt);
            cursor.next();
            state.stage = .labeled;
            parser.nest_enter();

            return parser.statement_start();
        }

        cursor.next();
        cursor.report_at(colon, .invalid_label);
        parser.simple_set(state, .bad_stmt);
        state.stage = .finish;

        return .continued;
    }

    fn simple_set(parser: *Parser, state: *const SimpleStatement, kind: Kind) void {
        assert(kind.is_node());
        assert(state.left_count > 0);

        const is_single = state.left_count == 1 and state.right_count == 1;

        const is_guard = switch (kind) {
            .assign_stmt => is_single and parser.value.is_guard and
                parser.is_definition(state.operator),
            .expr_stmt => parser.value.is_guard,
            else => false,
        };

        parser.simple = .{
            .head = state.head,
            .is_guard = is_guard,
            .kind = kind,
            .left_count = state.left_count,
            .left_last = state.left_last,
            .operator = state.operator,
            .origin = state.origin,
        };
    }

    fn is_definition(parser: *const Parser, operator: u32) bool {
        assert(operator < parser.cursor.count());
        assert(expression.assigns(parser.cursor.raw[operator]));

        return switch (parser.cursor.raw[operator]) {
            .colon_equal, .equal => true,
            else => false,
        };
    }

    fn simple_wrap(parser: *Parser) void {
        assert(parser.simple.kind.is_node());
        assert(parser.simple.head <= parser.cursor.count());

        if (parser.simple.kind != .expr_stmt) return;

        parser.cursor.enclose(parser.simple.origin, .expr_stmt);
    }

    fn condition_check(parser: *Parser) void {
        assert(parser.simple.kind.is_node());
        assert(parser.simple.head <= parser.cursor.count());

        if (parser.simple.kind == .expr_stmt) return;

        parser.cursor.report_at(parser.simple.head, .expected_condition_expression);
    }

    fn call_statement_resume(parser: *Parser, state: *CallStatement) Resumed {
        assert(parser.task_count > 0);
        assert(parser.nest_count > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                const is_go = cursor.current == .go_keyword;

                cursor.events.start(if (is_go) .go_stmt else .defer_stmt);
                cursor.next();
                state.keyword_end = cursor.end;
                state.stage = .finish;

                if (parser.expression_start(&.right) == .called) return .called;

                continue :stage .finish;
            },
            .finish => {
                parser.call_check(state);
                cursor.events.finish();
                cursor.terminate();

                return .returned;
            },
        }
    }

    fn call_check(parser: *Parser, state: *const CallStatement) void {
        assert(parser.value.kind.is_node());
        assert(parser.value.head <= parser.cursor.count());
        assert(state.keyword_end > 0);

        const cursor = &parser.cursor;
        const is_parenthesized = parser.value.kind == .paren_expr;
        const end = if (is_parenthesized) parser.value.bare_end else cursor.end;
        const kind = if (is_parenthesized) parser.value.bare_kind else parser.value.kind;

        if (is_parenthesized) cursor.report_at(parser.value.head, .invalid_expression);

        cursor.end = if (kind == .call_expr) end else state.keyword_end;

        switch (kind) {
            .bad_expr, .call_expr => {},
            else => cursor.report_offset(end, .invalid_expression),
        }
    }

    fn return_resume(parser: *Parser, state: *ReturnStatement) Resumed {
        assert(parser.task_count > 0);
        assert(parser.nest_count > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.return_stmt);
                cursor.next();

                switch (cursor.current orelse .error_token) {
                    .brace_close, .newline, .semicolon => continue :stage .finish,
                    else => {},
                }

                state.stage = .values;

                if (parser.expression_start(&.right) == .called) return .called;

                continue :stage .values;
            },
            .values => {
                if (cursor.current != .comma) continue :stage .finish;

                cursor.next();

                return parser.expression_start(&.right);
            },
            .finish => {
                cursor.events.finish();
                cursor.terminate();

                return .returned;
            },
        }
    }

    fn if_resume(parser: *Parser, state: *IfStatement) Resumed {
        assert(parser.task_count > 0);
        if (state.stage != .start) assert(state.open_count > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => return parser.if_start(state),
            .first => {
                if (cursor.current == .brace_open) {
                    parser.condition_check();

                    continue :stage .body;
                }

                parser.simple_wrap();

                continue :stage .separator;
            },
            .separator => return parser.if_separator_resume(state),
            .second => {
                parser.condition_check();

                continue :stage .body;
            },
            .body => {
                parser.expression_level = state.level;
                state.stage = .alternative;

                return parser.call(&.{ .block = .{} });
            },
            .alternative => {
                if (cursor.current != .else_keyword) continue :stage .terminator;

                cursor.next();
                state.stage = .terminator;

                switch (cursor.current orelse .error_token) {
                    .brace_open => return parser.call(&.{ .block = .{} }),
                    .if_keyword => {
                        state.stage = .start;

                        return .continued;
                    },
                    else => {
                        cursor.report_expected(.brace_open);
                        cursor.end_here();

                        continue :stage .finish;
                    },
                }
            },
            .terminator => {
                cursor.terminate();

                continue :stage .finish;
            },
            .finish => {
                for (0..state.open_count) |_| cursor.events.finish();

                parser.nest_leave(state.open_count);

                return .returned;
            },
        }
    }

    fn if_start(parser: *Parser, state: *IfStatement) Resumed {
        assert(state.stage == .start);
        assert(state.open_count <= parser.cursor.count());

        const cursor = &parser.cursor;

        state.open_count += 1;
        parser.nest_enter();
        cursor.events.start(.if_stmt);
        cursor.next();
        state.level = parser.expression_level;
        state.stage = .body;

        if (cursor.current == .brace_open) {
            cursor.report(.expected_expression);

            return .continued;
        }

        parser.expression_level = -1;

        if (is_separator(cursor.current orelse .error_token)) {
            state.stage = .separator;

            return .continued;
        }

        if (cursor.current == .var_keyword) {
            cursor.next();
            cursor.report(.invalid_declaration);
        }

        state.stage = .first;

        return parser.call(&.{ .simple_statement = .{} });
    }

    fn if_separator_resume(parser: *Parser, state: *IfStatement) Resumed {
        assert(parser.cursor.current != .brace_open);
        assert(state.open_count > 0);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse .error_token;
        const separator = cursor.position;

        if (is_separator(kind)) {
            cursor.next();
        } else {
            cursor.expect(.semicolon);
        }

        state.stage = .second;

        if (cursor.current != .brace_open) return parser.call(&.{ .simple_statement = .{} });

        state.stage = .body;

        switch (kind) {
            .newline => cursor.report_with(&.{
                .expected = .brace_open,
                .kind = .unexpected_token,
                .position = separator,
            }),
            .semicolon => cursor.report_at(separator, .expected_expression),
            else => {},
        }

        return .continued;
    }

    fn for_resume(parser: *Parser, state: *ForStatement) Resumed {
        assert(parser.task_count > 0);
        assert(state.origin.index <= parser.cursor.events.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => return parser.for_start(state),
            .range => {
                cursor.events.rename(state.origin, .range_stmt);

                continue :stage .body;
            },
            .first => return parser.for_first_resume(state),
            .separator => {
                cursor.next();

                if (is_separator(cursor.current orelse .error_token)) continue :stage .terminator;

                state.stage = .second;

                return parser.call(&.{ .simple_statement = .{} });
            },
            .second => {
                parser.condition_check();

                continue :stage .terminator;
            },
            .terminator => {
                cursor.terminate();

                if (cursor.current == .brace_open) continue :stage .body;

                state.stage = .third;

                return parser.call(&.{ .simple_statement = .{} });
            },
            .third => {
                parser.simple_wrap();

                continue :stage .body;
            },
            .body => {
                parser.expression_level = state.level;
                state.stage = .finish;

                return parser.call(&.{ .block = .{} });
            },
            .finish => {
                cursor.terminate();
                cursor.events.finish();

                return .returned;
            },
        }
    }

    fn for_start(parser: *Parser, state: *ForStatement) Resumed {
        assert(parser.cursor.current == .for_keyword);
        assert(state.stage == .start);

        const cursor = &parser.cursor;

        state.level = parser.expression_level;
        state.origin = cursor.here();
        cursor.events.start(.for_stmt);
        cursor.next();

        if (cursor.current == .brace_open) {
            state.stage = .body;

            return .continued;
        }

        parser.expression_level = -1;

        switch (cursor.current orelse .error_token) {
            .newline, .semicolon => {
                state.stage = .separator;

                return .continued;
            },
            .range_keyword => {
                cursor.next();
                state.stage = .range;

                return parser.expression_start(&.right);
            },
            else => {
                state.stage = .first;

                return parser.call(&.{ .simple_statement = .{ .mode = .range } });
            },
        }
    }

    fn for_first_resume(parser: *Parser, state: *ForStatement) Resumed {
        assert(state.stage == .first);
        assert(parser.simple.left_count > 0);

        const cursor = &parser.cursor;

        if (parser.simple.kind == .range_stmt) {
            if (parser.simple.left_count > 2) {
                cursor.report_at(parser.simple.left_last, .too_many_range_variables);
            }

            state.stage = .range;

            return .continued;
        }

        if (is_separator(cursor.current orelse .error_token)) {
            parser.simple_wrap();
            state.stage = .separator;

            return .continued;
        }

        parser.condition_check();
        state.stage = .body;

        return .continued;
    }

    fn switch_resume(parser: *Parser, state: *SwitchStatement) Resumed {
        assert(parser.task_count > 0);
        assert(state.origin.index <= parser.cursor.events.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => return parser.switch_start(state),
            .first => {
                if (!is_separator(cursor.current orelse .error_token)) continue :stage .tag;

                parser.simple_wrap();

                continue :stage .separator;
            },
            .separator => return parser.switch_separator_resume(state),
            .tag => {
                parser.switch_tag_finish(state);

                continue :stage .body;
            },
            .body => {
                parser.expression_level = state.level;
                cursor.events.start(.block_stmt);
                cursor.expect(.brace_open);

                continue :stage .clause;
            },
            .clause => {
                if (parser.is_at_clause()) return parser.case_start(state);

                parser.clauses_close();

                return .returned;
            },
            .expressions => {
                if (cursor.current != .comma) continue :stage .colon;

                cursor.next();

                return parser.expression_start(&.right);
            },
            .colon => {
                parser.clause_colon();

                continue :stage .statements;
            },
            .statement => {
                parser.nest_leave(1);

                continue :stage .statements;
            },
            .statements => {
                state.stage = .statement;

                if (parser.statements_run() == .called) return .called;

                cursor.events.finish();
                state.stage = .clause;

                return .continued;
            },
        }
    }

    fn switch_start(parser: *Parser, state: *SwitchStatement) Resumed {
        assert(parser.cursor.current == .switch_keyword);
        assert(state.stage == .start);

        const cursor = &parser.cursor;

        state.level = parser.expression_level;
        state.origin = cursor.here();
        cursor.events.start(.switch_stmt);
        cursor.next();

        if (cursor.current == .brace_open) {
            state.stage = .body;

            return .continued;
        }

        parser.expression_level = -1;

        if (is_separator(cursor.current orelse .error_token)) {
            state.stage = .separator;

            return .continued;
        }

        state.stage = .first;

        return parser.call(&.{ .simple_statement = .{} });
    }

    fn switch_tag_finish(parser: *Parser, state: *const SwitchStatement) void {
        assert(state.origin.index <= parser.cursor.events.count());
        assert(parser.simple.head <= parser.cursor.count());

        const cursor = &parser.cursor;

        if (!parser.simple.is_guard) {
            parser.condition_check();

            return;
        }

        parser.simple_wrap();
        cursor.events.rename(state.origin, .type_switch_stmt);

        if (parser.simple.kind == .expr_stmt) return;
        if (cursor.raw[parser.simple.operator] == .colon_equal) return;

        cursor.report_with(&.{
            .expected = .colon_equal,
            .kind = .unexpected_token,
            .position = parser.simple.operator,
        });
    }

    fn switch_separator_resume(parser: *Parser, state: *SwitchStatement) Resumed {
        assert(state.stage == .first or state.stage == .separator);
        assert(is_separator(parser.cursor.current orelse .error_token));

        const cursor = &parser.cursor;

        cursor.next();

        if (cursor.current == .brace_open) {
            state.stage = .body;

            return .continued;
        }

        state.stage = .tag;

        return parser.call(&.{ .simple_statement = .{} });
    }

    fn case_start(parser: *Parser, state: *SwitchStatement) Resumed {
        assert(parser.is_at_clause());
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const is_case = cursor.current == .case_keyword;

        cursor.events.start(.case_clause);
        cursor.next();
        state.stage = if (is_case) .expressions else .colon;

        if (is_case) return parser.expression_start(&.right);
        return .continued;
    }

    fn clause_colon(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;

        if (cursor.current != .colon) cursor.report_expected(.colon);

        cursor.next();
    }

    fn clauses_close(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(!parser.is_at_clause());

        const cursor = &parser.cursor;

        cursor.expect(.brace_close);
        cursor.events.finish();
        cursor.terminate();
        cursor.events.finish();
    }

    fn is_at_clause(parser: *const Parser) bool {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        return switch (parser.cursor.current orelse .error_token) {
            .case_keyword, .default_keyword => true,
            else => false,
        };
    }

    fn select_resume(parser: *Parser, state: *SelectStatement) Resumed {
        assert(parser.task_count > 0);
        assert(state.head <= parser.cursor.count());

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                cursor.events.start(.select_stmt);
                cursor.next();
                cursor.events.start(.block_stmt);
                cursor.expect(.brace_open);

                continue :stage .clause;
            },
            .clause => {
                if (parser.is_at_clause()) return parser.communication_start(state);

                parser.clauses_close();

                return .returned;
            },
            .left => {
                state.left_count += 1;

                if (cursor.current != .comma) return parser.communication_operator_resume(state);

                cursor.next();

                return parser.expression_start(&.{});
            },
            .received => {
                cursor.enclose(state.origin, .assign_stmt);

                continue :stage .colon;
            },
            .sent => {
                cursor.enclose(state.origin, .send_stmt);

                continue :stage .colon;
            },
            .colon => {
                parser.clause_colon();

                continue :stage .statements;
            },
            .statement => {
                parser.nest_leave(1);

                continue :stage .statements;
            },
            .statements => {
                state.stage = .statement;

                if (parser.statements_run() == .called) return .called;

                cursor.events.finish();
                state.stage = .clause;

                return .continued;
            },
        }
    }

    fn communication_start(parser: *Parser, state: *SelectStatement) Resumed {
        assert(parser.is_at_clause());
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const is_case = cursor.current == .case_keyword;

        cursor.events.start(.comm_clause);
        cursor.next();
        state.head = cursor.position;
        state.left_count = 0;
        state.origin = cursor.here();
        state.stage = if (is_case) .left else .colon;

        if (is_case) return parser.expression_start(&.{});
        return .continued;
    }

    fn communication_operator_resume(parser: *Parser, state: *SelectStatement) Resumed {
        assert(state.left_count > 0);
        assert(state.head <= parser.cursor.count());

        const cursor = &parser.cursor;
        const kind = cursor.current orelse .error_token;

        const left_count_max: u32 = switch (kind) {
            .colon_equal, .equal => 2,
            else => 1,
        };

        if (state.left_count > left_count_max) {
            cursor.report_at(state.head, .expected_expression);
        }

        switch (kind) {
            .arrow => state.stage = .sent,
            .colon_equal, .equal => state.stage = .received,
            else => {
                cursor.enclose(state.origin, .expr_stmt);
                state.stage = .colon;

                return .continued;
            },
        }

        cursor.next();

        return parser.expression_start(&.right);
    }

    fn expression_start(parser: *Parser, side: *const Side) Resumed {
        assert(parser.task_count > 0);
        assert(side.precedence >= expression.precedence_lowest);

        const cursor = &parser.cursor;
        const head = cursor.position;
        const origin = cursor.here();
        const was_right = parser.is_right;

        parser.is_right = side.is_right;

        if (!parser.operand_leaf()) {
            return parser.call(&.{ .expression = .{
                .head = head,
                .origin = origin,
                .precedence = side.precedence,
                .was_right = was_right,
            } });
        }

        if (parser.operand_ends(side.precedence)) {
            parser.is_right = was_right;
            parser.nest_check(2);

            return .continued;
        }

        parser.nest_enter();

        return parser.call(&.{ .expression = .{
            .head = head,
            .nest_count = 1,
            .operand = origin,
            .operand_head = head,
            .origin = origin,
            .precedence = side.precedence,
            .stage = .postfix,
            .was_right = was_right,
        } });
    }

    fn operand_leaf(parser: *Parser) bool {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        const cursor = &parser.cursor;
        const kind = cursor.current orelse return false;
        const is_name = kind == .identifier;
        const is_operand = is_name or expression.is_literal(kind);
        if (!is_operand) return false;

        const head = cursor.position;
        const node: Kind = if (is_name) .ident else .basic_lit;
        const origin = cursor.here();

        cursor.leaf(node);
        parser.value = .of(node, head, origin);

        return true;
    }

    fn operand_ends(parser: *const Parser, precedence: u8) bool {
        assert(precedence >= expression.precedence_lowest);
        assert(parser.task_count > 0);

        const kind = parser.cursor.current orelse return true;

        return switch (kind) {
            .brace_open => parser.expression_level < 0,
            .bracket_open, .dot, .paren_open => false,
            else => (parser.operator_precedence(kind) orelse return true) < precedence,
        };
    }

    fn operator_precedence(parser: *const Parser, kind: Kind) ?u8 {
        assert(kind.is_token());
        assert(parser.task_count > 0);

        const is_comparison = kind == .equal and parser.is_right;

        return expression.precedence_of(if (is_comparison) .equal_equal else kind);
    }

    fn expression_resume(parser: *Parser, state: *Expression) Resumed {
        assert(parser.task_count > 0);
        assert(state.precedence >= expression.precedence_lowest);

        stage: switch (state.stage) {
            .start => {
                if (parser.operand_start(state) == .called) return .called;

                continue :stage .postfix;
            },
            .argument, .arguments => {
                if (parser.arguments_resume(state) == .called) return .called;

                continue :stage .postfix;
            },
            .assertion => {
                parser.cursor.expect(.paren_close);
                parser.postfix_finish(state, .type_assert_expr);

                continue :stage .postfix;
            },
            .body => {
                parser.function_body_finish(state);

                continue :stage .postfix;
            },
            .literal => {
                parser.value = .of(.composite_lit, state.operand_head, state.operand);

                continue :stage .postfix;
            },
            .paren => {
                parser.paren_finish(state);

                continue :stage .postfix;
            },
            .signature => {
                if (parser.function_body_start(state) == .called) return .called;

                continue :stage .postfix;
            },
            .postfix => {
                if (parser.postfixes_run(state) == .called) return .called;

                parser.nest_leave(state.nest_count);
                state.nest_count = 0;

                if (state.prefix_count > 0) parser.prefixes_finish(state);

                continue :stage .operator;
            },
            .right => {
                parser.binary_finish(state);

                continue :stage .operator;
            },
            .operator => {
                if (parser.operators_run(state) == .called) return .called;

                parser.nest_leave(state.nest_count);
                parser.is_right = state.was_right;

                return .returned;
            },
        }
    }

    fn operand_start(parser: *Parser, state: *Expression) Resumed {
        assert(state.stage == .start);
        assert(state.prefix_count == 0);

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 1) |_| {
            state.nest_count += 1;
            parser.nest_enter();

            switch (cursor.current orelse .error_token) {
                .ampersand, .bang, .caret, .minus, .plus, .tilde => {
                    cursor.events.start(.unary_expr);
                },
                .arrow => _ = cursor.events.checkpoint(),
                .star => cursor.events.start(.star_expr),
                else => break,
            }

            cursor.next();
            state.prefix_count += 1;
        }

        state.operand = cursor.here();
        state.operand_head = cursor.position;

        return parser.operand_resume(state);
    }

    fn operand_resume(parser: *Parser, state: *Expression) Resumed {
        assert(state.stage == .start);
        assert(state.operand_head == parser.cursor.position);

        const cursor = &parser.cursor;

        if (parser.operand_leaf()) return .continued;

        state.stage = .postfix;

        switch (cursor.current orelse .error_token) {
            .bracket_open,
            .chan_keyword,
            .interface_keyword,
            .map_keyword,
            .struct_keyword,
            => return parser.type_start(),
            .func_keyword => {
                state.stage = .signature;

                return parser.function_type_start();
            },
            .paren_open => {
                cursor.events.start(.paren_expr);
                cursor.next();
                parser.expression_level += 1;
                state.stage = .paren;

                if (parser.expression_start(&.right) == .called) return .called;

                parser.paren_finish(state);

                return .continued;
            },
            else => {
                parser.nest_check(1);
                cursor.report(.expected_expression);

                _ = cursor.events.checkpoint();

                cursor.recover(.statement);
                parser.value = .of(.bad_expr, state.operand_head, state.operand);

                return .continued;
            },
        }
    }

    fn paren_finish(parser: *Parser, state: *const Expression) void {
        assert(state.stage == .paren);
        assert(state.operand_head < parser.cursor.count());

        const cursor = &parser.cursor;
        const inner = parser.value;
        const is_nested = inner.kind == .paren_expr;
        const bare_end = if (is_nested) inner.bare_end else cursor.end;

        parser.expression_level -= 1;
        cursor.expect(.paren_close);
        cursor.events.finish();
        parser.value = .of(.paren_expr, state.operand_head, state.operand);
        parser.value.bare_end = bare_end;
        parser.value.bare_head = if (is_nested) inner.bare_head else inner.head;
        parser.value.bare_kind = if (is_nested) inner.bare_kind else inner.kind;
        parser.value.is_type_element = inner.is_type_element;
    }

    fn function_body_start(parser: *Parser, state: *Expression) Resumed {
        assert(state.stage == .signature);
        assert(state.operand_head < parser.cursor.count());

        const cursor = &parser.cursor;

        if (cursor.current != .brace_open) {
            parser.value = .of(.func_type, state.operand_head, state.operand);

            return .continued;
        }

        cursor.events.start_at(state.operand, .func_lit);
        parser.expression_level += 1;
        state.stage = .body;

        return parser.call(&.{ .block = .{} });
    }

    fn function_body_finish(parser: *Parser, state: *const Expression) void {
        assert(state.stage == .body);
        assert(state.operand_head < parser.cursor.count());

        parser.expression_level -= 1;
        parser.cursor.events.finish();
        parser.value = .of(.func_lit, state.operand_head, state.operand);
    }

    fn postfixes_run(parser: *Parser, state: *Expression) Resumed {
        assert(parser.task_count > 0);
        assert(state.operand_head <= parser.cursor.count());

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 2) |_| {
            state.nest_count += 1;
            parser.nest_enter();

            switch (parser.postfix_start(state)) {
                .called => return .called,
                .continued => {},
                .returned => return .continued,
            }
        }

        unreachable;
    }

    fn postfix_start(parser: *Parser, state: *Expression) Resumed {
        assert(state.nest_count > 0);
        assert(state.operand_head <= parser.cursor.count());

        const cursor = &parser.cursor;

        state.stage = .postfix;

        switch (cursor.current orelse .error_token) {
            .brace_open => return parser.literal_start(state),
            .bracket_open => return parser.call(&.{ .index = .{
                .head = state.operand_head,
                .origin = state.operand,
            } }),
            .dot => return parser.selector_start(state),
            .paren_open => {
                state.argument_count = 0;
                state.has_type_argument = false;
                state.is_named = parser.value.kind == .ident;
                state.is_spread = false;
                state.stage = .arguments;
                cursor.events.start_at(state.operand, .call_expr);
                cursor.next();
                parser.expression_level += 1;

                return parser.arguments_resume(state);
            },
            else => return .returned,
        }
    }

    fn postfix_finish(parser: *Parser, state: *const Expression, kind: Kind) void {
        assert(kind.is_node());
        assert(state.operand_head <= parser.cursor.count());

        parser.cursor.enclose(state.operand, kind);
        parser.value = .of(kind, state.operand_head, state.operand);
    }

    fn selector_start(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .dot);
        assert(state.stage == .postfix);

        const cursor = &parser.cursor;

        cursor.next();

        switch (cursor.current orelse .error_token) {
            .identifier => {
                cursor.leaf(.ident);
                parser.postfix_finish(state, .selector_expr);
            },
            .paren_open => {
                cursor.next();

                if (cursor.current != .type_keyword) {
                    state.stage = .assertion;

                    if (parser.type_start() == .called) return .called;

                    cursor.expect(.paren_close);
                    parser.postfix_finish(state, .type_assert_expr);

                    return .continued;
                }

                cursor.next();
                cursor.expect(.paren_close);
                parser.postfix_finish(state, .type_assert_expr);
                parser.value.is_guard = true;
            },
            else => {
                cursor.report(.expected_identifier);

                if (cursor.current == .brace_close) cursor.end_missing() else cursor.skip();

                parser.postfix_finish(state, .selector_expr);
            },
        }

        return .continued;
    }

    fn literal_start(parser: *Parser, state: *Expression) Resumed {
        assert(parser.cursor.current == .brace_open);
        assert(state.stage == .postfix);

        const cursor = &parser.cursor;
        const is_parenthesized = parser.value.kind == .paren_expr;
        const kind = if (is_parenthesized) parser.value.bare_kind else parser.value.kind;

        const is_type = switch (kind) {
            .array_type, .map_type, .struct_type => true,
            .bad_expr,
            .ident,
            .index_expr,
            .index_list_expr,
            .selector_expr,
            => parser.expression_level >= 0,
            else => false,
        };

        if (!is_type) return .returned;
        if (is_parenthesized) cursor.report_at(parser.value.bare_head, .invalid_expression);

        cursor.events.start_at(state.operand, .composite_lit);
        state.stage = .literal;

        return parser.call(&.{ .literal_value = .{} });
    }

    fn arguments_resume(parser: *Parser, state: *Expression) Resumed {
        assert(state.stage == .argument or state.stage == .arguments);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 2) |_| {
            if (state.stage == .argument) {
                if (!parser.argument_finish(state)) break;
            }

            state.stage = .argument;

            if (state.is_spread) break;

            switch (cursor.current orelse .paren_close) {
                .paren_close => break,
                else => if (parser.expression_start(&.right) == .called) return .called,
            }
        }

        parser.expression_level -= 1;

        _ = cursor.expect_closing(.paren_close);

        cursor.events.finish();
        parser.value = .of(.call_expr, state.operand_head, state.operand);

        const is_single = state.argument_count == 1 and !state.is_spread;
        const may_split = is_single and state.is_named;

        if (may_split) {
            parser.value.split = if (state.has_type_argument) .always else .needs_comma;
        }

        return .continued;
    }

    fn argument_finish(parser: *Parser, state: *Expression) bool {
        assert(state.stage == .argument);
        assert(!state.is_spread);

        const cursor = &parser.cursor;

        state.argument_count = @min(state.argument_count + 1, argument_count_max);
        state.has_type_argument = parser.value.is_type_element;

        if (cursor.current == .dot_dot_dot) {
            cursor.next();
            state.is_spread = true;
        }

        if (!cursor.at_comma(.paren_close)) return false;

        cursor.next();

        return true;
    }

    fn literal_value_resume(parser: *Parser, state: *LiteralValue) Resumed {
        assert(parser.task_count > 0);
        if (state.stage != .start) assert(parser.nest_count > 0);

        const cursor = &parser.cursor;

        stage: switch (state.stage) {
            .start => {
                parser.nest_enter();
                cursor.next();
                parser.expression_level += 1;

                continue :stage .element;
            },
            .element => {
                switch (cursor.current orelse .brace_close) {
                    .brace_close => continue :stage .finish,
                    else => {},
                }

                state.origin = cursor.here();
                state.stage = .key;

                if (parser.element_value_start() == .called) return .called;

                continue :stage .key;
            },
            .key => {
                if (cursor.current != .colon) continue :stage .separator;

                cursor.next();
                state.stage = .value;

                if (parser.element_value_start() == .called) return .called;

                continue :stage .value;
            },
            .value => {
                cursor.enclose(state.origin, .key_value_expr);

                continue :stage .separator;
            },
            .separator => {
                if (!cursor.at_comma(.brace_close)) continue :stage .finish;

                cursor.next();
                state.stage = .element;

                return .continued;
            },
            .finish => {
                parser.expression_level -= 1;

                _ = cursor.expect_closing(.brace_close);

                cursor.events.finish();
                parser.nest_leave(1);

                return .returned;
            },
        }
    }

    fn element_value_start(parser: *Parser) Resumed {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        if (parser.cursor.current != .brace_open) {
            return parser.expression_start(&.{ .is_right = parser.is_right });
        }

        parser.cursor.events.start(.composite_lit);

        return parser.call(&.{ .literal_value = .{} });
    }

    fn index_resume(parser: *Parser, state: *Index) Resumed {
        assert(parser.task_count > 0);
        assert(state.head <= parser.cursor.count());

        stage: switch (state.stage) {
            .start => {
                if (parser.index_start(state) == .called) return .called;
                if (state.stage == .empty) return .returned;

                continue :stage .first;
            },
            .first => {
                if (state.stage == .first) state.argument_count = 1;

                continue :stage .colon;
            },
            .bound => {
                state.bounds[state.colon_count - 1] = true;

                continue :stage .colon;
            },
            .colon => {
                if (parser.index_bounds_run(state) == .called) return .called;
                if (state.colon_count == 0) continue :stage .comma;

                continue :stage .finish;
            },
            .argument => {
                state.argument_count += 1;

                continue :stage .comma;
            },
            .comma => {
                if (parser.index_arguments_run(state) == .called) return .called;

                continue :stage .finish;
            },
            .empty, .finish => {
                parser.index_finish(state);

                return .returned;
            },
        }
    }

    fn index_start(parser: *Parser, state: *Index) Resumed {
        assert(parser.cursor.current == .bracket_open);
        assert(state.stage == .start);

        const cursor = &parser.cursor;

        cursor.next();

        if (cursor.current == .bracket_close) {
            cursor.report(.expected_expression);
            cursor.next();
            cursor.enclose(state.origin, .index_expr);
            parser.value = .of(.index_expr, state.head, state.origin);
            state.stage = .empty;

            return .continued;
        }

        parser.expression_level += 1;

        if (cursor.current == .colon) return .continued;

        state.stage = .first;

        return parser.expression_start(&.right);
    }

    fn index_bounds_run(parser: *Parser, state: *Index) Resumed {
        assert(parser.task_count > 0);
        assert(state.colon_count <= state.colons.len);

        for (0..state.colons.len + 1) |_| {
            if (!parser.index_colon(state)) return .continued;

            state.stage = .bound;

            if (parser.index_ends(true)) continue;
            if (parser.expression_start(&.right) == .called) return .called;

            state.bounds[state.colon_count - 1] = true;
        }

        unreachable;
    }

    fn index_arguments_run(parser: *Parser, state: *Index) Resumed {
        assert(parser.task_count > 0);
        assert(state.colon_count == 0);

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 2) |_| {
            if (cursor.current != .comma) return .continued;

            cursor.next();
            state.stage = .argument;

            if (parser.index_ends(false)) continue;
            if (parser.type_start() == .called) return .called;

            state.argument_count += 1;
        }

        unreachable;
    }

    fn index_colon(parser: *Parser, state: *Index) bool {
        assert(state.colon_count <= state.colons.len);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;

        if (cursor.current != .colon) return false;
        if (state.colon_count == state.colons.len) return false;

        state.colons[state.colon_count] = cursor.position;
        state.colon_count += 1;
        cursor.next();

        return true;
    }

    fn index_ends(parser: *const Parser, is_slice: bool) bool {
        assert(parser.task_count > 0);
        assert(parser.cursor.position <= parser.cursor.count());

        return switch (parser.cursor.current orelse return true) {
            .bracket_close => true,
            .colon => is_slice,
            else => false,
        };
    }

    fn index_finish(parser: *Parser, state: *const Index) void {
        assert(state.colon_count <= state.colons.len);
        assert(state.head <= parser.cursor.count());

        const cursor = &parser.cursor;

        const kind: Kind = if (state.colon_count > 0)
            .slice_expr
        else if (state.argument_count > 1)
            .index_list_expr
        else
            .index_expr;

        parser.expression_level -= 1;
        cursor.expect(.bracket_close);

        if (state.colon_count == state.colons.len) {
            if (!state.bounds[0]) cursor.report_at(state.colons[0], .missing_middle_slice_index);
            if (!state.bounds[1]) cursor.report_at(state.colons[1], .missing_final_slice_index);
        }

        cursor.enclose(state.origin, kind);
        parser.value = .of(kind, state.head, state.origin);
    }

    fn operators_run(parser: *Parser, state: *Expression) Resumed {
        assert(parser.task_count > 0);
        assert(state.origin.index <= parser.cursor.events.count());

        const cursor = &parser.cursor;

        for (cursor.position..cursor.count() + 2) |_| {
            switch (parser.binary_start(state)) {
                .called => return .called,
                .continued => parser.binary_finish(state),
                .returned => return .continued,
            }
        }

        unreachable;
    }

    fn binary_start(parser: *Parser, state: *Expression) Resumed {
        assert(state.stage != .start);
        assert(parser.task_count > 0);

        const cursor = &parser.cursor;
        const kind = cursor.current orelse .error_token;
        const precedence = parser.operator_precedence(kind) orelse 0;

        state.nest_count += 1;
        parser.nest_enter();

        if (precedence < state.precedence) return .returned;

        state.has_type_argument = parser.value.is_type_element;
        state.is_named = parser.value.kind == .ident;
        state.operator = kind;
        state.split = parser.value.split;
        state.stage = .right;
        cursor.events.start_at(state.origin, .binary_expr);

        if (kind == .equal) cursor.report_expected(.equal_equal);

        cursor.next();

        return parser.expression_start(&.{
            .is_right = parser.is_right,
            .precedence = precedence + 1,
        });
    }

    fn binary_finish(parser: *Parser, state: *const Expression) void {
        assert(state.stage == .right);
        assert(state.operator.is_token());

        const is_type = parser.value.is_type_element;
        const pending: Split = if (is_type) .always else .needs_comma;

        parser.cursor.events.finish();
        parser.value = .of(.binary_expr, state.head, state.origin);
        parser.value.is_type_element = is_type or state.has_type_argument;

        parser.value.split = switch (state.operator) {
            .bar => if (state.split == .needs_comma) pending else state.split,
            .star => if (state.is_named) pending else .none,
            else => .none,
        };
    }

    fn prefixes_finish(parser: *Parser, state: *Expression) void {
        assert(state.prefix_count > 0);
        assert(state.origin.index <= state.operand.index);

        const cursor = &parser.cursor;

        if (cursor.events.outcome != .complete) return;

        var origin = state.operand;

        for (0..state.prefix_count) |_| {
            const token = prefix_token(cursor.events.slice(), origin);

            origin = .{ .index = token.index - 1 };

            switch (cursor.events.slice()[origin.index]) {
                .anchor => parser.receive_finish(origin, token.position),
                .start => |held| {
                    cursor.events.finish();
                    parser.value = .of(held.kind, token.position, origin);
                    parser.value.is_type_element = cursor.raw[token.position] == .tilde;
                },
                .finish, .layout, .token, .tombstone => unreachable,
            }
        }

        assert(origin.index == state.origin.index);
    }

    fn receive_finish(parser: *Parser, origin: Checkpoint, position: u32) void {
        assert(origin.index < parser.cursor.events.count());
        assert(parser.cursor.raw[position] == .arrow);

        if (parser.value.kind == .chan_type) {
            parser.channel_receive(origin, position);
            parser.value = .of(.chan_type, position, origin);
        } else {
            parser.cursor.enclose(origin, .unary_expr);
            parser.value = .of(.unary_expr, position, origin);
        }
    }

    fn channel_receive(parser: *Parser, origin: Checkpoint, position: u32) void {
        assert(parser.value.kind == .chan_type);
        assert(parser.value.origin.index > origin.index);
        assert(position < parser.cursor.count());

        const cursor = &parser.cursor;
        const events = cursor.events;
        var arrow = position;
        var channel = parser.value.origin;
        var target = origin;

        for (0..events.count()) |_| {
            const items = events.slice();
            const head = items[channel.index + 1].token;

            events.start_move(.{ .from = channel, .to = target });

            if (cursor.raw[head] == .arrow) {
                cursor.report_with(&.{
                    .expected = .chan_keyword,
                    .kind = .unexpected_token,
                    .position = head,
                });

                return;
            }

            target = layout_skip(items, .{ .index = channel.index + 2 });

            if (items[target.index] != .anchor) return;

            arrow = switch (items[target.index + 1]) {
                .token => |held| held,
                else => return,
            };

            if (cursor.raw[arrow] != .arrow) return;

            channel = layout_skip(items, .{ .index = target.index + 2 });

            const is_channel = switch (items[channel.index]) {
                .start => |held| held.kind == .chan_type,
                else => false,
            };

            if (!is_channel) break;
        }

        cursor.report_at(arrow, .expected_type);
    }

    fn nest_check(parser: *Parser, levels: u32) void {
        assert(levels > 0);
        assert(levels <= nest_excess_max);

        if (parser.nest_count + levels > nest_count_max) parser.cursor.stop();
    }

    fn nest_enter(parser: *Parser) void {
        assert(parser.task_count > 0);
        assert(parser.nest_count < nest_count_max + nest_excess_max);

        parser.nest_check(1);
        parser.nest_count += 1;
    }

    fn nest_leave(parser: *Parser, levels: u32) void {
        assert(levels <= parser.nest_count);
        assert(parser.nest_count <= nest_count_max + nest_excess_max);

        parser.nest_count -= levels;
    }
};

const Resumed = enum {
    called,
    continued,
    returned,
};

const NameRun = struct {
    first: Checkpoint,
    limit: Checkpoint,
};

const Split = enum(u8) {
    always,
    needs_comma,
    none,
};

const Value = struct {
    bare_end: u32,
    bare_head: u32,
    bare_kind: Kind,
    head: u32,
    is_guard: bool,
    is_type_element: bool,
    kind: Kind,
    origin: Checkpoint,
    split: Split,

    const empty: Value = .of(.bad_expr, 0, .{ .index = 0 });

    fn of(kind: Kind, head: u32, origin: Checkpoint) Value {
        assert(kind.is_node());
        assert(head < sentinel);
        assert(origin.index < sentinel);

        return .{
            .bare_end = 0,
            .bare_head = head,
            .bare_kind = kind,
            .head = head,
            .is_guard = false,
            .is_type_element = expression.is_type_element(kind),
            .kind = kind,
            .origin = origin,
            .split = .none,
        };
    }
};

const Simple = struct {
    head: u32,
    is_guard: bool,
    kind: Kind,
    left_count: u32,
    left_last: u32,
    operator: u32,
    origin: Checkpoint,

    const empty: Simple = .{
        .head = 0,
        .is_guard = false,
        .kind = .bad_stmt,
        .left_count = 0,
        .left_last = 0,
        .operator = 0,
        .origin = .{ .index = 0 },
    };
};

const Side = struct {
    is_right: bool = false,
    precedence: u8 = expression.precedence_lowest,

    const right: Side = .{ .is_right = true };
};

const Task = union(enum) {
    block: Block,
    call_statement: CallStatement,
    expression: Expression,
    for_statement: ForStatement,
    function_declaration: FunctionDeclaration,
    function_type: FunctionType,
    general_declaration: GeneralDeclaration,
    if_statement: IfStatement,
    index: Index,
    interface_type: InterfaceType,
    literal_value: LiteralValue,
    name_bracket: NameBracket,
    return_statement: ReturnStatement,
    select_statement: SelectStatement,
    signature: Signature,
    simple_statement: SimpleStatement,
    struct_type: StructType,
    switch_statement: SwitchStatement,
    type_expression: TypeExpression,
    type_specification: TypeSpecification,
    type_union: TypeUnion,
    value_specification: ValueSpecification,
};

const Block = struct {
    is_statement: bool = false,
    stage: enum { start, statement, statements } = .start,
};

const CallStatement = struct {
    keyword_end: u32 = 0,
    stage: enum { finish, start } = .start,
};

const Expression = struct {
    argument_count: u8 = 0,
    has_type_argument: bool = false,
    head: u32,
    is_named: bool = false,
    is_spread: bool = false,
    nest_count: u32 = 0,
    operand: Checkpoint = .{ .index = 0 },
    operand_head: u32 = 0,
    operator: Kind = .error_token,
    origin: Checkpoint,
    precedence: u8 = expression.precedence_lowest,
    prefix_count: u32 = 0,
    split: Split = .none,
    stage: Stage = .start,
    was_right: bool,

    const Stage = enum(u8) {
        argument,
        arguments,
        assertion,
        body,
        literal,
        operator,
        paren,
        postfix,
        right,
        signature,
        start,
    };
};

const ForStatement = struct {
    level: i32 = 0,
    origin: Checkpoint = .{ .index = 0 },
    stage: Stage = .start,

    const Stage = enum(u8) {
        body,
        finish,
        first,
        range,
        second,
        separator,
        start,
        terminator,
        third,
    };
};

const FunctionDeclaration = struct {
    bracket: u32 = 0,
    has_receiver: bool = false,
    stage: Stage = .start,

    const Stage = enum(u8) {
        body,
        finish,
        name,
        parameters,
        start,
        terminator,
        type_parameters,
    };
};

const FunctionType = struct {
    bracket: u32,
    stage: enum { finish, parameters, type_parameters } = .type_parameters,
};

const GeneralDeclaration = struct {
    is_statement: bool = false,
    keyword: Kind,
    stage: enum { finish, group, start } = .start,
};

const IfStatement = struct {
    level: i32 = 0,
    open_count: u32 = 0,
    stage: Stage = .start,

    const Stage = enum(u8) {
        alternative,
        body,
        finish,
        first,
        second,
        separator,
        start,
        terminator,
    };
};

const Index = struct {
    argument_count: u32 = 0,
    bounds: [2]bool = @splat(false),
    colon_count: u8 = 0,
    colons: [2]u32 = @splat(0),
    head: u32,
    origin: Checkpoint,
    stage: enum { argument, bound, colon, comma, empty, finish, first, start } = .start,
};

const InterfaceType = struct {
    bracket: u32 = 0,
    head: u32 = 0,
    origin: Checkpoint = .{ .index = 0 },
    stage: Stage = .start,

    const Stage = enum(u8) {
        argument,
        element,
        element_end,
        parameters,
        start,
        type_union,
    };
};

const LiteralValue = struct {
    origin: Checkpoint = .{ .index = 0 },
    stage: enum { element, finish, key, separator, start, value } = .start,
};

const NameBracket = struct {
    anchor: Checkpoint = .{ .index = 0 },
    argument_count: u32 = 0,
    bracket: u32 = 0,
    comma: u32 = sentinel,
    head: u32,
    origin: Checkpoint,
    stage: enum { argument, close, element, start } = .start,
};

const ReturnStatement = struct {
    stage: enum { finish, start, values } = .start,
};

const SelectStatement = struct {
    head: u32 = 0,
    left_count: u32 = 0,
    origin: Checkpoint = .{ .index = 0 },
    stage: Stage = .start,

    const Stage = enum(u8) {
        clause,
        colon,
        left,
        received,
        sent,
        start,
        statement,
        statements,
    };
};

const Role = enum(u8) {
    parameters,
    receiver,
    results,
    type_parameters,

    fn closer(role: Role) Kind {
        return if (role == .type_parameters) .bracket_close else .paren_close;
    }

    fn is_variadic(role: Role) bool {
        return switch (role) {
            .parameters, .receiver => true,
            .results, .type_parameters => false,
        };
    }

    fn opener(role: Role) Kind {
        return if (role == .type_parameters) .bracket_open else .paren_open;
    }
};

const Signature = struct {
    dots: u32 = 0,
    entry: Checkpoint = .{ .index = 0 },
    entry_head: u32 = 0,
    has_entries: bool = false,
    has_named: bool = false,
    head: u32 = 0,
    is_followed: bool = false,
    is_wrapped: bool = false,
    names: ?Checkpoint = null,
    role: Role = .parameters,
    stage: Stage = .start,
    unnamed: u32 = sentinel,
    variadic: u32 = sentinel,

    const Stage = enum(u8) {
        bracket,
        close,
        dots,
        dots_named,
        entry,
        finish,
        name,
        named,
        result,
        separator,
        start,
        typed,
    };
};

const SimpleStatement = struct {
    head: u32 = 0,
    is_name: bool = false,
    left_count: u32 = 0,
    left_end: u32 = 0,
    left_last: u32 = 0,
    mode: enum { header, range, statement } = .header,
    operator: u32 = 0,
    origin: Checkpoint = .{ .index = 0 },
    right_count: u32 = 0,
    stage: enum { finish, labeled, left, range, right, start, value } = .start,
};

const StructType = struct {
    is_parenthesized: bool = false,
    is_star: bool = false,
    stage: enum { embedded, field, start, tag } = .start,
};

const SwitchStatement = struct {
    level: i32 = 0,
    origin: Checkpoint = .{ .index = 0 },
    stage: Stage = .start,

    const Stage = enum(u8) {
        body,
        clause,
        colon,
        expressions,
        first,
        separator,
        start,
        statement,
        statements,
        tag,
    };
};

const TypeExpression = struct {
    argument_count: u32 = 0,
    head: u32,
    kind: Kind = .bad_expr,
    name: Checkpoint = .{ .index = 0 },
    nest_count: u32 = 0,
    open_count: u32 = 0,
    origin: Checkpoint,
    stage: Stage = .start,

    const Stage = enum(u8) {
        argument,
        array,
        finish,
        instance,
        key,
        length,
        paren,
        start,
    };
};

const TypeSpecification = struct {
    anchor: Checkpoint = .{ .index = 0 },
    head: u32 = 0,
    name: Checkpoint = .{ .index = 0 },
    stage: enum { bracketed, decision, element, finish, parameters, start } = .start,
};

const TypeUnion = struct {
    head: u32 = 0,
    is_tilde: bool = false,
    origin: Checkpoint = .{ .index = 0 },
    stage: enum { first, operator, second, start } = .start,
};

const ValueSpecification = struct {
    is_constant: bool = false,
    stage: enum { assignment, finish, import, start, values } = .start,
};

const PrefixToken = struct {
    index: u32,
    position: u32,
};

const argument_count_max: u8 = 2;
const nest_count_max: u32 = 100_000;
const nest_excess_max: u32 = 4;
const sentinel: u32 = std.math.maxInt(u32);
const task_chain_max: u32 = 3;
const task_count_max: u32 = (nest_count_max + 1) * task_chain_max + 64;
const token_resume_count_max: u32 = 1 << 10;

comptime {
    assert(@sizeOf(Task) <= 48);
    assert(@sizeOf(Value) <= 32);
}

fn diagnostics_settle(tree: *Tree, source_end: u32) void {
    assert(tree.diagnostics.count() <= tree.diagnostics.capacity());

    const held = tree.diagnostics.slice();

    std.sort.block(Diagnostic, held, {}, diagnostic_precedes);

    var kept: u32 = 0;

    for (held) |diagnostic| {
        assert(diagnostic.span.offset <= source_end);

        if (repeats(held[0..kept], &diagnostic)) continue;

        if (diagnostic.span.offset == source_end) {
            if (kept > 0) continue;
        }

        held[kept] = diagnostic;
        kept += 1;
    }

    tree.diagnostics.truncate(kept);

    assert(tree.diagnostics.count() == kept);
}

fn diagnostic_precedes(_: void, first: Diagnostic, second: Diagnostic) bool {
    assert(first.span.length <= std.math.maxInt(u32) - first.span.offset);
    assert(second.span.length <= std.math.maxInt(u32) - second.span.offset);

    return first.span.offset < second.span.offset;
}

fn layout_skip(events: []const Events.Event, from: Checkpoint) Checkpoint {
    assert(from.index < events.len);

    for (events[from.index..], from.index..) |event, index| {
        if (event != .layout) return .{ .index = @intCast(index) };
    }

    unreachable;
}

fn opens_declaration(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .const_keyword, .func_keyword, .import_keyword, .type_keyword, .var_keyword => true,
        else => false,
    };
}

fn prefix_token(events: []const Events.Event, origin: Checkpoint) PrefixToken {
    assert(origin.index > 1);
    assert(origin.index <= events.len);

    var index = origin.index;

    while (index > 0) {
        index -= 1;

        switch (events[index]) {
            .layout => {},
            .token => |position| return .{ .index = index, .position = position },
            .anchor, .finish, .start, .tombstone => unreachable,
        }
    }

    unreachable;
}

fn starts_simple(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .ampersand,
        .arrow,
        .bang,
        .bracket_open,
        .caret,
        .chan_keyword,
        .func_keyword,
        .identifier,
        .interface_keyword,
        .map_keyword,
        .minus,
        .number,
        .paren_open,
        .plus,
        .rune_literal,
        .star,
        .string_literal,
        .struct_keyword,
        => true,
        else => false,
    };
}

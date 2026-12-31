const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const ErrorTag = @import("parse_error.zig").Tag;
const Kind = @import("kind.zig").Kind;
const Lexeme = @import("check_tokenizer.zig").Lexeme;
const Tag = @import("check_tokenizer.zig").Tag;
const Tokenizer = @import("check_tokenizer.zig").Tokenizer;
const frame_depth_max = @import("../tree.zig").frame_depth_max;

pub const Failure = struct {
    expected: ?Kind,
    found: u32,
    is_note: bool = false,
    kind: Diagnostic.Kind,
    offset: u32,
    tag: ErrorTag,
};

pub const Mode = enum {
    zig,
    zon,
};

pub const Checker = struct {
    exhausted: bool,
    frame_count: u32,
    frames: [frame_count_max]Frame,
    pending: [pending_count_max]Failure,
    pending_count: u32,
    pending_head: u32,
    position: u32,
    produced: u32,
    result: Result,
    ring: [ring_size]Lexeme,
    source: []const u8,
    step: u64,
    steps_max: u64,
    tokenizer: Tokenizer,

    pub fn check(checker: *Checker, source: []const u8, mode: Mode) ?Failure {
        assert(source.len < std.math.maxInt(u32));

        checker.begin(source, mode);

        return checker.next_failure();
    }

    pub fn begin(checker: *Checker, source: []const u8, mode: Mode) void {
        assert(source.len < std.math.maxInt(u32));

        checker.exhausted = false;
        checker.frame_count = 0;
        checker.pending_count = 0;
        checker.pending_head = 0;
        checker.position = 0;
        checker.produced = 0;
        checker.result = .absent;
        checker.source = source;
        checker.step = 0;
        checker.steps_max = (@as(u64, source.len) + step_padding) * step_count_per_byte;
        checker.tokenizer = .init(source);

        const process: Proc = switch (mode) {
            .zig => .root,
            .zon => .root_zon,
        };

        checker.frames[0] = .of(process, .none);
        checker.frame_count = 1;

        assert(checker.frame_count == 1);
    }

    pub fn next_failure(checker: *Checker) ?Failure {
        assert(checker.pending_count <= pending_count_max);
        assert(checker.pending_head < pending_count_max);

        if (checker.pending_count > 0) return checker.pop_pending();
        if (checker.exhausted) return null;

        while (checker.frame_count > 0) {
            assert(checker.step < checker.steps_max);

            checker.step += 1;
            checker.advance();

            if (checker.exhausted) {
                checker.pending_count = 0;

                return null;
            }

            if (checker.pending_count > 0) return checker.pop_pending();
        }

        return null;
    }

    fn pop_pending(checker: *Checker) Failure {
        assert(checker.pending_count > 0);
        assert(checker.pending_head < pending_count_max);

        const failure = checker.pending[checker.pending_head];

        checker.pending_head = (checker.pending_head + 1) % pending_count_max;
        checker.pending_count -= 1;

        return failure;
    }

    fn advance(checker: *Checker) void {
        assert(checker.frame_count > 0);
        assert(!checker.exhausted);

        const frame = &checker.frames[checker.frame_count - 1];

        switch (frame.process) {
            .assign => checker.assign(frame),
            .asm_input => checker.asm_input(frame),
            .asm_output => checker.asm_output(frame),
            .assembly => checker.assembly(frame),
            .attribute => checker.attribute(frame),
            .block => checker.block(frame),
            .block_statement => checker.block_statement(frame),
            .builtin_call => checker.builtin_call(frame),
            .c_style_container => checker.c_style_container(frame),
            .container => checker.container(frame),
            .container_field => checker.container_field(frame),
            .continued => checker.continued(frame),
            .curly => checker.curly(frame),
            .declaration => checker.declaration(frame),
            .error_union => checker.error_union(frame),
            .expression => checker.expression(frame),
            .for_expression => checker.for_expression(frame),
            .for_prefix => checker.for_prefix(frame),
            .for_statement => checker.for_statement(frame),
            .function => checker.function(frame),
            .global => checker.global(frame),
            .if_expression => checker.if_expression(frame),
            .if_statement => checker.if_statement(frame),
            .init_list => checker.init_list(frame),
            .labeled => checker.labeled(frame),
            .loop_statement => checker.loop_statement(frame),
            .members => checker.members(frame),
            .parameters => checker.parameters(frame),
            .primary => checker.primary(frame),
            .primary_type => checker.primary_type(frame),
            .prong => checker.prong(frame),
            .prongs => checker.prongs(frame),
            .root => checker.root(frame),
            .root_zon => checker.root_zon(frame),
            .single_assign => checker.single_assign(frame),
            .statement => checker.statement(frame),
            .suffix => checker.suffix(frame),
            .switch_expression => checker.switch_expression(frame),
            .test_declaration => checker.test_declaration(frame),
            .type_expression => checker.type_expression(frame),
            .variable => checker.variable(frame),
            .variable_statement => checker.variable_statement(frame),
            .while_expression => checker.while_expression(frame),
            .while_statement => checker.while_statement(frame),
        }
    }

    fn root(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .root);
        assert(checker.frame_count == 1);

        switch (frame.stage) {
            0 => checker.call(frame, 1, .members, .none),
            1 => {
                if (checker.current() != .eof) checker.warn_token(.eof);

                checker.returns(frame, false, offset_none);
            },
            else => unreachable,
        }
    }

    fn root_zon(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .root_zon);
        assert(checker.frame_count == 1);

        switch (frame.stage) {
            0 => checker.call_expression(frame, 1, 0),
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (checker.current() != .eof) checker.warn_token(.eof);

                checker.returns(frame, false, offset_none);
            },
            else => unreachable,
        }
    }

    fn members(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .members);
        assert(frame.slots[slot_state] <= field_state_error);

        stage: switch (frame.stage) {
            0 => {
                for (0..checker.steps_bound()) |_| {
                    if (!checker.eat(.container_doc_comment)) break;
                }

                continue :stage 1;
            },
            1 => checker.members_open(frame),
            2 => {
                if (checker.result.present) checker.members_declared(frame, checker.result.main);

                continue :stage 1;
            },
            3 => {
                checker.members_declared(frame, frame.slots[slot_main]);

                continue :stage 1;
            },
            4 => checker.members_field(frame),
            5 => continue :stage 1,
            6 => checker.members_field_open(frame),
            else => unreachable,
        }
    }

    fn members_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .members);
        assert(frame.stage <= 6);

        const doc = checker.doc_comments() orelse offset_none;

        switch (checker.current()) {
            .test_keyword => {
                if (doc != offset_none) checker.warn_at(doc, .doc_comment_on_test);

                checker.call(frame, 2, .test_declaration, .none);
            },
            .comptime_keyword => {
                if (checker.peek(1) != .brace_open) return checker.members_field_open(frame);
                if (doc != offset_none) checker.warn_at(doc, .doc_comment_on_comptime);

                frame.slots[slot_main] = checker.here();

                checker.bump();
                checker.call(frame, 3, .block, .none);
            },
            .eof, .brace_close => {
                if (doc != offset_none) checker.warn_at(doc, .doc_comment_unattached);

                checker.returns(frame, false, offset_none);
            },
            else => |tag| checker.members_other(frame, tag),
        }
    }

    fn members_other(checker: *Checker, frame: *Frame, tag: Tag) void {
        assert(frame.process == .members);
        assert(tag != .eof);

        switch (tag) {
            .pub_keyword,
            .const_keyword,
            .var_keyword,
            .threadlocal_keyword,
            .export_keyword,
            .extern_keyword,
            .inline_keyword,
            .noinline_keyword,
            .fn_keyword,
            => {
                if (tag == .extern_keyword) {
                    const contained = checker.peek(1).is_container_keyword();
                    if (contained) return checker.members_field_open(frame);
                }

                if (tag == .inline_keyword) {
                    const looped = checker.peek(1).is_loop_keyword();
                    if (looped) return checker.members_field_open(frame);
                }

                if (tag == .pub_keyword) checker.bump();

                checker.call(frame, 2, .declaration, .none);
            },
            else => {
                if (checker.is_c_style()) return checker.call(frame, 5, .c_style_container, .none);

                checker.members_field_open(frame);
            },
        }
    }

    fn members_field_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .members);
        assert(!checker.exhausted);

        const field_offset = checker.here();

        switch (frame.slots[slot_state]) {
            field_state_none => frame.slots[slot_state] = field_state_seen,
            field_state_seen, field_state_error => {},
            field_state_end => {
                checker.warn_at(frame.slots[slot_end], .declaration_between_fields);
                checker.note_at(frame.slots[slot_last_field], .field_previous);
                checker.note_at(field_offset, .field_next);
                frame.slots[slot_state] = field_state_error;
            },
            else => unreachable,
        }

        frame.slots[slot_last_field] = field_offset;
        frame.mark = if (checker.current() == .identifier) mark_field_identifier else 0;

        checker.call(frame, 4, .container_field, .none);
    }

    fn members_field(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .members);
        assert(checker.result.present);

        switch (checker.current()) {
            .comma => {
                checker.bump();
                frame.stage = 1;
            },
            .brace_close, .eof => checker.returns(frame, false, offset_none),
            else => {
                checker.warn(.comma_after_field_expected);

                if (checker.current() == .semicolon) {
                    if (frame.mark & mark_field_identifier != 0) {
                        checker.note_at(frame.slots[slot_last_field], .variable_declare_hint);
                    }
                }

                checker.find_next_member();
                frame.stage = 1;
            },
        }
    }

    fn members_declared(checker: *const Checker, frame: *Frame, main: u32) void {
        assert(frame.process == .members);
        assert(!checker.exhausted);
        assert(main < std.math.maxInt(u32));

        if (frame.slots[slot_state] != field_state_seen) return;

        frame.slots[slot_state] = field_state_end;
        frame.slots[slot_end] = main;
    }

    fn is_c_style(checker: *Checker) bool {
        assert(!checker.exhausted);

        switch (checker.current()) {
            .enum_keyword, .union_keyword, .struct_keyword => {},
            else => return false,
        }

        return checker.peek(1) == .identifier;
    }

    fn c_style_container(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .c_style_container);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                const c_style = checker.is_c_style();

                assert(c_style);

                const keyword = kind_of(checker.current()).?;

                checker.bump();

                const identifier = checker.here();

                checker.bump();
                checker.warn_at_expected(identifier, .container_in_c_style, keyword);
                checker.note_at_expected(identifier, .container_in_zig_style, keyword);

                if (!checker.expect(.brace_open)) return;

                checker.call(frame, 1, .members, .none);
            },
            1 => {
                if (!checker.expect(.brace_close)) return;

                if (!checker.eat(.semicolon)) {
                    checker.warn(.semicolon_after_declaration_expected);
                }

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn test_declaration(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .test_declaration);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .test_keyword);

                frame.slots[slot_main] = checker.here();

                checker.bump();

                switch (checker.current()) {
                    .text, .identifier => checker.bump(),
                    else => {},
                }

                if (checker.current() != .brace_open) return checker.fail(.block_expected);

                checker.call(frame, 1, .block, .none);
            },
            1 => checker.returns(frame, true, frame.slots[slot_main]),
            else => unreachable,
        }
    }

    fn declaration(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .declaration);
        assert(frame.stage <= 4);

        switch (frame.stage) {
            0 => checker.declaration_open(frame),
            1 => switch (checker.current()) {
                .semicolon => {
                    checker.bump();
                    checker.returns(frame, true, checker.result.main);
                },
                .brace_open => {
                    if (frame.mark & mark_extern != 0) {
                        checker.warn_at(frame.slots[slot_first], .extern_function_body);

                        return checker.returns(frame, false, offset_none);
                    }

                    frame.slots[slot_main] = checker.result.main;

                    checker.call(frame, 2, .block, .none);
                },
                else => {
                    checker.warn(.semicolon_or_brace_expected);
                    checker.returns(frame, false, offset_none);
                },
            },
            2 => checker.returns(frame, true, frame.slots[slot_main]),
            3 => checker.declaration_variable(frame),
            4 => checker.returns(frame, true, checker.result.main),
            else => unreachable,
        }
    }

    fn declaration_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .declaration);
        assert(frame.stage == 0);

        frame.slots[slot_first] = checker.here();

        switch (checker.current()) {
            .extern_keyword => {
                checker.bump();
                _ = checker.eat(.text);
                frame.mark |= mark_extern | mark_variable_or_function;
            },
            .export_keyword => {
                checker.bump();
                frame.mark |= mark_variable_or_function;
            },
            .inline_keyword, .noinline_keyword => {
                checker.bump();
                frame.mark |= mark_function;
            },
            else => {},
        }

        if (checker.current() == .fn_keyword) return checker.call(frame, 1, .function, .none);

        frame.stage = 3;
    }

    fn declaration_variable(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .declaration);
        assert(frame.stage == 3);

        if (frame.mark & mark_function != 0) return checker.fail(.function_expected);

        const local = checker.eat(.threadlocal_keyword);

        switch (checker.current()) {
            .const_keyword, .var_keyword => return checker.call(frame, 4, .global, .none),
            else => {},
        }

        if (local) return checker.fail(.variable_expected);

        if (frame.mark & mark_variable_or_function != 0) {
            return checker.fail(.variable_or_function_expected);
        }

        checker.fail(.public_item_expected);
    }

    fn function(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .function);
        assert(frame.stage <= 6);

        stage: switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .fn_keyword);

                frame.slots[slot_main] = checker.here();

                checker.bump();
                _ = checker.eat(.identifier);

                checker.call(frame, 1, .parameters, .none);
            },
            1 => {
                if (checker.current() == .align_keyword) {
                    return checker.call(frame, 2, .attribute, .none);
                }

                continue :stage 2;
            },
            2 => {
                if (checker.current() == .addrspace_keyword) {
                    return checker.call(frame, 3, .attribute, .none);
                }

                continue :stage 3;
            },
            3 => {
                if (checker.current() == .linksection_keyword) {
                    return checker.call(frame, 4, .attribute, .none);
                }

                continue :stage 4;
            },
            4 => {
                if (checker.current() == .callconv_keyword) {
                    return checker.call(frame, 5, .attribute, .none);
                }

                continue :stage 5;
            },
            5 => {
                _ = checker.eat(.bang);

                checker.call(frame, 6, .type_expression, .none);
            },
            6 => {
                if (!checker.result.present) checker.warn(.return_type_expected);

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn attribute(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .attribute);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag.is_attribute_keyword());

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn parameters(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .parameters);
        assert(frame.slots[slot_state] <= varargs_error);

        stage: switch (frame.stage) {
            0 => {
                if (!checker.expect(.paren_open)) return;

                continue :stage 1;
            },
            1 => {
                if (checker.eat(.paren_close)) continue :stage 3;

                checker.parameters_open(frame);
            },
            2 => checker.parameters_separator(frame),
            3 => checker.returns(frame, true, offset_none),
            else => unreachable,
        }
    }

    fn parameters_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .parameters);
        assert(frame.stage <= 1);

        if (frame.slots[slot_state] == varargs_seen) {
            checker.warn(.varargs_not_final);
            frame.slots[slot_state] = varargs_error;
        }

        if (checker.eat(.dot_dot_dot)) {
            if (frame.slots[slot_state] == varargs_none) frame.slots[slot_state] = varargs_seen;

            frame.stage = 2;

            return;
        }

        _ = checker.doc_comments();

        switch (checker.current()) {
            .noalias_keyword, .comptime_keyword => checker.bump(),
            else => {},
        }

        _ = checker.eat_pair(&.{ .first = .identifier, .second = .colon });

        if (checker.eat(.anytype_keyword)) {
            frame.stage = 2;

            return;
        }

        checker.call(frame, 2, .type_expression, .{ .expect = true });
    }

    fn parameters_separator(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .parameters);
        assert(frame.stage == 2);

        switch (checker.current()) {
            .comma => {
                checker.bump();
                frame.stage = 1;
            },
            .paren_close => {
                checker.bump();
                frame.stage = 3;
            },
            .colon, .brace_close, .bracket_close => checker.fail_token(.paren_close),
            else => {
                checker.warn(.comma_after_parameter_expected);
                frame.stage = 1;
            },
        }
    }

    fn variable(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .variable);
        assert(frame.stage <= 4);

        stage: switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag.is_declaration_keyword());

                frame.slots[slot_main] = checker.here();

                checker.bump();

                if (!checker.expect(.identifier)) return;

                if (checker.eat(.colon)) {
                    return checker.call(frame, 1, .type_expression, .{ .expect = true });
                }

                continue :stage 1;
            },
            1 => {
                if (checker.current() == .align_keyword) {
                    return checker.call(frame, 2, .attribute, .none);
                }

                continue :stage 2;
            },
            2 => {
                if (checker.current() == .addrspace_keyword) {
                    return checker.call(frame, 3, .attribute, .none);
                }

                continue :stage 3;
            },
            3 => {
                if (checker.current() == .linksection_keyword) {
                    return checker.call(frame, 4, .attribute, .none);
                }

                continue :stage 4;
            },
            4 => checker.returns(frame, true, frame.slots[slot_main]),
            else => unreachable,
        }
    }

    fn global(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .global);
        assert(frame.stage <= 3);

        stage: switch (frame.stage) {
            0 => checker.call(frame, 1, .variable, .none),
            1 => {
                frame.slots[slot_main] = checker.result.main;

                switch (checker.current()) {
                    .equal_equal => {
                        checker.warn(.equal_equal_in_declaration);
                        checker.bump();

                        return checker.call_expression(frame, 2, 0);
                    },
                    .equal => {
                        checker.bump();

                        return checker.call_expression(frame, 2, 0);
                    },
                    else => continue :stage 3,
                }
            },
            2 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                continue :stage 3;
            },
            3 => {
                if (!checker.eat(.semicolon)) {
                    return checker.fail(.semicolon_after_declaration_expected);
                }

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn container_field(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .container_field);
        assert(frame.stage <= 3);

        stage: switch (frame.stage) {
            0 => {
                _ = checker.eat(.comptime_keyword);
                _ = checker.eat_pair(&.{ .first = .identifier, .second = .colon });

                checker.call(frame, 1, .type_expression, .{ .expect = true });
            },
            1 => {
                if (checker.current() == .align_keyword) {
                    return checker.call(frame, 2, .attribute, .none);
                }

                continue :stage 2;
            },
            2 => {
                if (checker.eat(.equal)) return checker.call_expression(frame, 3, 0);

                checker.returns(frame, true, offset_none);
            },
            3 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .statement);
        assert(frame.stage <= 4);

        switch (frame.stage) {
            0 => checker.statement_open(frame),
            1 => checker.returns(frame, true, offset_none),
            2 => {
                if (!checker.result.present) {
                    return checker.fail(.expression_or_assignment_expected);
                }

                checker.semicolon_closed(frame);
            },
            3 => {
                if (checker.result.present) return checker.returns(frame, true, offset_none);
                if (frame.flags.block_level) return checker.tail(frame, .variable_statement, .none);

                checker.call(frame, 2, .assign, .none);
            },
            else => unreachable,
        }
    }

    fn statement_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .statement);
        assert(frame.stage == 0);

        if (checker.eat(.comptime_keyword)) {
            if (checker.block_expression_open(frame, 1)) return;
            if (frame.flags.block_level) return checker.tail(frame, .variable_statement, .none);
            return checker.call(frame, 2, .assign, .none);
        }

        switch (checker.current()) {
            .nosuspend_keyword, .suspend_keyword => {
                checker.bump();

                return checker.tail(frame, .block_statement, .none);
            },
            .defer_keyword, .errdefer_keyword => if (frame.flags.block_level) {
                checker.bump();

                return checker.tail(frame, .block_statement, .none);
            },
            .if_keyword => return checker.tail(frame, .if_statement, .none),
            .enum_keyword, .struct_keyword, .union_keyword => {
                if (checker.is_c_style()) return checker.tail(frame, .c_style_container, .none);
            },
            else => {},
        }

        checker.call(frame, 3, .labeled, .none);
    }

    fn block_expression_open(checker: *Checker, frame: *Frame, stage: u8) bool {
        assert(!checker.exhausted);
        assert(stage > frame.stage);

        switch (checker.current()) {
            .identifier => {
                if (checker.peek(1) != .colon) return false;
                if (checker.peek(2) != .brace_open) return false;

                checker.bump();
                checker.bump();
            },
            .brace_open => {},
            else => return false,
        }

        checker.call(frame, stage, .block, .none);

        return true;
    }

    fn semicolon_closed(checker: *Checker, frame: *Frame) void {
        assert(!checker.exhausted);
        assert(frame.stage > 0);

        if (!checker.eat(.semicolon)) checker.warn(.semicolon_after_statement_expected);

        checker.returns(frame, true, offset_none);
    }

    fn labeled(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .labeled);
        assert(frame.stage <= 6);

        stage: switch (frame.stage) {
            0 => checker.labeled_open(frame),
            1 => {
                if (!checker.result.present) return checker.labeled_unlabelable(frame);

                if (checker.current() == .align_keyword) {
                    frame.mark |= mark_attributed;

                    return checker.call(frame, 2, .attribute, .none);
                }

                continue :stage 2;
            },
            2 => {
                if (checker.current() == .addrspace_keyword) {
                    frame.mark |= mark_attributed;

                    return checker.call(frame, 3, .attribute, .none);
                }

                continue :stage 3;
            },
            3 => {
                if (checker.current() == .linksection_keyword) {
                    frame.mark |= mark_attributed;

                    return checker.call(frame, 4, .attribute, .none);
                }

                continue :stage 4;
            },
            4 => {
                if (checker.eat(.equal)) return checker.call_expression(frame, 5, 0);

                continue :stage 6;
            },
            5 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                frame.mark |= mark_attributed;

                continue :stage 6;
            },
            6 => checker.labeled_failed(frame),
            else => unreachable,
        }
    }

    fn labeled_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .labeled);
        assert(frame.stage == 0);

        const label = checker.here();
        const labelled = checker.eat_pair(&.{ .first = .identifier, .second = .colon });

        switch (checker.current()) {
            .brace_open => return checker.tail(frame, .block, .none),
            .inline_keyword, .for_keyword, .while_keyword => {
                return checker.tail(frame, .loop_statement, .none);
            },
            .switch_keyword => {
                const main = if (labelled) label else checker.here();

                checker.tail(frame, .switch_expression, .none);
                frame.slots[slot_main] = main;

                return;
            },
            else => {},
        }

        if (!labelled) return checker.returns(frame, false, offset_none);

        frame.slots[slot_label] = label;
        frame.slots[slot_after] = checker.here_reported(true);
        frame.slots[slot_after_found] = checker.here();

        checker.call(frame, 1, .type_expression, .none);
    }

    fn labeled_failed(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .labeled);
        assert(frame.stage >= 1);

        if (frame.mark & mark_attributed != 0) {
            return checker.fail_at(frame.slots[slot_label], .variable_constant_expected);
        }

        checker.labeled_unlabelable(frame);
    }

    fn labeled_unlabelable(checker: *Checker, frame: *const Frame) void {
        assert(frame.process == .labeled);
        assert(frame.slots[slot_after] <= frame.slots[slot_after_found]);

        checker.fail_with(.{
            .expected = problem_expected(.labelable_expected),
            .found = frame.slots[slot_after_found],
            .kind = problem_kind(.labelable_expected),
            .offset = frame.slots[slot_after],
            .tag = .labelable_expected,
        });
    }

    fn loop_statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .loop_statement);
        assert(frame.stage == 0);

        const inlined = checker.eat(.inline_keyword);

        switch (checker.current()) {
            .for_keyword => return checker.tail(frame, .for_statement, .none),
            .while_keyword => return checker.tail(frame, .while_statement, .none),
            else => {},
        }

        if (inlined) return checker.fail(.inlinable_expected);

        checker.returns(frame, false, offset_none);
    }

    fn for_statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .for_statement);
        assert(frame.stage <= 4);

        stage: switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .for_keyword);

                checker.bump();
                checker.call(frame, 1, .for_prefix, .none);
            },
            1 => {
                if (checker.block_expression_open(frame, 3)) return;

                checker.call(frame, 2, .assign, .none);
            },
            2 => {
                if (!checker.result.present) return checker.fail(.block_or_assignment_expected);

                if (checker.eat(.semicolon)) {
                    frame.flags.semicolon_seen = true;
                } else {
                    frame.flags.else_required = true;
                }

                continue :stage 3;
            },
            3 => {
                if (!frame.flags.semicolon_seen) {
                    if (checker.eat(.else_keyword)) {
                        return checker.call(frame, 4, .statement, .none);
                    }
                }

                if (frame.flags.else_required) checker.warn(.semicolon_or_else_expected);

                checker.returns(frame, true, offset_none);
            },
            4 => checker.returns(frame, true, offset_none),
            else => unreachable,
        }
    }

    fn while_statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .while_statement);
        assert(frame.stage <= 6);

        stage: switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .while_keyword);

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.condition_closed()) return;
                if (checker.current() == .colon) return checker.call(frame, 2, .continued, .none);

                continue :stage 2;
            },
            2 => {
                if (checker.block_expression_open(frame, 4)) return;

                checker.call(frame, 3, .assign, .none);
            },
            3 => {
                if (!checker.result.present) return checker.fail(.block_or_assignment_expected);
                if (checker.eat(.semicolon)) return checker.returns(frame, true, offset_none);

                frame.flags.else_required = true;

                continue :stage 4;
            },
            4 => {
                if (checker.eat(.else_keyword)) {
                    if (!checker.payload()) return;
                    return checker.call(frame, 5, .statement, .none);
                }

                if (frame.flags.else_required) checker.warn(.semicolon_or_else_expected);

                checker.returns(frame, true, offset_none);
            },
            5 => checker.returns(frame, true, offset_none),
            else => unreachable,
        }
    }

    fn condition_closed(checker: *Checker) bool {
        assert(!checker.exhausted);
        assert(checker.frame_count > 0);

        if (!checker.result.present) {
            checker.fail(.expression_expected);

            return false;
        }

        if (!checker.expect(.paren_close)) return false;
        return checker.pointer_payload();
    }

    fn if_statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .if_statement);
        assert(frame.stage <= 4);

        stage: switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .if_keyword);

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.condition_closed()) return;
                if (checker.block_expression_open(frame, 3)) return;

                checker.call(frame, 2, .assign, .none);
            },
            2 => {
                if (!checker.result.present) return checker.fail(.block_or_assignment_expected);
                if (checker.eat(.semicolon)) return checker.returns(frame, true, offset_none);

                frame.flags.else_required = true;

                continue :stage 3;
            },
            3 => {
                if (checker.eat(.else_keyword)) {
                    if (!checker.payload()) return;
                    return checker.call(frame, 4, .statement, .none);
                }

                if (frame.flags.else_required) checker.warn(.semicolon_or_else_expected);

                checker.returns(frame, true, offset_none);
            },
            4 => checker.returns(frame, true, offset_none),
            else => unreachable,
        }
    }

    fn block_statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .block_statement);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                if (checker.current() == .identifier) {
                    if (checker.peek(1) == .colon) {
                        if (checker.peek(2) == .brace_open) {
                            checker.bump();
                            checker.bump();

                            return checker.tail(frame, .block, .none);
                        }
                    }
                }

                if (checker.current() == .brace_open) return checker.tail(frame, .block, .none);

                checker.call(frame, 1, .assign, .none);
            },
            1 => {
                if (!checker.result.present) return checker.fail(.block_or_expression_expected);

                checker.semicolon_closed(frame);
            },
            else => unreachable,
        }
    }

    fn variable_statement(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .variable_statement);
        assert(frame.stage <= 6);

        stage: switch (frame.stage) {
            0 => {
                if (checker.current().is_declaration_keyword()) {
                    return checker.call(frame, 1, .variable, .none);
                }

                checker.call_expression(frame, 2, 0);
            },
            1 => {
                if (frame.slots[slot_count] == 0) frame.mark |= mark_declared;

                frame.slots[slot_count] += 1;

                continue :stage 3;
            },
            2 => {
                if (!checker.result.present) {
                    if (frame.slots[slot_count] == 0) return checker.fail(.statement_expected);
                    return checker.fail(.expression_or_variable_expected);
                }

                frame.slots[slot_count] += 1;

                continue :stage 3;
            },
            3 => {
                if (checker.eat(.comma)) continue :stage 0;
                if (checker.eat(.equal)) return checker.call_expression(frame, 4, 0);

                checker.variable_statement_unassigned(frame);
            },
            4 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.semicolon_closed(frame);
            },
            else => unreachable,
        }
    }

    fn variable_statement_unassigned(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .variable_statement);
        assert(frame.slots[slot_count] > 0);

        const declared = frame.mark & mark_declared != 0;
        const definite = frame.slots[slot_count] > 1 or declared;

        if (definite) {
            if (checker.current() == .equal_equal) {
                checker.warn(.equal_equal_in_declaration);
                checker.bump();

                return checker.call_expression(frame, 4, 0);
            }

            return checker.fail_token(.equal);
        }

        if (checker.current().is_compound()) {
            checker.bump();

            return checker.call_expression(frame, 4, 0);
        }

        checker.semicolon_closed(frame);
    }

    fn assign(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .assign);
        assert(frame.stage <= 4);

        stage: switch (frame.stage) {
            0 => checker.call_expression(frame, 1, 0),
            1 => {
                if (!checker.result.present) return checker.returns(frame, false, offset_none);

                frame.slots[slot_main] = checker.result.main;

                if (checker.current() == .comma) continue :stage 2;

                if (checker.current().is_assignment()) {
                    checker.bump();

                    return checker.call_expression(frame, 4, 0);
                }

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            2 => {
                if (checker.eat(.comma)) return checker.call_expression(frame, 3, 0);
                if (!checker.expect(.equal)) return;

                checker.call_expression(frame, 4, 0);
            },
            3 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                continue :stage 2;
            },
            4 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn single_assign(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .single_assign);
        assert(frame.stage <= 2);

        switch (frame.stage) {
            0 => checker.call_expression(frame, 1, 0),
            1 => {
                if (!checker.result.present) return checker.returns(frame, false, offset_none);

                frame.slots[slot_main] = checker.result.main;

                if (checker.current().is_assignment()) {
                    checker.bump();

                    return checker.call_expression(frame, 2, 0);
                }

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            2 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn expression(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .expression);
        assert(frame.slots[slot_precedence] <= precedence_max);

        switch (frame.stage) {
            0 => {
                frame.slots[slot_prefix] = offset_none;

                for (0..checker.steps_bound()) |_| {
                    if (!checker.current().is_prefix()) break;

                    if (frame.slots[slot_prefix] == offset_none) {
                        frame.slots[slot_prefix] = checker.here();
                    }

                    checker.bump();
                }

                checker.call(frame, 1, .primary, .none);
            },
            1 => {
                const prefixed = frame.slots[slot_prefix] != offset_none;

                if (!checker.result.present) {
                    if (prefixed) return checker.fail(.prefix_expression_expected);
                    return checker.returns(frame, false, offset_none);
                }

                const main = if (prefixed) frame.slots[slot_prefix] else checker.result.main;

                frame.slots[slot_main] = main;
                frame.slots[slot_banned] = precedence_none;
                frame.stage = 2;
            },
            2 => checker.expression_operator(frame),
            3 => checker.expression_operand(frame),
            else => unreachable,
        }
    }

    fn expression_operator(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .expression);
        assert(frame.stage == 2);

        const tag = checker.current();

        const operator = operator_of(tag) orelse {
            return checker.returns(frame, true, frame.slots[slot_main]);
        };

        if (operator.precedence < frame.slots[slot_precedence]) {
            return checker.returns(frame, true, frame.slots[slot_main]);
        }

        if (operator.precedence == frame.slots[slot_banned]) {
            return checker.fail(.comparison_chained);
        }

        const start = checker.here();

        frame.slots[slot_operator] = start;
        frame.mark = @backingInt(tag);

        checker.bump();

        if (tag == .catch_keyword) {
            if (!checker.payload()) return;
        }

        if (!checker.operator_spaced(tag, start)) {
            return checker.returns(frame, true, frame.slots[slot_main]);
        }

        checker.call_expression(frame, 3, operator.precedence + 1);
    }

    fn operator_spaced(checker: *Checker, tag: Tag, start: u32) bool {
        assert(!checker.exhausted);
        assert(start > 0);

        const width = tag.width().?;

        if (start + width >= checker.source.len) {
            checker.warn(.expression_expected);

            return false;
        }

        const before = checker.byte_at(start - 1);
        const after = checker.byte_at(start + width);

        if (tag == .ampersand) {
            if (after == '&') {
                checker.warn_at(start, .ampersand_ampersand);
                return true;
            }
        }

        if (is_whitespace(before) != is_whitespace(after)) {
            checker.warn_at(start, .operator_whitespace_mismatched);
        }

        return true;
    }

    fn expression_operand(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .expression);
        assert(frame.stage == 3);

        if (!checker.result.present) {
            checker.warn(.expression_expected);

            return checker.returns(frame, true, frame.slots[slot_main]);
        }

        const tag: Tag = @fromBackingInt(@intCast(frame.mark));
        const operator = operator_of(tag).?;
        const start = frame.slots[slot_operator];

        frame.slots[slot_main] = start;

        if (!operator.associative) frame.slots[slot_banned] = operator.precedence;

        frame.stage = 2;
    }

    fn primary(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary);
        assert(frame.stage <= 2);

        switch (frame.stage) {
            0 => checker.primary_open(frame),
            1 => checker.returns(frame, true, frame.slots[slot_main]),
            2 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn primary_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary);
        assert(frame.stage == 0);

        frame.slots[slot_main] = checker.here();

        switch (checker.current()) {
            .asm_keyword => checker.tail(frame, .assembly, .none),
            .if_keyword => checker.tail(frame, .if_expression, .none),
            .break_keyword, .continue_keyword => {
                checker.bump();
                _ = checker.eat_pair(&.{ .first = .colon, .second = .identifier });

                checker.call_expression(frame, 1, 0);
            },
            .comptime_keyword, .nosuspend_keyword, .resume_keyword => {
                checker.bump();
                checker.call_expression(frame, 2, 0);
            },
            .return_keyword => {
                checker.bump();
                checker.call_expression(frame, 1, 0);
            },
            .identifier => checker.primary_identifier(frame),
            .inline_keyword => {
                checker.bump();
                checker.loop_inlined(frame, .none);
            },
            .for_keyword => checker.tail(frame, .for_expression, .none),
            .while_keyword => checker.tail(frame, .while_expression, .none),
            .brace_open => checker.tail(frame, .block, .none),
            else => checker.tail(frame, .curly, .none),
        }
    }

    fn primary_identifier(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary);

        const tag = checker.current();

        assert(tag == .identifier);

        if (checker.peek(1) != .colon) return checker.tail(frame, .curly, .none);

        switch (checker.peek(2)) {
            .inline_keyword => {
                checker.bump();
                checker.bump();
                checker.bump();
                checker.loop_inlined(frame, .none);
            },
            .for_keyword => {
                checker.bump();
                checker.bump();
                checker.tail(frame, .for_expression, .none);
            },
            .while_keyword => {
                checker.bump();
                checker.bump();
                checker.tail(frame, .while_expression, .none);
            },
            else => checker.tail(frame, .curly, .none),
        }
    }

    fn loop_inlined(checker: *Checker, frame: *Frame, flags: Flags) void {
        assert(!checker.exhausted);
        assert(frame.stage == 0);
        assert(!flags.unused);

        switch (checker.current()) {
            .for_keyword => checker.tail(frame, .for_expression, flags),
            .while_keyword => checker.tail(frame, .while_expression, flags),
            else => checker.fail(.inlinable_expected),
        }
    }

    fn if_expression(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .if_expression);
        assert(frame.stage <= 3);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .if_keyword);

                frame.slots[slot_main] = checker.here();

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.condition_closed()) return;

                checker.body_open(frame, 2);
            },
            2 => {
                if (!checker.body_closed(frame)) return;

                if (checker.eat(.else_keyword)) {
                    if (!checker.payload()) return;
                    return checker.body_open(frame, 3);
                }

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            3 => {
                if (!checker.body_closed(frame)) return;

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn body_open(checker: *Checker, frame: *Frame, stage: u8) void {
        assert(!checker.exhausted);
        assert(stage > frame.stage);

        if (frame.flags.typed) return checker.call(frame, stage, .type_expression, .none);

        checker.call_expression(frame, stage, 0);
    }

    fn body_closed(checker: *Checker, frame: *const Frame) bool {
        assert(!checker.exhausted);
        assert(frame.stage > 0);

        if (checker.result.present) return true;

        if (frame.flags.typed) {
            checker.fail(.type_expected);
        } else {
            checker.fail(.expression_expected);
        }

        return false;
    }

    fn for_expression(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .for_expression);
        assert(frame.stage <= 3);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .for_keyword);

                frame.slots[slot_main] = checker.here();

                checker.bump();
                checker.call(frame, 1, .for_prefix, .none);
            },
            1 => checker.body_open(frame, 2),
            2 => {
                if (!checker.body_closed(frame)) return;
                if (checker.eat(.else_keyword)) return checker.body_open(frame, 3);

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            3 => {
                if (!checker.body_closed(frame)) return;

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn while_expression(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .while_expression);
        assert(frame.stage <= 4);

        stage: switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .while_keyword);

                frame.slots[slot_main] = checker.here();

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.condition_closed()) return;
                if (checker.current() == .colon) return checker.call(frame, 2, .continued, .none);

                continue :stage 2;
            },
            2 => checker.body_open(frame, 3),
            3 => {
                if (!checker.body_closed(frame)) return;

                if (checker.eat(.else_keyword)) {
                    if (!checker.payload()) return;
                    return checker.body_open(frame, 4);
                }

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            4 => {
                if (!checker.body_closed(frame)) return;

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn continued(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .continued);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .colon);

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call(frame, 1, .assign, .none);
            },
            1 => {
                if (!checker.result.present) {
                    return checker.fail(.expression_or_assignment_expected);
                }

                if (!checker.expect(.paren_close)) return;

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn block(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .block);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .brace_open);

                frame.slots[slot_main] = checker.here();

                checker.bump();
                frame.stage = 1;
            },
            1 => {
                if (checker.current() == .brace_close) {
                    checker.bump();

                    return checker.returns(frame, true, frame.slots[slot_main]);
                }

                checker.call(frame, 1, .statement, .{ .block_level = true });
            },
            else => unreachable,
        }
    }

    fn for_prefix(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .for_prefix);
        assert(frame.stage <= 4);

        switch (frame.stage) {
            0 => {
                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => checker.for_prefix_input(frame),
            2 => checker.for_prefix_separator(frame),
            3 => {
                if (!checker.eat(.pipe)) {
                    checker.warn(.loop_payload_expected);

                    return checker.returns(frame, true, offset_none);
                }

                frame.stage = 4;
            },
            4 => checker.for_prefix_capture(frame),
            else => unreachable,
        }
    }

    fn for_prefix_input(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .for_prefix);
        assert(frame.stage == 1);

        if (!checker.result.present) return checker.fail(.expression_expected);
        if (checker.eat(.dot_dot)) return checker.call_expression(frame, 2, 0);

        frame.stage = 2;
    }

    fn for_prefix_separator(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .for_prefix);
        assert(frame.stage == 2);

        switch (checker.current()) {
            .comma => checker.bump(),
            .paren_close => {
                checker.bump();
                frame.stage = 3;

                return;
            },
            .colon, .brace_close, .bracket_close => return checker.fail_token(.paren_close),
            else => checker.warn(.comma_after_for_operand_expected),
        }

        if (checker.eat(.paren_close)) {
            frame.stage = 3;

            return;
        }

        checker.call_expression(frame, 1, 0);
    }

    fn for_prefix_capture(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .for_prefix);
        assert(frame.stage == 4);

        _ = checker.eat(.star);

        if (!checker.expect(.identifier)) return;

        switch (checker.current()) {
            .comma => checker.bump(),
            .pipe => {
                checker.bump();

                return checker.returns(frame, true, offset_none);
            },
            else => checker.warn(.comma_after_capture_expected),
        }

        if (checker.eat(.pipe)) checker.returns(frame, true, offset_none);
    }

    fn curly(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .curly);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => checker.call(frame, 1, .type_expression, .none),
            1 => {
                if (!checker.result.present) return checker.returns(frame, false, offset_none);
                if (checker.current() == .brace_open) return checker.tail(frame, .init_list, .none);

                checker.returns(frame, true, checker.result.main);
            },
            else => unreachable,
        }
    }

    fn init_list(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .init_list);
        assert(frame.stage <= 4);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .brace_open);

                frame.slots[slot_main] = checker.here();

                checker.bump();

                if (checker.eat_field()) return checker.call_expression(frame, 1, 0);

                frame.stage = 3;
            },
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                frame.stage = 2;
            },
            2 => checker.init_list_field(frame),
            3 => {
                if (checker.eat(.brace_close)) {
                    return checker.returns(frame, true, frame.slots[slot_main]);
                }

                checker.call_expression(frame, 4, 0);
            },
            4 => checker.init_list_element(frame),
            else => unreachable,
        }
    }

    fn init_list_field(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .init_list);
        assert(frame.stage == 2);

        switch (checker.current()) {
            .comma => checker.bump(),
            .brace_close => {
                checker.bump();

                return checker.returns(frame, true, frame.slots[slot_main]);
            },
            .colon, .paren_close, .bracket_close => return checker.fail_token(.brace_close),
            else => checker.warn(.comma_after_initializer_expected),
        }

        if (checker.eat(.brace_close)) return checker.returns(frame, true, frame.slots[slot_main]);
        if (!checker.eat_field()) return checker.fail(.initializer_expected);

        checker.call_expression(frame, 1, 0);
    }

    fn init_list_element(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .init_list);
        assert(frame.stage == 4);

        if (!checker.result.present) return checker.fail(.expression_expected);

        switch (checker.current()) {
            .comma => {
                checker.bump();
                frame.stage = 3;
            },
            .brace_close => {
                checker.bump();
                checker.returns(frame, true, frame.slots[slot_main]);
            },
            .colon, .paren_close, .bracket_close => checker.fail_token(.brace_close),
            else => {
                checker.warn(.comma_after_initializer_expected);
                frame.stage = 3;
            },
        }
    }

    fn type_expression(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage <= 7);

        switch (frame.stage) {
            0 => checker.type_open(frame),
            1 => checker.type_modifiers(frame),
            2 => checker.type_aligned(frame),
            3 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.colon)) return;

                checker.call_expression(frame, 4, 0);
            },
            4 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;

                frame.stage = 1;
            },
            5 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.bracket_close)) return;

                checker.type_pointer(frame, true);
            },
            6 => checker.type_length(frame),
            7 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.type_closed(frame);
            },
            else => unreachable,
        }
    }

    fn type_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage == 0);

        const start = checker.here();

        switch (checker.current()) {
            .question => {
                checker.outer_set(frame, start);
                checker.bump();
                frame.flags.expect = true;
            },
            .anyframe_keyword => {
                if (checker.peek(1) != .minus_greater) return checker.type_union(frame);

                checker.outer_set(frame, start);
                checker.bump();
                checker.bump();
                frame.flags.expect = true;
            },
            .star => {
                checker.outer_set(frame, start);
                checker.bump();
                checker.type_pointer(frame, false);
            },
            .bracket_open => {
                checker.outer_set(frame, start);
                checker.type_bracket(frame);
            },
            else => checker.type_union(frame),
        }
    }

    fn type_union(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(!checker.exhausted);

        const flags: Flags = .{ .expect = frame.flags.expect };

        checker.tail(frame, .error_union, flags);
    }

    fn type_pointer(checker: *const Checker, frame: *Frame, many: bool) void {
        assert(frame.process == .type_expression);
        assert(!checker.exhausted);

        frame.flags.many = many;
        frame.mark = 0;
        frame.stage = 1;
    }

    fn type_bracket(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);

        const tag = checker.current();

        assert(tag == .bracket_open);

        checker.bump();

        if (checker.current() != .star) return checker.call_expression(frame, 6, 0);

        checker.bump();

        if (checker.current() == .identifier) {
            const identifier = checker.here();
            const next = checker.start_at(checker.position + 1);
            const text = name_of(checker.source[identifier..next]);

            checker.bump();

            if (!std.mem.eql(u8, text, "c")) checker.position -= 1;
        } else if (checker.eat(.colon)) {
            return checker.call_expression(frame, 5, 0);
        } else {}

        if (!checker.expect(.bracket_close)) return;

        checker.type_pointer(frame, true);
    }

    fn type_length(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage == 6);

        if (checker.result.present) frame.mark = mark_array;
        if (checker.eat(.colon)) return checker.call_expression(frame, 7, 0);

        checker.type_closed(frame);
    }

    fn type_closed(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage >= 6);

        if (!checker.expect(.bracket_close)) return;
        if (frame.mark != mark_array) return checker.type_pointer(frame, true);

        if (checker.current().is_pointer_modifier()) {
            return checker.fail(.modifier_on_array_child);
        }

        frame.flags.expect = true;
        frame.mark = 0;
        frame.stage = 0;
    }

    fn type_modifiers(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage == 1);

        const tag = checker.current();
        const bit = tag.modifier_bit_of() orelse return checker.type_child(frame);

        if (frame.mark & bit != 0) {
            if (repeated_of(tag)) |problem| checker.warn(problem);
        }

        frame.mark |= bit;

        switch (tag) {
            .align_keyword => {
                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 2, 0);
            },
            .addrspace_keyword => checker.call(frame, 1, .attribute, .none),
            else => checker.bump(),
        }
    }

    fn type_aligned(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage == 2);

        if (!checker.result.present) return checker.fail(.expression_expected);

        if (checker.current() == .colon) {
            if (frame.flags.many) checker.warn(.bit_range_invalid);

            checker.bump();

            return checker.call_expression(frame, 3, 0);
        }

        if (!checker.expect(.paren_close)) return;

        frame.stage = 1;
    }

    fn type_child(checker: *const Checker, frame: *Frame) void {
        assert(frame.process == .type_expression);
        assert(frame.stage == 1);
        assert(!checker.exhausted);

        frame.flags.expect = true;
        frame.flags.many = false;
        frame.mark = 0;
        frame.stage = 0;
    }

    fn error_union(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .error_union);
        assert(frame.stage <= 2);

        switch (frame.stage) {
            0 => checker.call(frame, 1, .suffix, .none),
            1 => {
                if (!checker.result.present) {
                    if (frame.flags.expect) return checker.fail(.type_expected);
                    return checker.returns(frame, false, offset_none);
                }

                if (checker.current() != .bang) {
                    return checker.returns(frame, true, checker.result.main);
                }

                frame.slots[slot_main] = checker.here();

                checker.bump();
                checker.call(frame, 2, .type_expression, .{ .expect = true });
            },
            2 => checker.returns(frame, true, frame.slots[slot_main]),
            else => unreachable,
        }
    }

    fn suffix(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .suffix);
        assert(frame.stage <= 7);

        switch (frame.stage) {
            0 => checker.call(frame, 1, .primary_type, .none),
            1 => {
                if (!checker.result.present) return checker.returns(frame, false, offset_none);

                frame.slots[slot_main] = checker.result.main;
                frame.stage = 2;
            },
            2 => checker.suffix_operator(frame),
            3 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (checker.eat(.dot_dot)) return checker.call_expression(frame, 4, 0);

                checker.suffix_indexed(frame);
            },
            4 => {
                if (checker.eat(.colon)) return checker.call_expression(frame, 5, 0);

                checker.suffix_indexed(frame);
            },
            5 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.suffix_indexed(frame);
            },
            6 => {
                if (checker.eat(.paren_close)) return checker.suffix_called(frame);

                checker.call_expression(frame, 7, 0);
            },
            7 => checker.suffix_argument(frame),
            else => unreachable,
        }
    }

    fn suffix_operator(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .suffix);
        assert(frame.stage == 2);

        const start = checker.here();

        switch (checker.current()) {
            .bracket_open => {
                frame.slots[slot_open] = start;

                checker.bump();

                return checker.call_expression(frame, 3, 0);
            },
            .dot_asterisk => {
                frame.slots[slot_main] = start;

                checker.bump();

                return;
            },
            .dot => switch (checker.peek(1)) {
                .identifier, .question => {
                    frame.slots[slot_main] = start;

                    checker.bump();
                    checker.bump();

                    return;
                },
                .brace_open => {},
                else => {
                    checker.bump();
                    checker.warn(.suffix_operator_expected);

                    return checker.returns(frame, true, frame.slots[slot_main]);
                },
            },
            else => {},
        }

        if (checker.current() != .paren_open) {
            return checker.returns(frame, true, frame.slots[slot_main]);
        }

        frame.slots[slot_open] = start;

        checker.bump();
        frame.stage = 6;
    }

    fn suffix_indexed(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .suffix);
        assert(frame.stage >= 3);

        if (!checker.expect(.bracket_close)) return;

        frame.slots[slot_main] = frame.slots[slot_open];
        frame.stage = 2;
    }

    fn suffix_called(checker: *const Checker, frame: *Frame) void {
        assert(frame.process == .suffix);
        assert(!checker.exhausted);

        frame.slots[slot_main] = frame.slots[slot_open];
        frame.stage = 2;
    }

    fn suffix_argument(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .suffix);
        assert(frame.stage == 7);

        if (!checker.result.present) return checker.fail(.expression_expected);

        switch (checker.current()) {
            .comma => {
                checker.bump();
                frame.stage = 6;
            },
            .paren_close => {
                checker.bump();
                checker.suffix_called(frame);
            },
            .colon, .brace_close, .bracket_close => checker.fail_token(.paren_close),
            else => {
                checker.warn(.comma_after_argument_expected);
                frame.stage = 6;
            },
        }
    }

    fn primary_type(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary_type);
        assert(frame.stage <= 3);

        switch (frame.stage) {
            0 => checker.primary_type_open(frame),
            1 => checker.returns(frame, true, frame.slots[slot_main]),
            2 => checker.error_set(frame),
            3 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn primary_type_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary_type);
        assert(frame.stage == 0);

        const start = checker.here();

        frame.slots[slot_main] = start;

        switch (checker.current()) {
            .character, .number, .unreachable_keyword, .anyframe_keyword, .text => {
                checker.bump();
                checker.returns(frame, true, start);
            },
            .builtin => checker.tail(frame, .builtin_call, .none),
            .fn_keyword => checker.tail(frame, .function, .none),
            .if_keyword => checker.tail(frame, .if_expression, .{ .typed = true }),
            .switch_keyword => {
                checker.tail(frame, .switch_expression, .none);
                frame.slots[slot_main] = start;
            },
            .extern_keyword, .packed_keyword => {
                checker.bump();
                checker.tail(frame, .container, .none);
            },
            .struct_keyword, .opaque_keyword, .enum_keyword, .union_keyword => {
                checker.tail(frame, .container, .none);
            },
            .comptime_keyword => {
                checker.bump();
                checker.call(frame, 1, .type_expression, .{ .expect = true });
            },
            .text_line => {
                for (0..checker.steps_bound()) |_| {
                    if (!checker.eat(.text_line)) break;
                }

                checker.returns(frame, true, start);
            },
            else => checker.primary_type_other(frame),
        }
    }

    fn primary_type_other(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary_type);
        assert(frame.stage == 0);

        const start = checker.here();

        switch (checker.current()) {
            .identifier => checker.primary_type_identifier(frame),
            .inline_keyword => {
                checker.bump();
                checker.loop_inlined(frame, .{ .typed = true });
            },
            .for_keyword => checker.tail(frame, .for_expression, .{ .typed = true }),
            .while_keyword => checker.tail(frame, .while_expression, .{ .typed = true }),
            .dot => switch (checker.peek(1)) {
                .identifier => {
                    checker.bump();

                    const identifier = checker.here();

                    checker.bump();
                    checker.returns(frame, true, identifier);
                },
                .brace_open => {
                    checker.bump();
                    checker.tail(frame, .init_list, .none);
                },
                else => checker.returns(frame, false, offset_none),
            },
            .error_keyword => checker.error_open(frame),
            .paren_open => {
                checker.bump();
                checker.call_expression(frame, 3, 0);
            },
            else => {
                assert(frame.slots[slot_main] == start);

                checker.returns(frame, false, offset_none);
            },
        }
    }

    fn primary_type_identifier(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary_type);

        const found = checker.current();
        const start = checker.here();

        assert(found == .identifier);

        if (checker.peek(1) != .colon) {
            checker.bump();

            return checker.returns(frame, true, start);
        }

        switch (checker.peek(2)) {
            .inline_keyword => {
                checker.bump();
                checker.bump();
                checker.bump();
                checker.loop_inlined(frame, .{ .typed = true });
            },
            .for_keyword, .while_keyword, .switch_keyword, .brace_open => |tag| {
                checker.bump();
                checker.bump();

                switch (tag) {
                    .for_keyword => checker.tail(frame, .for_expression, .{ .typed = true }),
                    .while_keyword => checker.tail(frame, .while_expression, .{ .typed = true }),
                    .switch_keyword => {
                        checker.tail(frame, .switch_expression, .none);
                        frame.slots[slot_main] = start;
                    },
                    else => checker.tail(frame, .block, .none),
                }
            },
            else => {
                checker.bump();
                checker.returns(frame, true, start);
            },
        }
    }

    fn error_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary_type);

        const tag = checker.current();
        const start = checker.here();

        assert(tag == .error_keyword);

        if (checker.peek(1) == .brace_open) {
            checker.bump();
            checker.bump();
            frame.stage = 2;

            return;
        }

        checker.bump();

        if (!checker.eat(.dot)) return checker.fail_token(.dot);
        if (!checker.eat(.identifier)) return checker.fail_token(.identifier);

        checker.returns(frame, true, start);
    }

    fn error_set(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .primary_type);
        assert(frame.stage == 2);

        if (checker.eat(.brace_close)) return checker.returns(frame, true, frame.slots[slot_main]);

        _ = checker.doc_comments();

        if (!checker.expect(.identifier)) return;

        switch (checker.current()) {
            .comma => checker.bump(),
            .brace_close => {
                checker.bump();
                checker.returns(frame, true, frame.slots[slot_main]);
            },
            .colon, .paren_close, .bracket_close => checker.fail_token(.brace_close),
            else => checker.warn(.comma_after_field_expected),
        }
    }

    fn builtin_call(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .builtin_call);
        assert(frame.stage <= 2);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .builtin);

                frame.slots[slot_main] = checker.here();

                checker.bump();

                if (!checker.eat(.paren_open)) {
                    checker.warn(.parameter_list_expected);

                    return checker.returns(frame, true, frame.slots[slot_main]);
                }

                frame.stage = 1;
            },
            1 => {
                if (checker.eat(.paren_close)) {
                    return checker.returns(frame, true, frame.slots[slot_main]);
                }

                checker.call_expression(frame, 2, 0);
            },
            2 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                switch (checker.current()) {
                    .comma => {
                        checker.bump();
                        frame.stage = 1;
                    },
                    .paren_close => {
                        checker.bump();
                        checker.returns(frame, true, frame.slots[slot_main]);
                    },
                    else => {
                        checker.warn(.comma_after_argument_expected);
                        frame.stage = 1;
                    },
                }
            },
            else => unreachable,
        }
    }

    fn switch_expression(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .switch_expression);
        assert(frame.stage <= 2);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();
                const offset = checker.here();

                assert(tag == .switch_keyword);
                assert(frame.slots[slot_main] <= offset);

                checker.bump();

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;
                if (!checker.expect(.brace_open)) return;

                checker.call(frame, 2, .prongs, .none);
            },
            2 => {
                if (!checker.expect(.brace_close)) return;

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn prongs(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .prongs);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => checker.call(frame, 1, .prong, .none),
            1 => {
                if (!checker.result.present) return checker.returns(frame, true, offset_none);

                switch (checker.current()) {
                    .comma => {
                        checker.bump();
                        frame.stage = 0;
                    },
                    .colon, .paren_close, .brace_close, .bracket_close => {
                        checker.returns(frame, true, offset_none);
                    },
                    else => {
                        checker.warn(.comma_after_switch_prong_expected);
                        frame.stage = 0;
                    },
                }
            },
            else => unreachable,
        }
    }

    fn prong(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .prong);
        assert(frame.stage <= 5);

        stage: switch (frame.stage) {
            0 => {
                if (checker.eat(.inline_keyword)) frame.mark |= mark_inlined;
                if (checker.eat(.else_keyword)) continue :stage 4;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.result.present) continue :stage 3;
                if (checker.eat(.dot_dot_dot)) return checker.call_expression(frame, 2, 0);

                continue :stage 2;
            },
            2 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                frame.slots[slot_count] += 1;

                if (checker.eat(.comma)) return checker.call_expression(frame, 1, 0);

                continue :stage 3;
            },
            3 => {
                if (frame.slots[slot_count] == 0) {
                    if (frame.mark & mark_inlined != 0) checker.position -= 1;

                    return checker.returns(frame, false, offset_none);
                }

                continue :stage 4;
            },
            4 => {
                if (!checker.expect(.arrow)) return;
                if (!checker.index_payload()) return;

                checker.call(frame, 5, .single_assign, .none);
            },
            5 => {
                if (!checker.result.present) {
                    return checker.fail(.expression_or_assignment_expected);
                }

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn assembly(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .assembly);
        assert(frame.stage <= 5);

        switch (frame.stage) {
            0 => {
                const tag = checker.current();

                assert(tag == .asm_keyword);

                frame.slots[slot_main] = checker.here();

                checker.bump();
                _ = checker.eat(.volatile_keyword);

                if (!checker.expect(.paren_open)) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                if (checker.eat(.paren_close)) {
                    return checker.returns(frame, true, frame.slots[slot_main]);
                }

                if (!checker.expect(.colon)) return;

                checker.assembly_item(frame, 2, .asm_output);
            },
            2 => checker.assembly_separator(frame, .asm_output),
            3 => checker.assembly_item(frame, 4, .asm_input),
            4 => checker.assembly_separator(frame, .asm_input),
            5 => {
                if (!checker.result.present) return checker.fail(.expression_expected);

                checker.assembly_closed(frame);
            },
            else => unreachable,
        }
    }

    fn assembly_item(checker: *Checker, frame: *Frame, stage: u8, process: Proc) void {
        assert(frame.process == .assembly);
        assert(stage == 2 or stage == 4);

        if (checker.current() == .bracket_open) return checker.call(frame, stage, process, .none);

        checker.assembly_section(frame, process);
    }

    fn assembly_separator(checker: *Checker, frame: *Frame, process: Proc) void {
        assert(frame.process == .assembly);
        assert(checker.result.present);

        switch (checker.current()) {
            .comma => {
                checker.bump();
                checker.assembly_item(frame, frame.stage, process);
            },
            .colon, .paren_close, .brace_close, .bracket_close => {
                checker.assembly_section(frame, process);
            },
            else => {
                checker.warn_token(.comma);
                checker.assembly_item(frame, frame.stage, process);
            },
        }
    }

    fn assembly_section(checker: *Checker, frame: *Frame, process: Proc) void {
        assert(frame.process == .assembly);
        assert(process == .asm_output or process == .asm_input);

        if (process == .asm_output) {
            if (checker.eat(.colon)) {
                frame.stage = 3;

                return;
            }

            return checker.assembly_closed(frame);
        }

        if (checker.eat(.colon)) return checker.call_expression(frame, 5, 0);

        checker.assembly_closed(frame);
    }

    fn assembly_closed(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .assembly);
        assert(!checker.exhausted);

        if (!checker.expect(.paren_close)) return;

        checker.returns(frame, true, frame.slots[slot_main]);
    }

    fn asm_output(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .asm_output);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                if (!checker.asm_item_open()) return;

                if (checker.eat(.minus_greater)) {
                    return checker.call(frame, 1, .type_expression, .{ .expect = true });
                }

                if (!checker.expect(.identifier)) return;

                frame.stage = 1;
            },
            1 => {
                if (!checker.expect(.paren_close)) return;

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn asm_input(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .asm_input);
        assert(frame.stage <= 1);

        switch (frame.stage) {
            0 => {
                if (!checker.asm_item_open()) return;

                checker.call_expression(frame, 1, 0);
            },
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;

                checker.returns(frame, true, offset_none);
            },
            else => unreachable,
        }
    }

    fn asm_item_open(checker: *Checker) bool {
        assert(!checker.exhausted);

        const tag = checker.current();

        assert(tag == .bracket_open);

        checker.bump();

        if (!checker.expect(.identifier)) return false;
        if (!checker.expect(.bracket_close)) return false;
        if (!checker.expect(.text)) return false;
        return checker.expect(.paren_open);
    }

    fn container(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .container);
        assert(frame.stage <= 4);

        stage: switch (frame.stage) {
            0 => checker.container_open(frame),
            1 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;

                continue :stage 3;
            },
            2 => {
                if (!checker.result.present) return checker.fail(.expression_expected);
                if (!checker.expect(.paren_close)) return;
                if (!checker.expect(.paren_close)) return;

                continue :stage 3;
            },
            3 => {
                if (!checker.expect(.brace_open)) return;

                checker.call(frame, 4, .members, .none);
            },
            4 => {
                if (!checker.expect(.brace_close)) return;

                checker.returns(frame, true, frame.slots[slot_main]);
            },
            else => unreachable,
        }
    }

    fn container_open(checker: *Checker, frame: *Frame) void {
        assert(frame.process == .container);
        assert(frame.stage == 0);

        const tag = checker.current();

        frame.slots[slot_main] = checker.here();

        switch (tag) {
            .opaque_keyword => {
                checker.bump();

                frame.stage = 3;
            },
            .struct_keyword, .enum_keyword => {
                checker.bump();

                if (checker.eat(.paren_open)) return checker.call_expression(frame, 1, 0);

                frame.stage = 3;
            },
            .union_keyword => {
                checker.bump();

                if (!checker.eat(.paren_open)) {
                    frame.stage = 3;

                    return;
                }

                if (!checker.eat(.enum_keyword)) return checker.call_expression(frame, 1, 0);
                if (checker.eat(.paren_open)) return checker.call_expression(frame, 2, 0);
                if (!checker.expect(.paren_close)) return;

                frame.stage = 3;
            },
            else => checker.fail(.container_expected),
        }
    }

    fn payload(checker: *Checker) bool {
        assert(!checker.exhausted);
        assert(checker.frame_count > 0);

        if (!checker.eat(.pipe)) return true;
        if (!checker.expect(.identifier)) return false;
        return checker.expect(.pipe);
    }

    fn pointer_payload(checker: *Checker) bool {
        assert(!checker.exhausted);
        assert(checker.frame_count > 0);

        if (!checker.eat(.pipe)) return true;

        _ = checker.eat(.star);

        if (!checker.expect(.identifier)) return false;
        return checker.expect(.pipe);
    }

    fn index_payload(checker: *Checker) bool {
        assert(!checker.exhausted);
        assert(checker.frame_count > 0);

        if (!checker.eat(.pipe)) return true;

        _ = checker.eat(.star);

        if (!checker.expect(.identifier)) return false;

        if (checker.eat(.comma)) {
            if (!checker.expect(.identifier)) return false;
        }

        return checker.expect(.pipe);
    }

    fn doc_comments(checker: *Checker) ?u32 {
        assert(!checker.exhausted);
        assert(checker.frame_count > 0);

        if (checker.current() != .doc_comment) return null;

        var first = checker.here();
        const prior_position = checker.position;

        checker.bump();

        if (prior_position > 0) {
            const prior = checker.start_at(prior_position - 1);

            if (std.mem.findScalar(u8, checker.source[prior..first], '\n') == null) {
                checker.warn_at(first, .doc_comment_on_same_line);

                if (checker.current() != .doc_comment) return null;

                first = checker.here();

                checker.bump();
            }
        }

        for (0..checker.steps_bound()) |_| {
            if (!checker.eat(.doc_comment)) break;
        }

        return first;
    }

    fn eat_field(checker: *Checker) bool {
        assert(!checker.exhausted);

        if (checker.current() != .dot) return false;
        if (checker.peek(1) != .identifier) return false;
        if (checker.peek(2) != .equal) return false;

        checker.bump();
        checker.bump();
        checker.bump();

        return true;
    }

    fn eat_pair(checker: *Checker, pair: *const struct { first: Tag, second: Tag }) bool {
        assert(pair.first != pair.second);

        if (checker.current() != pair.first) return false;
        if (checker.peek(1) != pair.second) return false;

        checker.bump();
        checker.bump();

        return true;
    }

    fn eat(checker: *Checker, tag: Tag) bool {
        assert(checker.position < std.math.maxInt(u32));

        if (checker.current() != tag) return false;

        checker.bump();

        return true;
    }

    fn expect(checker: *Checker, tag: Tag) bool {
        assert(!checker.exhausted);

        if (checker.eat(tag)) return true;

        checker.fail_token(tag);

        return false;
    }

    fn bump(checker: *Checker) void {
        assert(checker.position < std.math.maxInt(u32));
        assert(checker.position <= checker.produced);

        const tag = checker.current();

        assert(tag != .eof);

        checker.position += 1;
    }

    fn current(checker: *Checker) Tag {
        return checker.peek(0);
    }

    fn peek(checker: *Checker, ahead: u32) Tag {
        assert(ahead < lookahead_max);

        return checker.lexeme_at(checker.position + ahead).tag;
    }

    fn here(checker: *Checker) u32 {
        return checker.start_at(checker.position);
    }

    fn here_reported(checker: *Checker, retreating: bool) u32 {
        const offset = checker.here();

        if (!retreating) return offset;
        if (checker.position == 0) return offset;

        const start = checker.start_at(checker.position - 1);

        assert(start < offset);

        if (std.mem.findScalar(u8, checker.source[start..offset], '\n') == null) return offset;

        var tokenizer: Tokenizer = .{ .index = start, .source = checker.source };
        _ = tokenizer.next();

        assert(tokenizer.index > start);
        assert(tokenizer.index <= offset);

        return tokenizer.index;
    }

    fn start_at(checker: *Checker, index: u32) u32 {
        assert(index < std.math.maxInt(u32));

        return checker.lexeme_at(index).start;
    }

    fn lexeme_at(checker: *Checker, index: u32) Lexeme {
        assert(index + ring_size > checker.produced);
        assert(index < checker.position + lookahead_max);

        for (0..ring_size) |_| {
            if (checker.produced > index) break;

            checker.ring[checker.produced % ring_size] = checker.tokenizer.next();
            checker.produced += 1;
        }

        assert(checker.produced > index);

        return checker.ring[index % ring_size];
    }

    fn byte_at(checker: *const Checker, offset: u32) u8 {
        assert(offset < std.math.maxInt(u32));

        if (offset >= checker.source.len) return 0;

        assert(offset < checker.source.len);

        return checker.source[offset];
    }

    fn steps_bound(checker: *const Checker) u32 {
        assert(checker.source.len < std.math.maxInt(u32));

        return @as(u32, @intCast(checker.source.len)) + step_padding;
    }

    fn call(checker: *Checker, frame: *Frame, stage: u8, process: Proc, flags: Flags) void {
        assert(frame == &checker.frames[checker.frame_count - 1]);
        assert(process != .root);
        assert(process != .root_zon);
        assert(!flags.unused);

        frame.stage = stage;

        if (checker.frame_count == frame_count_max) {
            checker.exhausted = true;

            return;
        }

        checker.frames[checker.frame_count] = .of(process, flags);
        checker.frame_count += 1;
    }

    fn call_expression(checker: *Checker, frame: *Frame, stage: u8, precedence: u32) void {
        assert(precedence <= precedence_max);
        assert(frame == &checker.frames[checker.frame_count - 1]);
        assert(stage > 0);

        checker.call(frame, stage, .expression, .none);

        if (checker.exhausted) return;

        checker.frames[checker.frame_count - 1].slots[slot_precedence] = precedence;
    }

    fn tail(checker: *const Checker, frame: *Frame, process: Proc, flags: Flags) void {
        assert(frame == &checker.frames[checker.frame_count - 1]);
        assert(process != .root);
        assert(process != .root_zon);
        assert(!flags.unused);

        const outer = frame.outer;

        frame.* = .of(process, flags);
        frame.outer = outer;
    }

    fn outer_set(checker: *const Checker, frame: *Frame, start_offset: u32) void {
        assert(frame == &checker.frames[checker.frame_count - 1]);
        assert(start_offset != offset_none);

        if (frame.outer == offset_none) frame.outer = start_offset;
    }

    fn returns(checker: *Checker, frame: *const Frame, present: bool, main: u32) void {
        assert(checker.frame_count > 0);
        assert(frame == &checker.frames[checker.frame_count - 1]);
        if (main != offset_none) assert(main <= checker.source.len);

        const outer = present and frame.outer != offset_none;

        checker.result = .{ .main = if (outer) frame.outer else main, .present = present };
        checker.frame_count -= 1;
    }

    fn warn(checker: *Checker, problem: ErrorTag) void {
        assert(problem != .none);
        assert(problem != .token_expected);

        checker.record(.{
            .expected = problem_expected(problem),
            .found = checker.here(),
            .kind = problem_kind(problem),
            .offset = checker.here_reported(problem_retreats(problem)),
            .tag = problem,
        });
    }

    fn warn_token(checker: *Checker, tag: Tag) void {
        const found = checker.current();

        assert(found != tag);

        checker.record(.{
            .expected = kind_of(tag),
            .found = checker.here(),
            .kind = .unexpected_token,
            .offset = checker.here_reported(true),
            .tag = .token_expected,
        });
    }

    fn warn_at(checker: *Checker, offset: u32, problem: ErrorTag) void {
        assert(offset <= checker.source.len);
        assert(!problem_retreats(problem));

        checker.record(.{
            .expected = problem_expected(problem),
            .found = offset,
            .kind = problem_kind(problem),
            .offset = offset,
            .tag = problem,
        });
    }

    fn warn_at_expected(checker: *Checker, offset: u32, problem: ErrorTag, expected: Kind) void {
        assert(offset <= checker.source.len);
        assert(!problem_retreats(problem));
        assert(expected.is_token());

        checker.record(.{
            .expected = expected,
            .found = offset,
            .kind = problem_kind(problem),
            .offset = offset,
            .tag = problem,
        });
    }

    fn note_at(checker: *Checker, offset: u32, tag: ErrorTag) void {
        assert(offset <= checker.source.len);
        assert(tag != .none);

        checker.record(.{
            .expected = null,
            .found = offset,
            .is_note = true,
            .kind = .unexpected_token,
            .offset = offset,
            .tag = tag,
        });
    }

    fn note_at_expected(checker: *Checker, offset: u32, tag: ErrorTag, expected: Kind) void {
        assert(offset <= checker.source.len);
        assert(tag != .none);
        assert(expected.is_token());

        checker.record(.{
            .expected = expected,
            .found = offset,
            .is_note = true,
            .kind = .unexpected_token,
            .offset = offset,
            .tag = tag,
        });
    }

    fn fail(checker: *Checker, problem: ErrorTag) void {
        checker.warn(problem);
        checker.unwind();
    }

    fn fail_token(checker: *Checker, tag: Tag) void {
        checker.warn_token(tag);
        checker.unwind();
    }

    fn fail_at(checker: *Checker, offset: u32, problem: ErrorTag) void {
        assert(offset <= checker.source.len);
        assert(!problem_retreats(problem));

        checker.warn_at(offset, problem);
        checker.unwind();
    }

    fn fail_with(checker: *Checker, failure: Failure) void {
        assert(failure.offset <= failure.found);
        assert(failure.found <= checker.source.len);

        checker.record(failure);
        checker.unwind();
    }

    fn record(checker: *Checker, failure: Failure) void {
        assert(failure.offset <= failure.found);
        assert(failure.found <= checker.source.len);
        assert(checker.pending_count < pending_count_max);

        const slot = (checker.pending_head + checker.pending_count) % pending_count_max;

        checker.pending[slot] = failure;
        checker.pending_count += 1;
    }

    fn unwind(checker: *Checker) void {
        assert(checker.frame_count > 0);
        assert(checker.pending_count > 0);

        for (0..frame_count_max) |_| {
            if (checker.frame_count == 0) return;

            const frame = &checker.frames[checker.frame_count - 1];

            switch (frame.process) {
                .root, .root_zon => {
                    checker.frame_count = 0;

                    return;
                },
                .members => {
                    if (checker.members_recover(frame)) return;
                },
                .block => {
                    if (checker.block_recover(frame)) return;
                },
                else => {},
            }

            checker.frame_count -= 1;
        }

        unreachable;
    }

    fn members_recover(checker: *Checker, frame: *Frame) bool {
        assert(frame.process == .members);
        assert(frame == &checker.frames[checker.frame_count - 1]);

        switch (frame.stage) {
            2, 3, 4 => {
                checker.find_next_member();
                frame.stage = 1;

                return true;
            },
            5 => {
                frame.stage = 6;

                return true;
            },
            else => return false,
        }
    }

    fn block_recover(checker: *Checker, frame: *Frame) bool {
        assert(frame.process == .block);
        assert(frame == &checker.frames[checker.frame_count - 1]);

        if (frame.stage != 1) return false;

        checker.find_next_statement();

        return checker.current() != .eof;
    }

    fn find_next_member(checker: *Checker) void {
        assert(checker.frame_count > 0);
        assert(!checker.exhausted);

        var level: u32 = 0;

        for (0..checker.steps_bound()) |_| {
            switch (checker.current()) {
                .test_keyword,
                .comptime_keyword,
                .pub_keyword,
                .export_keyword,
                .extern_keyword,
                .inline_keyword,
                .noinline_keyword,
                .threadlocal_keyword,
                .const_keyword,
                .var_keyword,
                .fn_keyword,
                => if (level == 0) return,
                .identifier => if (level == 0) {
                    if (checker.peek(1) == .comma) return;
                },
                .comma, .semicolon => {
                    checker.bump();

                    if (level == 0) return;

                    continue;
                },
                .paren_open, .bracket_open, .brace_open => level += 1,
                .paren_close, .bracket_close => if (level > 0) {
                    level -= 1;
                },
                .brace_close => {
                    if (level == 0) return;

                    level -= 1;
                },
                .eof => return,
                else => {},
            }

            checker.bump();
        }

        unreachable;
    }

    fn find_next_statement(checker: *Checker) void {
        assert(checker.frame_count > 0);
        assert(!checker.exhausted);

        var level: u32 = 0;

        for (0..checker.steps_bound()) |_| {
            switch (checker.current()) {
                .brace_open => level += 1,
                .brace_close => {
                    if (level == 0) return;

                    level -= 1;
                },
                .semicolon => {
                    checker.bump();

                    if (level == 0) return;

                    continue;
                },
                .eof => return,
                else => {},
            }

            checker.bump();
        }

        unreachable;
    }
};

const Proc = enum(u8) {
    asm_input,
    asm_output,
    assembly,
    assign,
    attribute,
    block,
    block_statement,
    builtin_call,
    c_style_container,
    container,
    container_field,
    continued,
    curly,
    declaration,
    error_union,
    expression,
    for_expression,
    for_prefix,
    for_statement,
    function,
    global,
    if_expression,
    if_statement,
    init_list,
    labeled,
    loop_statement,
    members,
    parameters,
    primary,
    primary_type,
    prong,
    prongs,
    root,
    root_zon,
    single_assign,
    statement,
    suffix,
    switch_expression,
    test_declaration,
    type_expression,
    variable,
    variable_statement,
    while_expression,
    while_statement,
};

const Flags = packed struct(u7) {
    block_level: bool = false,
    else_required: bool = false,
    expect: bool = false,
    many: bool = false,
    semicolon_seen: bool = false,
    typed: bool = false,
    unused: bool = false,

    const none: Flags = .{
        .block_level = false,
        .else_required = false,
        .expect = false,
        .many = false,
        .semicolon_seen = false,
        .typed = false,
        .unused = false,
    };
};

const Frame = struct {
    flags: Flags,
    mark: u8,
    outer: u32,
    process: Proc,
    slots: [slot_count_max]u32,
    stage: u8,

    fn of(process: Proc, flags: Flags) Frame {
        assert(!flags.unused);

        return .{
            .flags = flags,
            .mark = 0,
            .outer = offset_none,
            .process = process,
            .slots = @splat(0),
            .stage = 0,
        };
    }
};

const Result = struct {
    main: u32,
    present: bool,

    const absent: Result = .{ .main = offset_none, .present = false };
};

const Operator = struct {
    associative: bool,
    precedence: u32,
};

const field_state_none: u32 = 0;
const field_state_seen: u32 = 1;
const field_state_end: u32 = 2;
const field_state_error: u32 = 3;
const frame_count_max: u32 = frame_depth_max * frame_count_per_depth;
const frame_count_per_depth: u32 = 8;
const lookahead_max: u32 = 4;
const mark_array: u8 = 1 << 0;
const mark_attributed: u8 = 1 << 1;
const mark_declared: u8 = 1 << 2;
const mark_extern: u8 = 1 << 3;
const mark_field_identifier: u8 = 1 << 7;
const mark_function: u8 = 1 << 4;
const mark_inlined: u8 = 1 << 5;
const mark_variable_or_function: u8 = 1 << 6;
const offset_none: u32 = std.math.maxInt(u32);
const pending_count_max: u32 = 8;
const precedence_max: u32 = 71;
const precedence_none: u32 = 255;
const ring_size: u32 = 16;
const slot_count_max: u32 = 4;
const slot_after: u32 = 1;
const slot_after_found: u32 = 3;
const slot_banned: u32 = 2;
const slot_count: u32 = 1;
const slot_end: u32 = 1;
const slot_first: u32 = 1;
const slot_label: u32 = 2;
const slot_last_field: u32 = 3;
const slot_main: u32 = 0;
const slot_open: u32 = 1;
const slot_operator: u32 = 3;
const slot_precedence: u32 = 1;
const slot_prefix: u32 = 3;
const slot_state: u32 = 2;
const step_count_per_byte: u64 = 64;
const step_padding: u32 = 16;
const varargs_none: u32 = 0;
const varargs_seen: u32 = 1;
const varargs_error: u32 = 2;
const whitespace = " \t\n\r\x0b\x0c";

const kinds = kinds: {
    const names = @typeInfo(Tag).@"enum".field_names;
    var table: [names.len]?Kind = undefined;

    for (names, 0..) |name, index| {
        table[index] = if (@hasField(Kind, name)) @field(Kind, name) else null;
    }

    break :kinds table;
};

comptime {
    assert(lookahead_max < ring_size);
    assert(pending_count_max >= 4);
    assert(precedence_max < precedence_none);
    assert(slot_after != slot_after_found);
    assert(slot_label != slot_after_found);
    assert(slot_after_found < slot_count_max);
    assert(slot_last_field != slot_main);
    assert(slot_last_field != slot_end);
    assert(slot_last_field != slot_state);
    assert(slot_last_field < slot_count_max);
    assert(slot_main != slot_precedence);
    assert(slot_operator != slot_precedence);
}

fn problem_kind(problem: ErrorTag) Diagnostic.Kind {
    assert(problem != .none);

    return switch (problem) {
        .block_or_expression_expected,
        .expression_expected,
        .expression_or_assignment_expected,
        .expression_or_variable_expected,
        .prefix_expression_expected,
        .statement_expected,
        => .expected_expression,
        .return_type_expected, .type_expected => .expected_type,
        else => .unexpected_token,
    };
}

fn problem_retreats(problem: ErrorTag) bool {
    assert(problem != .none);

    return switch (problem) {
        .block_expected,
        .block_or_assignment_expected,
        .block_or_expression_expected,
        .comma_after_argument_expected,
        .comma_after_capture_expected,
        .comma_after_field_expected,
        .comma_after_for_operand_expected,
        .comma_after_initializer_expected,
        .comma_after_parameter_expected,
        .comma_after_switch_prong_expected,
        .container_expected,
        .expression_expected,
        .expression_or_assignment_expected,
        .function_expected,
        .inlinable_expected,
        .labelable_expected,
        .loop_payload_expected,
        .parameter_list_expected,
        .prefix_expression_expected,
        .public_item_expected,
        .return_type_expected,
        .semicolon_after_declaration_expected,
        .semicolon_after_statement_expected,
        .semicolon_or_brace_expected,
        .semicolon_or_else_expected,
        .suffix_operator_expected,
        .type_expected,
        .variable_expected,
        .variable_or_function_expected,
        => true,
        else => false,
    };
}

fn problem_expected(problem: ErrorTag) ?Kind {
    assert(problem != .none);

    return switch (problem) {
        .comma_after_argument_expected,
        .comma_after_capture_expected,
        .comma_after_field_expected,
        .comma_after_for_operand_expected,
        .comma_after_initializer_expected,
        .comma_after_parameter_expected,
        .comma_after_switch_prong_expected,
        => .comma,
        .semicolon_after_declaration_expected,
        .semicolon_after_statement_expected,
        => .semicolon,
        .block_expected => .brace_open,
        .loop_payload_expected => .pipe,
        .parameter_list_expected => .paren_open,
        else => null,
    };
}

fn kind_of(tag: Tag) ?Kind {
    if (tag == .eof) return null;

    const held = kinds[@backingInt(tag)];

    if (held) |kind| assert(kind.is_token());

    return held;
}

fn operator_of(tag: Tag) ?Operator {
    if (tag == .eof) return null;

    const precedence: u32, const associative: bool = switch (tag) {
        .or_keyword => .{ 10, true },
        .and_keyword => .{ 20, true },
        .equal_equal, .bang_equal, .less, .greater, .less_equal, .greater_equal => .{ 30, false },
        .ampersand, .caret, .pipe, .orelse_keyword, .catch_keyword => .{ 40, true },
        .less_less, .less_less_pipe, .greater_greater => .{ 50, true },
        .plus, .minus, .plus_plus, .plus_percent, .minus_percent, .plus_pipe, .minus_pipe => .{
            60,
            true,
        },
        .pipe_pipe, .star, .slash, .percent, .star_percent, .star_pipe => .{ 70, true },
        else => return null,
    };

    assert(precedence > 0);
    assert(precedence < precedence_max);

    return .{ .associative = associative, .precedence = precedence };
}

fn repeated_of(tag: Tag) ?ErrorTag {
    assert(tag.is_pointer_modifier());

    return switch (tag) {
        .align_keyword => .qualifier_align_repeated,
        .const_keyword, .volatile_keyword, .allowzero_keyword => null,
        .addrspace_keyword => .qualifier_addrspace_repeated,
        else => unreachable,
    };
}

fn name_of(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    for (text, 0..) |byte, index| {
        const named = std.ascii.isAlphanumeric(byte) or byte == '_';

        if (!named) return text[0..index];
    }

    return text;
}

fn is_whitespace(byte: u8) bool {
    if (byte > ' ') return false;

    return std.mem.findScalar(u8, whitespace, byte) != null;
}

fn expect_accepted(source: []const u8) !void {
    assert(source.len > 0);

    try expect_accepted_in(.zig, source);
}

fn expect_accepted_in(mode: Mode, source: []const u8) !void {
    assert(source.len > 0);

    try expect_checked(&.{ .mode = mode, .offset = null, .source = source });
}

fn expect_checked(case: *const struct { mode: Mode, offset: ?u32, source: []const u8 }) !void {
    assert(case.source.len <= std.math.maxInt(u32));
    if (case.offset) |held| assert(held <= case.source.len);

    const gpa = std.testing.allocator;
    const checker = try gpa.create(Checker);
    defer gpa.destroy(checker);

    const failure = checker.check(case.source, case.mode);
    const held: ?u32 = if (failure) |found| found.offset else null;

    try std.testing.expectEqual(case.offset, held);
}

fn expect_failure(source: []const u8, offset: u32) !void {
    assert(offset <= source.len);

    try expect_failure_in(.zig, source, offset);
}

fn expect_failure_in(mode: Mode, source: []const u8, offset: u32) !void {
    assert(offset <= source.len);

    try expect_checked(&.{ .mode = mode, .offset = offset, .source = source });
}

test "a missing terminator fails where std.zig.Ast fails" {
    try expect_failure("const x = 1", 11);
    try expect_failure("fn f() void {\n    x();\n", 23);
    try expect_failure("const S = struct { a: u32 b: u32 };", 26);
    try expect_failure("const x = (a b);", 13);
    try expect_failure("const s = \"open\n;", 10);
}

test "a zon source fails where std.zig.Ast fails in its zon mode" {
    try expect_accepted_in(.zon, ".{ .a = .{ .b = 1 }, .c = \"d\" }\n");
    try expect_accepted_in(.zon, "if (a) b else c");
    try expect_failure_in(.zon, "", 0);
    try expect_failure_in(.zon, "// c\n", 5);
    try expect_failure_in(.zon, "//! a\n.{}", 0);
    try expect_failure_in(.zon, "const a = 1;", 0);
    try expect_failure_in(.zon, "1 +", 3);
    try expect_failure_in(.zon, ".{};", 3);
    try expect_failure_in(.zon, ".{} .{}", 4);
    try expect_failure_in(.zon, ".{}\n/// a\n", 3);
    try expect_failure_in(.zon, ".{ .a = 1, } }", 13);
    try expect_failure_in(.zon, ".{ .a = 1 .b = 2 }", 13);
    try expect_failure_in(.zon, "x: u8,", 1);
}

test "a pointer type fails where std.zig.Ast fails" {
    try expect_accepted("const A = *align(4:0:4) u8;");
    try expect_failure("const A = []align(4:0:4) u8;", 19);
    try expect_accepted("const A = *const const u8;");
    try expect_failure("const A = [*x]u8;", 12);
    try expect_failure("const A = [4]const u8;", 13);
    try expect_accepted("const x = a.**b;");
}

test "a c pointer reads its name without the comment or space after it" {
    try expect_accepted("const A = [*c // c\n]u8;");
    try expect_accepted("const A = [*c\n]u8;");
    try expect_failure("const A = [*x // c\n]u8;", 12);
    try expect_failure("const A = [*@\"c\"]u8;", 12);
}

test "a repeated const, volatile or allowzero parses and a repeated align or addrspace fails" {
    try expect_accepted("const a: []const const u8 = \"\";\n");
    try expect_accepted("const a: *volatile volatile u8 = undefined;\n");
    try expect_accepted("const a: *allowzero allowzero u8 = undefined;\n");
    try expect_accepted("const A = [*]volatile const volatile u8;\n");
    try expect_failure("const a: []const const u8 = \"\";\nconst b = ;\n", 42);
    try expect_failure("const A = *align(1) align(1) u8;\n", 20);
    try expect_failure("const A = *addrspace(.generic) addrspace(.generic) u8;\n", 31);
}

test "an operator, an attribute and a doc comment fail in the order zig reports them" {
    try expect_failure("const x = a == b == c;", 17);
    try expect_failure("const x = a +b;", 12);
    try expect_failure("fn f() callconv(.c) align(4) void {}", 20);
    try expect_failure("test \"x\" {\n    /// doc\n    x();\n}\n", 15);
    try expect_failure("pub CharacterSet = 1;", 4);
}

test "a bare return takes an operator and a labeled block takes a suffix" {
    try expect_accepted("fn f() u8 {\n return + 1;\n}\n");
    try expect_accepted("const x = blk: {\n break :blk 1;\n}.y;\n");
}

test "two stars are two tokens and a dereference takes no third star" {
    try expect_failure("const x = [_]u8{1} ** 3;\n", 19);
    try expect_accepted("const a = 1;\nconst b = u8;\nconst x = a**b;\n");
    try expect_accepted("const x = **u8;\n");
    try expect_accepted("test { const a = [_]u8{1}; const b = a.**a; _ = b; }\n");
}

test "an errdefer takes no capture" {
    try expect_failure("fn f() void {\n    errdefer |e| a(e);\n}\n", 27);
    try expect_accepted("fn f() void {\n errdefer g();\n}\nfn g() void {}\n");
}

test "an expected token on a later line fails at the end of the token before it" {
    try expect_failure("pub\n", 3);
    try expect_failure("fn f() void {\n    const a = 1\n}\n", 29);
    try expect_failure("const x =\n    \\\\a\tb\n;\n", 9);
    try expect_failure("const x = 1;\n//! late\n", 12);
    try expect_failure("const x = f(a\n    b);\n", 13);
    try expect_failure("const x = .{ a\n    b };\n", 14);
    try expect_failure("fn f(a: u8\n    b: u8) void {}\n", 10);
    try expect_failure("const x = 1\n", 11);
    try expect_failure("test {\n    if (a) b\n}\n", 19);
    try expect_failure("test {\n    a +\n}\n", 14);
    try expect_failure("const x = switch (a) {\n    1 => b\n    2 => c\n};\n", 33);
    try expect_failure("test {\n    for (a) |b|\n}\n", 22);
    try expect_failure("const S = struct {\n    a: u8\n    b: u8,\n};\n", 28);
}

test "an operator, a vararg, a field and a bit range fail where zig first warns" {
    try expect_failure("const x = a -;\n", 12);
    try expect_failure("const x = a &&;\n", 12);
    try expect_failure("fn f(..., a&: u8) void {}\n", 10);
    try expect_failure("a: u8,\nconst b = 1;\nc: ,\n", 7);
    try expect_failure("const x = []align(4:) u8;\n", 19);
    try expect_failure("const x = a +", 13);
    try expect_failure("const x = a +\n", 13);
    try expect_failure("const x = a catch |e|", 21);
    try expect_failure("const A = [*]align(4:0:4) u8;\n", 20);
    try expect_failure("const A = [:0]align(4:0:4) u8;\n", 21);
}

test "a for loop whose captures do not match its inputs parses" {
    try expect_failure("const a = [_]u8{1};\ntest {\n    for (a, 0..) |v| {}\n}\nconst = 1;\n", 59);
    try expect_failure("test {\n    for (a) |i, v| {}\n}\nconst = 1;\n", 37);
    try expect_failure("fn f() void { for (a) |i, v| {} }\nextern fn g() void {}\n", 34);
    try expect_failure("fn f() void { for (a) |x, y z| {} }\n", 28);
    try expect_accepted("fn f(a: []u8, b: []u8, c: []u8) void { for (a, b, c) |x| { _ = x; } }\n");
    try expect_accepted("fn f(a: []u8) void { for (a) |x, y, z| { _ = x; _ = y; _ = z; } }\n");
    try expect_accepted("fn f(a: []u8) void { for (a) |x, y, | { _ = x; _ = y; } }\n");
}

const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const action = @import("action.zig");
const fault_module = @import("fault.zig");
const grammar = @import("grammar.zig");
const identifier = @import("../identifier.zig");
const field = @import("field.zig");
const literal = @import("literal.zig");
const parse_literals = @import("../parse_literals.zig");
const raise = @import("raise.zig");
const token_module = @import("token.zig");
const tokenizer_module = @import("tokenizer.zig");
const utf8 = @import("utf8.zig");
const value_module = @import("value.zig");
const Composite = value_module.Composite;
const Composites = value_module.Composites;
const Fault = fault_module.Fault;
const ItemKind = grammar.ItemKind;
const SoftKeyword = grammar.SoftKeyword;
const Token = token_module.Token;
const TokenKind = token_module.TokenKind;
const Tokenizer = tokenizer_module.Tokenizer;
const Value = value_module.Value;
const Window = tokenizer_module.Window;

pub const Machine = struct {
    actives: [grammar.rule_count]u32,
    composites: Composites,
    context_count: u32,
    contexts: [contexts_max]Context,
    counts_characters: bool,
    fault: ?Fault,
    frame_count: u32,
    frames: [frames_max]Frame,
    generation: u32,
    has_bom: bool,
    has_encoding: bool,
    is_barry: bool,
    is_returning: bool,
    memo_ends: [memo_max]u32,
    memo_keys: [memo_max]MemoKey,
    memo_values: [memo_max]Value,
    outcome: ?Outcome,
    registers: [registers_max]Value,
    returned: Value,
    source: []const u8,
    tokens: [tokens_max]Token,
    version: PythonVersion,

    pub fn barry_set(machine: *Machine) void {
        assert(machine.version.at_least(.py312));

        machine.context().tokenizer.is_barry = true;
        machine.is_barry = true;
    }

    pub fn check(machine: *Machine, request: *const Request) Outcome {
        assert(request.version.at_least(.py39));
        assert(request.start <= request.source.len);

        machine.reset(request);

        const is_marked = request.start == 0 and machine.has_bom;
        const start = if (is_marked) @as(u32, fault_module.bom.len) else request.start;

        machine.context_open(&.{
            .column_base = 0,
            .is_field = false,
            .line = request.line - 1,
            .line_base = 0,
            .line_first = 0,
            .rule = grammar.rule_file,
            .window = .{ .end = @intCast(request.source.len), .start = start },
        });

        for (0..steps_max) |_| {
            if (machine.outcome) |outcome| return outcome;

            machine.step();
        }

        return .exhausted;
    }

    pub fn context(m: *Machine) *Context {
        assert(m.context_count > 0);

        return &m.contexts[m.context_count - 1];
    }

    pub fn context_open(m: *Machine, options: *const ContextOptions) void {
        if (m.context_count == contexts_max) return m.exhaust();

        const base = if (m.context_count == 0) 0 else m.context().fill;
        const opened = &m.contexts[m.context_count];

        m.context_count += 1;
        m.generation += 1;

        opened.base = base;
        opened.column_base = options.column_base;
        opened.fill = base;
        opened.frame_base = m.frame_count;
        opened.generation = m.generation;
        opened.is_error = false;
        opened.is_field = options.is_field;
        opened.is_invalid = false;
        opened.is_second = false;
        opened.last = base;
        opened.level = 0;
        opened.line_base = options.line_base;
        opened.line_first = options.line_first;
        opened.mark = base;
        opened.rule = options.rule;
        opened.tokenizer.reset(&.{
            .line = options.line,
            .source = m.source,
            .version = m.version,
            .window = options.window,
        });

        m.enter(options.rule);
    }

    pub fn exhaust(machine: *Machine) void {
        machine.outcome = .exhausted;
    }

    pub fn fill(machine: *Machine) bool {
        const current = machine.context();

        if (current.fill == machine.tokens.len) {
            machine.exhaust();

            return false;
        }

        var token = current.tokenizer.next();

        if (token.kind == .name) token.kind = machine.keyword_of(&token);
        if (current.tokenizer.line == current.line_first) token.column += current.column_base;

        token.line += current.line_base;
        machine.tokens[current.fill] = token;
        current.fill += 1;

        if (token.kind != .failed) return true;

        machine.tokenizer_failed();
        current.is_error = true;

        return false;
    }

    pub fn frame(m: *Machine) *Frame {
        assert(m.frame_count > 0);

        return &m.frames[m.frame_count - 1];
    }

    pub fn token_last(machine: *Machine) u32 {
        const current = machine.context();
        var index = current.mark;

        for (current.base..current.mark) |_| {
            index -= 1;

            if (!machine.tokens[index].kind.is_whitespace()) break;
        } else {
            index = current.base;
        }

        assert(index >= current.base);
        assert(index <= current.mark);

        return index;
    }

    pub fn line_end_of(machine: *const Machine, token: *const Token) u32 {
        const text = machine.text_of(token);
        const line = token.line + fault_module.line_count(text, @intCast(text.len)) - 1;

        assert(line >= token.line);

        return line;
    }

    pub fn resolve(machine: *Machine, value: Value) void {
        assert(value.start < machine.tokens.len);

        const current = machine.context();
        const top = machine.frame();
        const is_checked = !value.is_present() or
            (current.is_error and machine.version.at_least(.py313));

        const is_failed = is_checked and machine.fault != null;

        if (is_failed) {
            current.is_error = true;

            return machine.leave(.none);
        }

        switch (top.kind) {
            .plain => {
                machine.remember(top, value);
                machine.leave(value);
            },
            .loop_any, .loop_some => machine.loop_advance(value),
            .recursive => unreachable,
        }
    }

    pub fn text_of(machine: *const Machine, token: *const Token) []const u8 {
        assert(token.start <= token.end);
        assert(token.end <= machine.source.len);

        return machine.source[token.start..token.end];
    }

    fn alternative_begin(machine: *Machine) void {
        const current = machine.context();
        const top = machine.frame();

        for (0..grammar.alternatives_max + 1) |_| {
            if (top.remaining == 0) {
                machine.remember(top, .none);

                return machine.leave(.none);
            }

            const alternative = grammar.alternative_at(top.next);

            top.next = alternative.end;
            top.remaining -= 1;

            const is_skipped = alternative.is_invalid and !current.is_invalid;
            if (is_skipped) continue;
            if (current.is_error) return machine.leave(.none);

            top.action = alternative.action();
            top.is_cut = false;
            top.item = 0;
            top.item_count = alternative.item_count;
            top.items = alternative.items;
            top.register_count = alternative.register_count;

            return;
        }

        unreachable;
    }

    fn alternative_failed(machine: *Machine) void {
        const current = machine.context();
        const top = machine.frame();

        current.mark = top.mark;

        switch (top.kind) {
            .plain => if (top.is_cut) machine.leave(.none) else machine.alternative_begin(),
            .loop_any => machine.leave(machine.loop_value(top)),
            .loop_some => {
                const is_failed = top.count == 0 or current.is_error;

                machine.leave(if (is_failed) .none else machine.loop_value(top));
            },
            .recursive => unreachable,
        }
    }

    fn context_close(machine: *Machine, is_accepted: bool) void {
        assert(machine.context_count > 0);

        machine.context_count -= 1;

        if (machine.context_count > 0) return field.resume_after(machine, is_accepted);

        if (is_accepted) {
            machine.outcome = .accepted;
        } else {
            machine.outcome = .{ .fault = machine.fault.? };
            machine.outcome.?.fault.version = machine.version;
        }
    }

    fn context_return(machine: *Machine, value: Value) void {
        assert(value.start < machine.tokens.len);

        const current = machine.context();

        assert(machine.frame_count == current.frame_base);

        if (value.is_present()) return machine.context_close(machine.fault == null);

        if (current.is_second) {
            machine.second_failed();

            return machine.context_close(false);
        }

        if (machine.fault) |fault| {
            if (!fault.category.is_syntax()) return machine.context_close(false);
        }

        machine.generation += 1;
        current.generation = machine.generation;
        current.is_invalid = true;
        current.is_second = true;
        current.last = current.fill - 1;
        current.mark = current.base;

        machine.enter(current.rule);
    }

    fn enter(m: *Machine, rule: u16) void {
        assert(rule < grammar.rule_count);

        const current = m.context();
        const body = grammar.rule_at(rule, m.version);

        current.level += 1;

        if (current.level > levels_max) {
            current.is_error = true;
            m.fault = fault_memory;
        }

        const is_abandoned = current.is_error and body.kind != .recursive;
        if (is_abandoned) return m.leave_early(.none);

        const is_seeded = body.kind == .recursive and m.seed_return(rule);
        if (is_seeded) return;

        const is_remembered = body.flags.is_memo and m.memo_return(rule);
        if (is_remembered) return;
        if (m.frame_count == frames_max) return m.exhaust();

        const registers = if (m.frame_count == 0)
            0
        else
            m.frame().registers + m.frame().register_count;

        if (registers + grammar.registers_max > registers_max) return m.exhaust();

        m.frames[m.frame_count] = .{
            .action = 0,
            .count = 0,
            .flags = body.flags,
            .is_cut = false,
            .item = 0,
            .item_count = 0,
            .items = 0,
            .kind = body.kind,
            .look = current.mark,
            .mark = current.mark,
            .next = body.alternatives,
            .origin = current.mark,
            .previous = m.actives[rule],
            .register_count = 0,
            .registers = registers,
            .remaining = body.alternative_count,
            .rule = rule,
            .seed = .none,
            .seed_end = current.mark,
            .sequence = 0,
            .was_invalid = current.is_invalid,
        };

        if (body.kind == .recursive) m.actives[rule] = m.frame_count;
        if (body.flags.is_quiet) current.is_invalid = false;

        m.frame_count += 1;

        if (body.kind == .recursive) {
            m.frame().next = grammar.alternative_at(body.alternatives).items;
        } else {
            m.alternative_begin();
        }
    }

    fn expect_name(machine: *Machine) Value {
        const value = machine.expect_token(.name);

        if (!value.is_present()) return .none;

        return machine.name_of(value.start);
    }

    fn expect_number(machine: *Machine) Value {
        const value = machine.expect_token(.number);

        if (!value.is_present()) return .none;

        const index = value.start;
        const token = &machine.tokens[index];

        if (parse_literals.exceeds_decimal_digits(machine.text_of(token))) {
            const tokenizer = &machine.context().tokenizer;

            machine.context().is_error = true;
            raise.place(
                machine,
                &.{
                    .anchor = token.start,
                    .column = if (machine.version.at_least(.py310)) 0 else 1,
                    .end = token.end,
                    .line = token.line,
                    .line_start = tokenizer.line_start_of(token.start),
                },
                &.{ .format = digits_format },
            );

            return .none;
        }

        return .spanning(.constant_number, .{ .end = index, .start = index });
    }

    fn expect_soft(machine: *Machine, keyword: SoftKeyword) Value {
        const current = machine.context();
        const is_spent = current.mark == current.fill and !machine.fill();
        if (is_spent) return .none;

        const token = &machine.tokens[current.mark];

        if (token.kind != .name) return .none;
        if (!std.mem.eql(u8, machine.text_of(token), keyword.text_of())) return .none;

        return machine.expect_name();
    }

    fn expect_soft_any(machine: *Machine) Value {
        const value = machine.expect_token(.name);

        if (!value.is_present()) return .none;

        const text = machine.text_of(&machine.tokens[value.start]);

        for (std.enums.values(SoftKeyword)) |keyword| {
            const is_known = switch (keyword) {
                .case, .match, .underscore => true,
                .lazy => machine.version.at_least(.py315),
                .type => machine.version.at_least(.py312),
            };

            const is_match = if (machine.version.at_least(.py312))
                std.mem.eql(u8, text, keyword.text_of())
            else
                std.mem.startsWith(u8, keyword.text_of(), text);

            const is_soft = is_known and is_match;
            if (is_soft) return machine.name_of(value.start);
        }

        return .none;
    }

    fn expect_token(machine: *Machine, kind: TokenKind) Value {
        const current = machine.context();
        const is_spent = current.mark == current.fill and !machine.fill();
        if (is_spent) return .none;

        const index = current.mark;

        if (machine.tokens[index].kind != kind) return .none;

        current.mark += 1;

        return .spanning(.token, .{ .end = index, .start = index });
    }

    fn expect_token_forced(machine: *Machine, kind: TokenKind) Value {
        const current = machine.context();

        if (current.is_error) return .none;

        const is_spent = current.mark == current.fill and !machine.fill();
        if (is_spent) return .none;

        const value = machine.expect_token(kind);

        if (!value.is_present()) {
            raise.span(machine, .{ .end = current.mark, .first = current.mark }, &.{
                .format = "expected '%s'",
                .name = kind.text_of(),
            });
        }

        return value;
    }

    fn item_done(machine: *Machine, value: Value) void {
        assert(value.start < machine.tokens.len);

        const current = machine.context();
        const top = machine.frame();

        if (top.kind == .recursive) return machine.seed_grow(value);

        const item = grammar.pair_at(top.items + @as(u32, top.item) * 2);
        const kind: ItemKind = @fromBackingInt(item.low);

        const is_matched = switch (kind) {
            .and_name, .and_rule, .and_soft, .and_string, .and_token => value.is_present(),
            .not_name, .not_rule, .not_soft, .not_string, .not_token => !value.is_present(),
            .optional_rule, .optional_soft, .optional_token => !current.is_error,
            else => value.is_present(),
        };

        if (is_look(kind)) current.mark = top.look;
        if (!is_matched) return machine.alternative_failed();

        if (item.high != grammar.register_none) {
            machine.registers[top.registers + item.high] = value;
        }

        top.item += 1;
    }

    fn item_match(machine: *Machine, kind: ItemKind, argument: u16) Value {
        assert(argument < std.math.maxInt(u16));

        return switch (kind) {
            .and_name, .name, .not_name => machine.expect_name(),
            .and_rule, .not_rule, .optional_rule, .rule => unreachable,
            .and_soft, .not_soft, .optional_soft, .soft => {
                return machine.expect_soft(@fromBackingInt(@as(u8, @intCast(argument))));
            },
            .and_string, .not_string, .string => machine.expect_token(.string),
            .and_token, .not_token, .optional_token, .token => {
                return machine.expect_token(@fromBackingInt(@as(u8, @intCast(argument))));
            },
            .cut => unreachable,
            .number => machine.expect_number(),
            .soft_any => machine.expect_soft_any(),
            .token_forced => {
                return machine.expect_token_forced(@fromBackingInt(@as(u8, @intCast(argument))));
            },
        };
    }

    fn keyword_of(machine: *const Machine, token: *const Token) TokenKind {
        assert(token.kind == .name);

        const kind = TokenKind.of_name(machine.text_of(token));
        const is_name = kind == .keyword_peg_parser and machine.version != .py39;
        if (is_name) return .name;

        return kind;
    }

    fn leave(machine: *Machine, value: Value) void {
        const current = machine.context();
        const top = machine.frame();

        if (top.kind == .recursive) machine.actives[top.rule] = top.previous;

        current.is_invalid = top.was_invalid;
        machine.frame_count -= 1;

        machine.leave_early(value);
    }

    fn leave_early(machine: *Machine, value: Value) void {
        const current = machine.context();

        assert(current.level > 0);
        assert(!machine.is_returning);

        current.level -= 1;
        machine.is_returning = true;
        machine.returned = value;
    }

    fn loop_advance(machine: *Machine, value: Value) void {
        assert(value.start < machine.tokens.len);

        const top = machine.frame();

        assert(top.kind != .plain);

        const is_complete = !top.flags.is_statement_loop and value.is_present();

        if (is_complete) {
            if (top.sequence == 0) {
                top.sequence = machine.composites.add(&.empty) catch return machine.exhaust();
            }

            machine.composites.append(&machine.composites.items[top.sequence], value);
        }

        top.count += 1;
        top.is_cut = false;
        top.item = 0;
        top.mark = machine.context().mark;
    }

    fn loop_value(machine: *Machine, top: *const Frame) Value {
        if (top.sequence == 0) return .sequence_empty;

        const first = machine.composites.items[top.sequence].first;

        return .composed(.sequence, .{ .composite = top.sequence, .start = first.start });
    }

    fn memo_return(machine: *Machine, rule: u16) bool {
        assert(rule < grammar.rule_count);

        const current = machine.context();
        const is_spent = current.mark == current.fill and !machine.fill();

        if (is_spent) {
            machine.leave_early(.none);

            return true;
        }

        const key: MemoKey = .{
            .generation = current.generation,
            .mark = @intCast(current.mark),
            .rule = rule,
        };

        const slot = key.slot();

        if (machine.memo_keys[slot] != key) return false;

        current.mark = machine.memo_ends[slot];

        machine.leave_early(machine.memo_values[slot]);

        return true;
    }

    fn name_of(machine: *Machine, index: u32) Value {
        assert(index < machine.context().fill);

        const token = &machine.tokens[index];

        assert(token.kind == .name);

        if (!machine.version.at_least(.py313)) {
            return .spanning(.name, .{ .end = index, .start = index });
        }

        const constant = identifier.constant_for(machine.text_of(token), machine.version) orelse {
            return .spanning(.name, .{ .end = index, .start = index });
        };

        machine.context().is_error = true;
        machine.fault = .{
            .category = .value,
            .column = 0,
            .end = 0,
            .format = "identifier field can't represent '%s' constant",
            .line = 0,
            .name = constant,
        };

        return .none;
    }

    fn remember(machine: *Machine, top: *const Frame, value: Value) void {
        if (!top.flags.is_memo) return;

        const current = machine.context();
        const key: MemoKey = .{
            .generation = current.generation,
            .mark = @intCast(top.origin),
            .rule = top.rule,
        };

        const slot = key.slot();

        machine.memo_ends[slot] = current.mark;
        machine.memo_keys[slot] = key;
        machine.memo_values[slot] = value;
    }

    fn reset(machine: *Machine, request: *const Request) void {
        machine.composites.reset();
        machine.context_count = 0;
        machine.counts_characters = request.has_encoding or request.version.at_least(.py311);
        machine.fault = null;
        machine.frame_count = 0;
        machine.generation = 0;
        machine.has_bom = std.mem.startsWith(u8, request.source, fault_module.bom);
        machine.has_encoding = request.has_encoding;
        machine.is_barry = false;
        machine.is_returning = false;
        machine.outcome = null;
        machine.returned = .none;
        machine.source = request.source;
        machine.version = request.version;

        @memset(&machine.actives, active_none);
        @memset(&machine.memo_keys, .none);
    }

    fn rest_check(machine: *Machine) void {
        const current = machine.context();
        const tokenizer = &current.tokenizer;
        const held = machine.fault;
        const line = machine.tokens[current.fill - 1].line;

        machine.fault = null;

        for (0..machine.source.len + tokens_pending_max) |_| {
            const token = tokenizer.next();

            if (token.kind == .end_marker) break;
            if (token.kind != .failed) continue;

            if (tokenizer.fault) |fault| {
                machine.fault = fault;
            } else if (tokenizer.level > 0) {
                const bracket = &tokenizer.brackets[tokenizer.level - 1];

                if (line > bracket.line) raise.unclosed(machine);
            } else {
                assert(tokenizer.done != .ready);
            }

            break;
        }

        const is_inside = tokenizer.mode > 0 and machine.version.at_least(.py312);
        const is_reported = machine.fault == null or is_inside;
        if (is_reported) machine.fault = held;

        assert(machine.fault != null);
    }

    fn second_failed(machine: *Machine) void {
        const current = machine.context();

        if (machine.fault) |fault| {
            const is_checked = machine.version.at_least(.py310) and
                current.tokenizer.done == .ready and
                fault.category.is_syntax();

            if (is_checked) machine.rest_check();

            return;
        }

        if (!machine.version.at_least(.py310)) return machine.second_failed_39();

        const last = &machine.tokens[current.last];
        const is_ended = last.kind == .failed and current.tokenizer.done == .ended;

        if (is_ended) {
            if (current.tokenizer.level > 0) return raise.unclosed(machine);

            return raise.last(machine, &.{ .format = "unexpected EOF while parsing" });
        }

        const found = if (machine.version.at_least(.py311))
            last
        else
            &machine.tokens[current.fill - 1];

        if (machine.unexpected_indentation(found.kind)) return;

        raise.span(machine, .{ .end = current.last, .first = current.last }, &.{
            .format = "invalid syntax",
        });

        machine.rest_check();
    }

    fn second_failed_39(machine: *Machine) void {
        const current = machine.context();

        assert(machine.fault == null);

        if (current.tokenizer.done == .ended) {
            return raise.last(machine, &.{ .format = "unexpected EOF while parsing" });
        }

        if (machine.unexpected_indentation(machine.tokens[current.fill - 1].kind)) return;

        raise.last(machine, &.{ .format = "invalid syntax" });
    }

    fn seed_grow(machine: *Machine, value: Value) void {
        assert(value.start < machine.tokens.len);

        const current = machine.context();
        const top = machine.frame();

        assert(top.kind == .recursive);

        if (current.is_error) return machine.leave(.none);

        const is_longer = value.is_present() and current.mark > top.seed_end;

        if (is_longer) {
            top.seed = value;
            top.seed_end = current.mark;
            current.mark = top.origin;
        } else {
            current.mark = top.seed_end;

            machine.remember(top, top.seed);
            machine.leave(top.seed);
        }
    }

    fn seed_return(machine: *Machine, rule: u16) bool {
        assert(rule < grammar.rule_count);

        const current = machine.context();
        const index = machine.actives[rule];
        const is_outside = index == active_none or index < current.frame_base;
        if (is_outside) return false;

        const active = &machine.frames[index];

        assert(active.rule == rule);

        if (active.origin != current.mark) return false;

        current.mark = active.seed_end;

        machine.leave_early(active.seed);

        return true;
    }

    fn step(machine: *Machine) void {
        if (machine.is_returning) {
            machine.is_returning = false;

            if (machine.frame_count == machine.context().frame_base) {
                return machine.context_return(machine.returned);
            }

            return machine.item_done(machine.returned);
        }

        const top = machine.frame();

        if (top.kind == .recursive) return machine.enter(grammar.word_at(top.next + 1));
        if (top.item == top.item_count) return action.evaluate(machine);

        const offset = top.items + @as(u32, top.item) * 2;
        const kind: ItemKind = @fromBackingInt(grammar.pair_at(offset).low);
        const argument = grammar.word_at(offset + 1);

        top.look = machine.context().mark;

        switch (kind) {
            .and_rule, .not_rule, .optional_rule, .rule => machine.enter(argument),
            .cut => {
                top.is_cut = true;
                top.item += 1;
            },
            else => machine.item_done(machine.item_match(kind, argument)),
        }
    }

    fn tokenizer_failed(machine: *Machine) void {
        const tokenizer = &machine.context().tokenizer;

        if (tokenizer.fault) |fault| {
            machine.fault = fault;
            tokenizer.fault = null;

            return;
        }

        if (machine.fault != null) return;

        switch (tokenizer.done) {
            .continuation_text => raise.place(
                machine,
                &.{
                    .column = tokenizer.size_between(.{
                        .end = tokenizer.cursor,
                        .start = tokenizer.buffer_start,
                    }),
                    .end = @min(tokenizer.cursor, tokenizer.window.end),
                    .line = tokenizer.line,
                    .line_start = tokenizer.line_start,
                },
                &.{ .format = "unexpected character after line continuation character" },
            ),
            .dedent => raise.last(machine, &.{
                .category = .indentation,
                .format = "unindent does not match any outer indentation level",
            }),
            .ended => {
                const is_unclosed = tokenizer.level > 0 and machine.version.at_least(.py310);
                if (is_unclosed) return raise.unclosed(machine);

                raise.last(machine, &.{ .format = "unexpected EOF while parsing" });
            },
            .string_end_file => raise.last(machine, &.{
                .format = "EOF while scanning triple-quoted string literal",
            }),
            .string_end_line => raise.last(machine, &.{
                .format = "EOL while scanning string literal",
            }),
            .tab_space => machine.tokenizer_failed_line(.{
                .category = .tab,
                .format = "inconsistent use of tabs and spaces in indentation",
            }),
            .too_deep => machine.tokenizer_failed_line(.{
                .category = .indentation,
                .format = "too many levels of indentation",
            }),
            .undecodable => {
                const is_decoded = utf8.check(
                    machine,
                    machine.source[tokenizer.start.?..tokenizer.cursor],
                    true,
                );

                assert(!is_decoded);
            },
            .failed, .ready => raise.last(machine, &.{ .format = "invalid token" }),
        }
    }

    fn tokenizer_failed_line(machine: *Machine, message: raise.Message) void {
        const tokenizer = &machine.context().tokenizer;

        assert(message.category != .syntax);

        raise.place(
            machine,
            &.{
                .column = 1,
                .end = @min(tokenizer.cursor, tokenizer.window.end),
                .line = tokenizer.line,
                .line_start = tokenizer.line_start,
            },
            &message,
        );
    }

    fn unexpected_indentation(machine: *Machine, kind: TokenKind) bool {
        const format = switch (kind) {
            .dedent => "unexpected unindent",
            .indent => "unexpected indent",
            else => return false,
        };

        raise.last(machine, &.{ .category = .indentation, .format = format });

        return true;
    }
};

pub const Context = struct {
    base: u32,
    column_base: i32,
    fill: u32,
    frame_base: u32,
    generation: u32,
    is_error: bool,
    is_field: bool,
    is_invalid: bool,
    is_second: bool,
    job: field.Job,
    last: u32,
    level: u32,
    line_base: u32,
    line_first: u32,
    mark: u32,
    rule: u16,
    tokenizer: Tokenizer,
};

pub const ContextOptions = struct {
    column_base: i32,
    is_field: bool,
    line: u32,
    line_base: u32,
    line_first: u32,
    rule: u16,
    window: Window,
};

pub const Frame = struct {
    action: u32,
    count: u32,
    flags: grammar.RuleFlags,
    is_cut: bool,
    item: u8,
    item_count: u8,
    items: u32,
    kind: grammar.RuleKind,
    look: u32,
    mark: u32,
    next: u32,
    origin: u32,
    previous: u32,
    register_count: u8,
    registers: u32,
    remaining: u8,
    rule: u16,
    seed: Value,
    seed_end: u32,
    sequence: u32,
    was_invalid: bool,
};

pub const Outcome = union(enum) {
    accepted,
    exhausted,
    fault: Fault,
};

pub const Request = struct {
    has_encoding: bool,
    line: u32,
    source: []const u8,
    start: u32,
    version: PythonVersion,
};

const MemoKey = packed struct(u64) {
    generation: u32,
    mark: u16,
    rule: u16,

    const none: MemoKey = .{ .generation = 0, .mark = 0, .rule = 0 };

    fn slot(key: MemoKey) u32 {
        assert(key.generation > 0);

        const mixed = (@as(u32, key.mark) << 6) +% @as(u32, key.rule) *% 0x9e37;
        const index = mixed % memo_max;

        assert(index < memo_max);

        return index;
    }
};

const active_none: u32 = std.math.maxInt(u32);
const contexts_max: u32 = 8;
const digits_format = "Exceeds the limit (4300 digits) for integer string conversion";
const frames_max: u32 = 1 << 15;
const levels_max: u32 = 6000;
const memo_max: u32 = 1 << 15;
const registers_max: u32 = 1 << 16;
const steps_max: u32 = 1 << 25;
const tokens_max: u32 = 1 << 16;
const tokens_pending_max: u32 = 128;

const fault_memory: Fault = .{
    .category = .memory,
    .column = 0,
    .end = 0,
    .format = "too many nested expressions",
    .line = 0,
};

fn is_look(kind: ItemKind) bool {
    return switch (kind) {
        .and_name,
        .and_rule,
        .and_soft,
        .and_string,
        .and_token,
        .not_name,
        .not_rule,
        .not_soft,
        .not_string,
        .not_token,
        => true,
        else => false,
    };
}

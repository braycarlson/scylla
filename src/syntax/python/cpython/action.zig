const std = @import("std");
const assert = std.debug.assert;
const fault_module = @import("fault.zig");
const grammar = @import("grammar.zig");
const identifier = @import("../identifier.zig");
const literal = @import("literal.zig");
const machine_module = @import("machine.zig");
const raise = @import("raise.zig");
const token_module = @import("token.zig");
const value_module = @import("value.zig");
const ActionKind = grammar.ActionKind;
const ArgumentKind = grammar.ArgumentKind;
const Composite = value_module.Composite;
const Machine = machine_module.Machine;
const Message = raise.Message;
const NodeKind = grammar.NodeKind;
const Target = grammar.Target;
const Token = token_module.Token;
const Value = value_module.Value;

const Evaluation = struct {
    count: u32,
    machine: *Machine,
    offset: u32,
    operands: [operands_max]Value,
    registers: u32,

    fn composite(evaluation: *Evaluation, kind: NodeKind) Value {
        const machine = evaluation.machine;
        const value = evaluation.pop();
        const is_held = kind != .starred and value.is_present();
        var held: Composite = if (is_held) machine.composites.at(value).* else .empty;

        assert(kind == .list or kind == .starred or kind == .tuple);

        if (kind == .starred) machine.composites.append(&held, value);

        held.end = machine.token_last();

        return compose(machine, kind, machine.frame().origin, held);
    }

    fn joined(evaluation: *Evaluation, is_front: bool) Value {
        const machine = evaluation.machine;
        const second = evaluation.pop();
        const first = evaluation.pop();
        const item = if (is_front) first else second;
        const sequence = if (is_front) second else first;
        var held: Composite = .empty;

        if (is_front) machine.composites.append(&held, item);
        if (sequence.is_present()) machine.composites.join(&held, sequence);
        if (!is_front) machine.composites.append(&held, item);

        return compose(machine, .sequence, held.first.start, held);
    }

    fn pair(evaluation: *Evaluation) grammar.Pair {
        return @bitCast(evaluation.word());
    }

    fn pop(e: *Evaluation) Value {
        assert(e.count > 0);

        e.count -= 1;

        return e.operands[e.count];
    }

    fn push(e: *Evaluation, value: Value) void {
        assert(e.count < operands_max);

        e.operands[e.count] = value;
        e.count += 1;
    }

    fn register(e: *const Evaluation, index: u8) Value {
        assert(index < grammar.registers_max);

        return e.machine.registers[e.registers + index];
    }

    fn sequences(evaluation: *Evaluation) Value {
        const machine = evaluation.machine;
        const second = evaluation.pop();
        const first = evaluation.pop();
        var held: Composite = .empty;

        if (first.is_present()) machine.composites.join(&held, first);
        if (second.is_present()) machine.composites.join(&held, second);

        return compose(machine, .sequence, held.first.start, held);
    }

    fn step(evaluation: *Evaluation) bool {
        const machine = evaluation.machine;
        const operation = evaluation.pair();
        const kind: ActionKind = @fromBackingInt(operation.low);
        const argument = operation.high;

        switch (kind) {
            .arguments_collect => evaluation.push(arguments_collect(evaluation)),
            .arguments_keywords => evaluation.push(arguments_keywords(machine, evaluation.pop())),
            .barry_token => evaluation.push(barry_token(machine, evaluation.register(argument))),
            .comparison => evaluation.push(comparison(evaluation)),
            .composite => evaluation.push(evaluation.composite(@fromBackingInt(argument))),
            .comprehension => evaluation.push(comprehension(evaluation)),
            .constant_string => evaluation.push(literal.string(machine, evaluation.pop())),
            .conversion => evaluation.push(conversion(evaluation)),
            .dummy => evaluation.push(spanning(machine, .dummy)),
            .format_specification => {
                _ = evaluation.pop();

                evaluation.push(spanning(machine, .other));
            },
            .formatted_value => evaluation.push(formatted_value(evaluation, argument)),
            .imaginary, .real => evaluation.push(complex_part(machine, evaluation.pop(), kind)),
            .import_from => evaluation.push(import_from(evaluation)),
            .joined_string, .template_string => {
                _ = evaluation.pop();

                evaluation.push(
                    literal.joined(machine, evaluation.pop(), kind == .template_string),
                );
            },
            .keyword => evaluation.push(
                spanning(machine, if (argument == 0) .keyword else .keyword_unpacking),
            ),
            .name_join => evaluation.push(name_join(evaluation)),
            .node => evaluation.push(spanning(machine, @fromBackingInt(argument))),
            .nothing => evaluation.push(.none),
            .pair => evaluation.push(spanning(machine, if (argument == 0) .pair else .pair_in)),
            .pattern_or => evaluation.push(pattern_or(machine, evaluation.pop())),
            .register => evaluation.push(evaluation.register(argument)),
            .sequence_back => evaluation.push(evaluation.joined(false)),
            .sequence_front => evaluation.push(evaluation.joined(true)),
            .sequence_join => evaluation.push(evaluation.sequences()),
            .singleton => evaluation.push(singleton(machine, evaluation.pop())),
            .strings => return literal.strings(machine, evaluation.pop()),
            .token_constant => evaluation.push(
                literal.constant(machine, evaluation.pop(), argument != 0),
            ),
            else => evaluation.push(raised(evaluation, kind, argument)),
        }

        return true;
    }

    fn word(evaluation: *Evaluation) u16 {
        const held = grammar.word_at(evaluation.offset);

        evaluation.offset += 1;

        return held;
    }
};

const operands_max: u32 = 8;
const operations_max: u32 = 16;

pub fn evaluate(machine: *Machine) void {
    const frame = machine.frame();
    var evaluation: Evaluation = .{
        .count = 0,
        .machine = machine,
        .offset = frame.action,
        .operands = undefined,
        .registers = frame.registers,
    };

    assert(frame.item == frame.item_count);
    assert(evaluation.offset < frame.next);

    for (0..operations_max) |_| {
        if (evaluation.offset == frame.next) break;
        if (!evaluation.step()) return;
        if (machine.outcome != null) return;
    }

    assert(evaluation.offset == frame.next);
    assert(evaluation.count == 1);

    machine.resolve(evaluation.pop());
}

fn argument_of(evaluation: *Evaluation, message: *Message) void {
    const machine = evaluation.machine;
    const operation = evaluation.pair();
    const kind: ArgumentKind = @fromBackingInt(operation.low);

    if (kind == .none) return;

    const value = evaluation.register(operation.high);
    const token = &machine.tokens[value.start];

    switch (kind) {
        .expression_name => message.name = name_of(machine, value),
        .line => message.numbers = .{ token.line, 0 },
        .none => unreachable,
        .text => message.text = .{ .length = token.end - token.start, .offset = token.start },
    }
}

fn arguments_collect(evaluation: *Evaluation) Value {
    const machine = evaluation.machine;
    const keywords = evaluation.pop();
    const sequence = evaluation.pop();
    var held: Composite = .empty;

    if (sequence.is_present()) held = machine.composites.at(sequence).*;

    if (keywords.is_present()) {
        const tail = machine.composites.at(keywords);

        held.count += tail.starred_count;
        held.has_unpacking = tail.has_unpacking;

        if (tail.starred_count > 0) held.last = tail.starred_last;
    }

    held.end = machine.token_last();

    return compose(machine, .arguments, machine.frame().origin, held);
}

fn arguments_keywords(machine: *Machine, keywords: Value) Value {
    assert(keywords.kind == .sequence);

    const tail = machine.composites.at(keywords);
    var held: Composite = .empty;

    held.count = tail.starred_count;
    held.end = machine.token_last();
    held.has_unpacking = tail.has_unpacking;
    held.last = tail.starred_last;

    return compose(machine, .arguments, machine.frame().origin, held);
}

fn barry_token(machine: *Machine, value: Value) Value {
    assert(value.start < machine.context().fill);

    const token = &machine.tokens[value.start];
    const is_diamond = machine.source[token.start] == '<';

    assert(token.kind == .not_equal);

    const is_misused = machine.is_barry and !is_diamond;

    if (is_misused) {
        raise.last(machine, &.{ .format = "with Barry as BDFL, use '<>' instead of '!='" });

        return .none;
    }

    return if (is_diamond == machine.is_barry) value else .none;
}

fn comparison(evaluation: *Evaluation) Value {
    const machine = evaluation.machine;
    const pairs = evaluation.pop();
    const left = evaluation.pop();
    var held: Composite = .empty;

    assert(pairs.kind == .sequence);

    held.end = machine.token_last();

    const loop = @backingInt(Target.loop);
    const looped = machine.composites.at(pairs).first.kind == .pair_in;

    if (looped) held.invalid[loop] = machine.composites.invalid_target(left, .loop);

    return compose(machine, .comparison, machine.frame().origin, held);
}

fn complex_part(machine: *Machine, value: Value, kind: ActionKind) Value {
    assert(value.kind == .constant_number);
    assert(kind == .imaginary or kind == .real);

    const text = machine.text_of(&machine.tokens[value.start]);
    const is_imaginary = std.ascii.toLower(text[text.len - 1]) == 'j';

    if (is_imaginary == (kind == .imaginary)) return value;

    raise.span(
        machine,
        .{ .end = value.start, .first = value.start },
        &.{
            .format = if (is_imaginary)
                "real number required in complex literal"
            else
                "imaginary number required in complex literal",
        },
    );

    return .none;
}

fn compose(machine: *Machine, kind: NodeKind, start: u32, composite: Composite) Value {
    assert(start <= machine.context().fill);

    const index = machine.composites.add(&composite) catch |err| switch (err) {
        error.Exhausted => {
            machine.exhaust();

            return .none;
        },
    };

    return .composed(kind, .{ .composite = index, .start = start });
}

fn comprehension(evaluation: *Evaluation) Value {
    const machine = evaluation.machine;
    const conditions = evaluation.pop();
    const iterable = evaluation.pop();
    const is_filtered = conditions.is_present() and machine.composites.at(conditions).count > 0;
    const last = if (is_filtered) conditions else iterable;

    return .spanning(.comprehension, .{
        .end = machine.composites.end_of(last),
        .start = last.start,
    });
}

fn conversion(evaluation: *Evaluation) Value {
    const machine = evaluation.machine;
    const name = evaluation.pop();
    const mark = evaluation.pop();
    const conversion_token = &machine.tokens[mark.start];
    const name_token = &machine.tokens[name.start];

    assert(name.kind == .name);

    const is_apart = conversion_token.line != name_token.line or
        conversion_token.end != name_token.start;

    if (is_apart) {
        const prefix = machine.context().tokenizer.literal_prefix();

        raise.span(
            machine,
            .{ .end = name.start, .first = mark.start },
            &.{
                .characters = .{ prefix, 0 },
                .format = if (machine.version == .py312)
                    "f-string: conversion type must come right after the exclamanation mark"
                else
                    "%c-string: conversion type must come right after the exclamation mark",
            },
        );

        return .none;
    }

    const is_refused = machine.version.at_least(.py314) and !conversion_check(machine, name);
    if (is_refused) return .none;

    return name;
}

fn conversion_check(machine: *Machine, name: Value) bool {
    assert(name.start < machine.context().fill);

    const token = &machine.tokens[name.start];
    var buffer: [4]u8 = undefined;
    const text = identifier.written_for(machine.text_of(token), &buffer, machine.version) orelse "";

    assert(name.kind == .name);

    const is_conversion = text.len == 1 and (text[0] == 'a' or text[0] == 'r' or text[0] == 's');
    if (is_conversion) return true;

    raise.span(
        machine,
        .{ .end = name.start, .first = name.start },
        &.{
            .characters = .{ machine.context().tokenizer.literal_prefix(), 0 },
            .format = "%c-string: invalid conversion character '%s': expected 's', 'r', or 'a'",
            .text = .{ .length = token.end - token.start, .offset = token.start },
        },
    );

    return false;
}

fn formatted_value(evaluation: *Evaluation, index: u8) Value {
    assert(index < grammar.registers_max);

    const machine = evaluation.machine;
    const held = evaluation.register(index);
    const is_late = held.is_present() and !machine.version.at_least(.py314);
    const is_refused = is_late and !conversion_check(machine, held);
    if (is_refused) return .none;

    return spanning(machine, .joined_string);
}

fn import_from(evaluation: *Evaluation) Value {
    const m = evaluation.machine;
    const target = evaluation.pair();
    const names = evaluation.pair();
    const dots = evaluation.register(target.low);
    const module = evaluation.register(target.high);
    const is_relative = dots.is_present() and m.composites.at(dots).count > 0;
    const is_future = !is_relative and
        module.payload == module.start and
        std.mem.eql(u8, m.text_of(&m.tokens[module.start]), "__future__");

    assert(module.kind == .name);

    if (!is_future) return spanning(m, .other);

    const has_name = names.high != grammar.register_none and
        evaluation.register(names.high).is_present();

    if (has_name) {
        const lazy = evaluation.register(names.high);

        raise.span(
            m,
            .{ .end = lazy.start, .first = lazy.start },
            &.{ .format = "lazy from __future__ import is not allowed" },
        );

        return .none;
    }

    for (m.tokens[module.start..m.context().mark], module.start..) |*token, position| {
        if (token.kind != .name) continue;
        if (!std.mem.eql(u8, m.text_of(token), "barry_as_FLUFL")) continue;
        if (m.tokens[position - 1].kind != .keyword_as) m.barry_set();
    }

    return spanning(m, .other);
}

fn message_of(evaluation: *Evaluation) Message {
    return .{ .format = grammar.message_at(evaluation.word()) };
}

fn name_join(evaluation: *Evaluation) Value {
    const last = evaluation.pop();
    const first = evaluation.pop();

    assert(first.kind == .name);
    assert(last.kind == .name);

    return .spanning(.name, .{ .end = last.payload, .start = first.start });
}

fn name_of(machine: *const Machine, value: Value) []const u8 {
    assert(value.start < machine.tokens.len);

    const is_old = !machine.version.at_least(.py310);

    return switch (value.kind) {
        .attribute => "attribute",
        .await_expression => "await expression",
        .call => "function call",
        .comparison => "comparison",
        .conditional => "conditional expression",
        .constant_bytes, .constant_number, .constant_string => "literal",
        .constant_ellipsis => if (is_old) "Ellipsis" else "ellipsis",
        .constant_false => "False",
        .constant_none => "None",
        .constant_true => "True",
        .dictionary => if (is_old) "dict display" else "dict literal",
        .dictionary_comprehension => "dict comprehension",
        .generator => "generator expression",
        .joined_string => "f-string expression",
        .lambda => "lambda",
        .list => "list",
        .list_comprehension => "list comprehension",
        .name => "name",
        .named_expression => "named expression",
        .operation => if (is_old) "operator" else "expression",
        .set => "set display",
        .set_comprehension => "set comprehension",
        .starred => "starred",
        .subscript => "subscript",
        .template_string => "t-string expression",
        .tuple => "tuple",
        .yield_expression => "yield expression",
        .arguments,
        .comprehension,
        .dummy,
        .keyword,
        .keyword_unpacking,
        .none,
        .other,
        .pair,
        .pair_in,
        .sequence,
        .token,
        => unreachable,
    };
}

fn pattern_or(machine: *Machine, patterns: Value) Value {
    assert(patterns.kind == .sequence);

    const held = machine.composites.at(patterns);

    if (held.count == 1) return held.first;

    return spanning(machine, .other);
}

fn raise_arguments(evaluation: *Evaluation, index: u8) void {
    assert(index < grammar.registers_max);

    const machine = evaluation.machine;
    const value = evaluation.register(index);

    assert(value.kind == .arguments);

    raise.last(
        machine,
        &.{
            .format = if (machine.composites.at(value).has_unpacking)
                "positional argument follows keyword argument unpacking"
            else
                "positional argument follows keyword argument",
        },
    );
}

fn raise_comma(evaluation: *Evaluation, argument: u8) void {
    const m = evaluation.machine;
    const message = message_of(evaluation);
    const operands = evaluation.pair();
    const first = evaluation.register(operands.low);

    if (is_legacy(m, first)) return;
    if (m.tokens[m.context().mark - 1].level == 0) return;

    const end = m.composites.end_of(first);
    const start_token = &m.tokens[first.start];
    const end_line = m.line_end_of(&m.tokens[end]);
    const is_spanned = argument == 0 or end_line == start_token.line;

    if (is_spanned) {
        const second = evaluation.register(operands.high);

        return raise.span(
            m,
            .{ .end = m.composites.end_of(second), .first = first.start },
            &message,
        );
    }

    raise.place(
        m,
        &.{
            .column = @as(i64, start_token.column) + 1,
            .end = m.tokens[end].end,
            .line = end_line,
            .line_start = m.context().tokenizer.line_start_of(m.tokens[end].end),
        },
        &message,
    );
}

fn raise_dictionary_key(evaluation: *Evaluation, index: u8) void {
    assert(index < grammar.registers_max);

    const m = evaluation.machine;
    const message = message_of(evaluation);
    const key = evaluation.register(index);
    const tokenizer = &m.context().tokenizer;
    const start = &m.tokens[key.start];
    const end = m.tokens[m.composites.end_of(key)].end;

    raise.place(
        m,
        &.{
            .column = tokenizer.size_between(.{
                .end = end,
                .start = tokenizer.line_start_of(end),
            }),
            .end = end,
            .line = start.line,
            .line_start = tokenizer.line_start_of(start.start),
        },
        &message,
    );
}

fn raise_generator(evaluation: *Evaluation) void {
    const machine = evaluation.machine;
    const operands = evaluation.pair();
    const held = machine.composites.at(evaluation.register(operands.low));

    if (held.count <= 1) return;

    const last = if (operands.high == grammar.register_none)
        held.last
    else
        evaluation.register(operands.high);

    raise.span(
        machine,
        .{ .end = machine.composites.end_of(last), .first = held.last.start },
        &.{ .format = "Generator expression must be parenthesized" },
    );
}

fn raise_known(evaluation: *Evaluation, argument: u8, kind: ActionKind) void {
    const machine = evaluation.machine;
    var message = message_of(evaluation);
    const operands = evaluation.pair();
    const first = evaluation.register(operands.low);
    const second = evaluation.register(operands.high);
    const start = if (argument == 0) first.start else machine.composites.at(first).last.start;

    if (kind != .raise_noteq) argument_of(evaluation, &message);

    const is_other = kind == .raise_legacy and !is_legacy(machine, first);
    if (is_other) return;

    if (kind == .raise_noteq) {
        const is_adjacent = machine.tokens[first.start].end == machine.tokens[second.start].start;

        if (!is_adjacent) return;
    }

    raise.span(machine, .{ .end = machine.composites.end_of(second), .first = start }, &message);
}

fn raise_target(evaluation: *Evaluation, target: Target) void {
    const machine = evaluation.machine;
    const value = evaluation.register(@intCast(evaluation.word()));
    const invalid = if (value.is_present())
        machine.composites.invalid_target(value, target)
    else
        Value.none;

    if (invalid.is_present()) {
        return raise.span(
            machine,
            .{ .end = machine.composites.end_of(invalid), .first = invalid.start },
            &.{
                .format = if (target == .delete) "cannot delete %s" else "cannot assign to %s",
                .name = name_of(machine, invalid),
            },
        );
    }

    if (!machine.version.at_least(.py310)) raise.last(machine, &.{ .format = "invalid syntax" });
}

fn raise_type_parameter(evaluation: *Evaluation) void {
    const machine = evaluation.machine;
    const operands = evaluation.pair();
    const tuple = message_of(evaluation);
    const other = message_of(evaluation);
    const start = evaluation.register(operands.low).start;
    const is_tuple = evaluation.register(operands.high).kind == .tuple;

    raise.starting_from(machine, start, &(if (is_tuple) tuple else other));
}

fn raised(evaluation: *Evaluation, kind: ActionKind, argument: u8) Value {
    assert(argument != grammar.register_none);

    const machine = evaluation.machine;

    switch (kind) {
        .raise_arguments => raise_arguments(evaluation, argument),
        .raise_comma => raise_comma(evaluation, argument),
        .raise_dictionary_key => raise_dictionary_key(evaluation, argument),
        .raise_from => {
            raise.starting_from(
                machine,
                evaluation.register(argument).start,
                &message_of(evaluation),
            );
        },
        .raise_generator => raise_generator(evaluation),
        .raise_indentation => {
            var message = message_of(evaluation);

            message.category = .indentation;

            argument_of(evaluation, &message);
            raise.last(machine, &message);
        },
        .raise_known, .raise_legacy, .raise_noteq => raise_known(evaluation, argument, kind),
        .raise_last => raise.last(machine, &message_of(evaluation)),
        .raise_next => {
            const message = message_of(evaluation);
            const is_first = argument == 0 or machine.fault == null;
            if (is_first) raise.next(machine, &message);
        },
        .raise_target => raise_target(evaluation, @fromBackingInt(argument)),
        .raise_type_parameter => raise_type_parameter(evaluation),
        else => unreachable,
    }

    return .none;
}

fn is_legacy(machine: *const Machine, value: Value) bool {
    assert(value.start < machine.tokens.len);

    const is_compound = value.kind != .name or value.payload != value.start;
    if (is_compound) return false;

    const text = machine.text_of(&machine.tokens[value.start]);

    return std.mem.eql(u8, text, "exec") or std.mem.eql(u8, text, "print");
}

fn singleton(machine: *Machine, value: Value) Value {
    assert(value.start < machine.context().fill);

    var held: Composite = .empty;

    if (!value.is_present()) return .none;

    machine.composites.append(&held, value);

    return compose(machine, .sequence, value.start, held);
}

fn spanning(machine: *Machine, kind: NodeKind) Value {
    const start = machine.frame().origin;
    const end = machine.token_last();

    return .spanning(kind, .{ .end = @max(start, end), .start = start });
}

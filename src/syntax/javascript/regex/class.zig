const std = @import("std");
const assert = std.debug.assert;
const Scratch = @import("../scratch.zig");
const escape = @import("escape.zig");
const ErrorKind = escape.ErrorKind;
const Mode = escape.Mode;
const ValidationError = escape.ValidationError;

pub const ClassOk = struct {
    end: u32,
    saw_backslash_k: bool,
};

pub const ClassOutcome = union(enum) {
    exhausted,
    err: ValidationError,
    ok: ClassOk,
};

const ClassicAtom = union(enum) {
    single: u21,
    class_escape,
};

const ClassicAtomOutcome = union(enum) {
    ok: ClassicAtom,
    err: ValidationError,
};

const ClassicCursor = struct {
    pattern: []const u8,
    position: u32,
    mode: Mode,
    named_mode: bool,
    typed: bool,
    pending_trail: ?u16 = null,
    saw_backslash_k: bool = false,
};

const SetOp = enum {
    undecided,
    union_op,
    intersection,
    subtraction,
};

const ClassFrame = struct {
    negated: bool,
    operator: SetOp,
    operand_count: u32,
    expect_operand: bool,
    may_contain_strings: bool,
    strings_from_property: bool,
    open_offset: u32,
};

const OperandInfo = struct {
    may_contain_strings: bool,
    from_property: bool,
};

const StringDisjunctionOk = struct {
    end: u32,
    may_contain_strings: bool,
};

const StringDisjunctionOutcome = union(enum) {
    ok: StringDisjunctionOk,
    err: ValidationError,
};

const OperandStep = union(enum) {
    exhausted,
    err: ValidationError,
    ok,
};

const OperatorStep = union(enum) {
    operator_consumed,
    continue_union,
    err: ValidationError,
};

const ClassStack = struct {
    depth: u32,
    scratch: *Scratch,

    fn pop(stack: *ClassStack) ClassFrame {
        const frame = stack.top().*;

        stack.scratch.release(stack.scratch.used - @sizeOf(ClassFrame));
        stack.depth -= 1;

        return frame;
    }

    fn push(stack: *ClassStack, frame: ClassFrame) error{Exhausted}!void {
        assert(frame.operand_count == 0);

        if (stack.scratch.create(ClassFrame, frame) == null) return error.Exhausted;

        stack.depth += 1;
    }

    fn top(stack: *const ClassStack) *ClassFrame {
        assert(stack.depth > 0);
        assert(stack.scratch.used >= stack.depth * @sizeOf(ClassFrame));

        return stack.scratch.at(ClassFrame, stack.scratch.used - @sizeOf(ClassFrame));
    }
};

pub fn validate_class(
    scratch: *Scratch,
    pattern: []const u8,
    start: u32,
    mode: Mode,
    options: struct { named_mode: bool, typed: bool },
) ClassOutcome {
    assert(start < pattern.len);
    assert(pattern[start] == '[');

    if (mode == .unicode_sets) return validate_unicode_sets(scratch, pattern, start);

    return validate_classic(pattern, start, mode, .{
        .named_mode = options.named_mode,
        .typed = options.typed,
    });
}

fn validate_classic(
    pattern: []const u8,
    start: u32,
    mode: Mode,
    options: struct { named_mode: bool, typed: bool },
) ClassOutcome {
    assert(start < pattern.len);
    assert(mode != .unicode_sets);

    var cursor: ClassicCursor = .{
        .pattern = pattern,
        .position = start + 1,
        .mode = mode,
        .named_mode = options.named_mode,
        .typed = options.typed,
    };

    const negated = cursor.position < pattern.len and pattern[cursor.position] == '^';
    if (negated) cursor.position += 1;

    const iterations_max: u32 = @intCast(pattern.len * 2 + 2);
    var iterations: u32 = 0;

    while (iterations < iterations_max) : (iterations += 1) {
        if (cursor.pending_trail == null) {
            if (cursor.position >= pattern.len) {
                return .{ .err = .{ .kind = .invalid_pattern, .offset = start } };
            }

            if (pattern[cursor.position] == ']') {
                return .{
                    .ok = .{
                        .end = cursor.position + 1,
                        .saw_backslash_k = cursor.saw_backslash_k,
                    },
                };
            }
        }

        const offset_first = cursor.position;

        const first = switch (read_classic_atom(&cursor)) {
            .ok => |atom| atom,
            .err => |err| return .{ .err = err },
        };

        const has_range = cursor.pending_trail == null and
            cursor.position + 1 < pattern.len and
            pattern[cursor.position] == '-' and
            pattern[cursor.position + 1] != ']';

        if (!has_range) continue;

        cursor.position += 1;

        const second = switch (read_classic_atom(&cursor)) {
            .ok => |atom| atom,
            .err => |err| return .{ .err = err },
        };

        if (!classic_range_valid(&.{ .first = first, .second = second }, mode)) {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = offset_first } };
        }
    }

    unreachable;
}

fn classic_range_valid(
    pair: *const struct { first: ClassicAtom, second: ClassicAtom },
    mode: Mode,
) bool {
    assert(mode != .unicode_sets);

    switch (pair.first) {
        .class_escape => return mode == .annex_b,
        .single => |value_first| switch (pair.second) {
            .class_escape => return mode == .annex_b,
            .single => |value_second| {
                assert(value_first <= 0x10ffff);
                assert(value_second <= 0x10ffff);

                return value_first <= value_second;
            },
        },
    }
}

fn read_classic_atom(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position <= cursor.pattern.len);
    assert(cursor.mode != .unicode_sets);

    if (cursor.pending_trail) |trail| {
        cursor.pending_trail = null;

        return .{ .ok = .{ .single = trail } };
    }

    assert(cursor.position < cursor.pattern.len);

    if (cursor.pattern[cursor.position] == '\\') return read_classic_escape(cursor);

    const step = escape.decode_scalar_or_byte(cursor.pattern, cursor.position);

    cursor.position += step.width;

    return .{ .ok = .{ .single = split_annex_b_scalar(cursor, step.value) } };
}

fn split_annex_b_scalar(cursor: *ClassicCursor, scalar: u21) u21 {
    assert(cursor.pending_trail == null);
    assert(scalar <= 0x10ffff);

    if (cursor.mode != .annex_b) return scalar;
    if (scalar <= 0xffff) return scalar;

    const adjusted: u21 = scalar - 0x10000;
    const lead: u21 = 0xd800 + (adjusted >> 10);
    const trail: u16 = @intCast(0xdc00 + (adjusted & 0x3ff));

    cursor.pending_trail = trail;

    assert(lead >= 0xd800);
    assert(lead <= 0xdbff);

    return lead;
}

fn read_classic_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position < cursor.pattern.len);
    assert(cursor.pattern[cursor.position] == '\\');

    const slash_position = cursor.position;

    if (slash_position + 1 >= cursor.pattern.len) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    const next = cursor.pattern[slash_position + 1];

    switch (next) {
        'd', 'D', 's', 'S', 'w', 'W' => {
            cursor.position += 2;

            return .{ .ok = .class_escape };
        },
        'p', 'P' => return read_classic_property_escape(cursor, next),
        'b' => {
            cursor.position += 2;

            return .{ .ok = .{ .single = 0x08 } };
        },
        '-' => {
            cursor.position += 2;

            return .{ .ok = .{ .single = '-' } };
        },
        'f', 'n', 'r', 't', 'v' => {
            cursor.position += 2;

            return .{ .ok = .{ .single = control_escape_value(next) } };
        },
        'c' => return read_classic_control_escape(cursor),
        'x' => return read_classic_hex_escape(cursor),
        'u' => return read_classic_unicode_escape(cursor),
        '0'...'9' => return read_classic_digit_escape(cursor),
        'k' => return read_classic_k_escape(cursor),
        else => return read_classic_identity_escape(cursor),
    }
}

fn read_classic_property_escape(cursor: *ClassicCursor, next: u8) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(cursor.pattern[cursor.position] == '\\');
    assert(cursor.pattern[cursor.position + 1] == next);

    const slash_position = cursor.position;

    if (cursor.mode == .unicode) {
        const outcome = escape.parse_property_escape(
            cursor.pattern,
            slash_position,
            .unicode,
            next == 'P',
        );

        switch (outcome) {
            .ok => |ok| {
                cursor.position = ok.end;

                return .{ .ok = .class_escape };
            },
            .err => |err| return .{ .err = err },
        }
    }

    if (cursor.typed) {
        if (slash_position + 2 < cursor.pattern.len) {
            if (cursor.pattern[slash_position + 2] == '{') {
                return .{ .err = .{ .kind = .invalid_property_escape, .offset = slash_position } };
            }
        }
    }

    cursor.position += 2;

    return .{ .ok = .{ .single = next } };
}

fn control_escape_value(byte: u8) u21 {
    assert(std.ascii.isLower(byte));

    const value: u21 = switch (byte) {
        'f' => 0x0c,
        'n' => 0x0a,
        'r' => 0x0d,
        't' => 0x09,
        'v' => 0x0b,
        else => unreachable,
    };

    assert(value >= 0x09);
    assert(value <= 0x0d);

    return value;
}

fn read_classic_control_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(cursor.pattern[cursor.position + 1] == 'c');

    const slash_position = cursor.position;

    if (slash_position + 2 < cursor.pattern.len) {
        const control = cursor.pattern[slash_position + 2];
        const is_letter = std.ascii.isAlphabetic(control);
        const is_annex_b_extra = cursor.mode == .annex_b and
            !cursor.typed and
            (std.ascii.isDigit(control) or control == '_');

        if (is_letter) {
            cursor.position += 3;

            return .{ .ok = .{ .single = control % 32 } };
        }

        if (is_annex_b_extra) {
            cursor.position += 3;

            return .{ .ok = .{ .single = control % 32 } };
        }
    }

    if (cursor.mode == .unicode) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    cursor.position += 1;

    return .{ .ok = .{ .single = '\\' } };
}

fn read_classic_hex_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(cursor.pattern[cursor.position + 1] == 'x');

    const slash_position = cursor.position;

    if (escape.parse_hex2(cursor.pattern, slash_position + 2)) |value| {
        cursor.position += 4;

        return .{ .ok = .{ .single = value } };
    }

    if (cursor.mode == .unicode) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    if (cursor.typed) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    cursor.position += 2;

    return .{ .ok = .{ .single = 'x' } };
}

fn read_classic_unicode_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(cursor.pattern[cursor.position + 1] == 'u');

    const slash_position = cursor.position;

    if (cursor.mode == .unicode) {
        const span = escape.parse_unicode_escape_unicode_mode(
            cursor.pattern,
            slash_position + 2,
        ) orelse return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };

        cursor.position = span.end;

        return .{ .ok = .{ .single = span.value } };
    }

    if (escape.parse_hex4(cursor.pattern, slash_position + 2)) |value| {
        cursor.position += 6;

        return .{ .ok = .{ .single = value } };
    }

    if (cursor.typed) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    cursor.position += 2;

    return .{ .ok = .{ .single = 'u' } };
}

fn read_classic_digit_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(std.ascii.isDigit(cursor.pattern[cursor.position + 1]));

    const slash_position = cursor.position;
    const digit = cursor.pattern[slash_position + 1];

    if (cursor.mode == .unicode) {
        if (digit != '0') {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
        }

        const has_next_digit = slash_position + 2 < cursor.pattern.len and
            std.ascii.isDigit(cursor.pattern[slash_position + 2]);

        if (has_next_digit) {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
        }

        cursor.position += 2;

        return .{ .ok = .{ .single = 0 } };
    }

    if (cursor.typed) {
        if (digit == '0') {
            const has_next_digit = slash_position + 2 < cursor.pattern.len and
                std.ascii.isDigit(cursor.pattern[slash_position + 2]);

            if (has_next_digit) {
                return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
            }
        } else {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
        }
    }

    cursor.position += 2;

    if (digit >= '8') return .{ .ok = .{ .single = digit } };

    var value: u21 = digit - '0';

    const has_octal = cursor.position < cursor.pattern.len and
        is_octal_digit(cursor.pattern[cursor.position]);

    if (has_octal) {
        value = value * 8 + (cursor.pattern[cursor.position] - '0');
        cursor.position += 1;

        const has_third = digit <= '3' and
            cursor.position < cursor.pattern.len and
            is_octal_digit(cursor.pattern[cursor.position]);

        if (has_third) {
            value = value * 8 + (cursor.pattern[cursor.position] - '0');
            cursor.position += 1;
        }
    }

    return .{ .ok = .{ .single = value } };
}

fn read_classic_k_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(cursor.pattern[cursor.position + 1] == 'k');

    const disallowed = cursor.mode == .unicode or cursor.named_mode;

    if (disallowed) {
        const slash_position = cursor.position;
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    cursor.saw_backslash_k = true;
    cursor.position += 2;

    return .{ .ok = .{ .single = 'k' } };
}

fn read_classic_identity_escape(cursor: *ClassicCursor) ClassicAtomOutcome {
    assert(cursor.position + 1 < cursor.pattern.len);
    assert(cursor.pattern[cursor.position] == '\\');

    const slash_position = cursor.position;

    if (cursor.mode == .unicode) {
        const next = cursor.pattern[slash_position + 1];
        const allowed = escape.is_syntax_character(next) or next == '/';

        if (allowed) {
            cursor.position += 2;

            return .{ .ok = .{ .single = next } };
        }

        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    const step = escape.decode_scalar_or_byte(cursor.pattern, slash_position + 1);

    cursor.position = slash_position + 1 + step.width;

    return .{ .ok = .{ .single = split_annex_b_scalar(cursor, step.value) } };
}

fn is_octal_digit(byte: u8) bool {
    return byte >= '0' and byte <= '7';
}

fn validate_unicode_sets(scratch: *Scratch, pattern: []const u8, start: u32) ClassOutcome {
    assert(start < pattern.len);
    assert(pattern[start] == '[');

    const released = scratch.used;
    defer scratch.release(released);

    var stack: ClassStack = .{ .depth = 0, .scratch = scratch };
    var position: u32 = start;

    push_unicode_sets_frame(&stack, pattern, &position) catch |err| switch (err) {
        error.Exhausted => return .exhausted,
    };

    const iterations_max: u32 = @intCast(pattern.len * 2 + 4);
    var iterations: u32 = 0;

    while (stack.depth > 0) : (iterations += 1) {
        if (iterations >= iterations_max) break;

        if (position >= pattern.len) {
            const open = stack.top().open_offset;

            return .{ .err = .{ .kind = .invalid_pattern, .offset = open } };
        }

        if (pattern[position] == ']') {
            if (close_unicode_sets_frame(&stack, &position)) |err| return .{ .err = err };

            continue;
        }

        const frame = stack.top();
        const after_operand = frame.operand_count > 0 and !frame.expect_operand;

        if (after_operand) {
            const stepped = step_unicode_sets_operator(frame, pattern, &position);

            switch (stepped) {
                .operator_consumed => continue,
                .continue_union => {},
                .err => |err| return .{ .err = err },
            }
        }

        switch (step_unicode_sets_operand(&stack, pattern, &position)) {
            .ok => {},
            .exhausted => return .exhausted,
            .err => |err| return .{ .err = err },
        }
    }

    assert(stack.depth == 0);

    return .{ .ok = .{ .end = position, .saw_backslash_k = false } };
}

fn push_unicode_sets_frame(
    stack: *ClassStack,
    pattern: []const u8,
    position: *u32,
) error{Exhausted}!void {
    assert(position.* < pattern.len);
    assert(pattern[position.*] == '[');

    const open_offset = position.*;

    position.* += 1;

    var negated = false;
    const caret_next = position.* < pattern.len and pattern[position.*] == '^';

    if (caret_next) {
        negated = true;
        position.* += 1;
    }

    try stack.push(.{
        .negated = negated,
        .operator = .undecided,
        .operand_count = 0,
        .expect_operand = false,
        .may_contain_strings = false,
        .strings_from_property = false,
        .open_offset = open_offset,
    });
}

fn close_unicode_sets_frame(stack: *ClassStack, position: *u32) ?ValidationError {
    assert(stack.depth > 0);
    assert(position.* > stack.top().open_offset);

    const frame = stack.top().*;

    if (frame.expect_operand) {
        return .{ .kind = .invalid_pattern, .offset = position.* };
    }

    const invalid_negation = frame.negated and frame.may_contain_strings;

    if (invalid_negation) {
        const kind: ErrorKind = if (frame.strings_from_property)
            .invalid_property_escape
        else
            .invalid_pattern;

        return .{ .kind = kind, .offset = frame.open_offset };
    }

    position.* += 1;

    _ = stack.pop();

    if (stack.depth > 0) {
        const operand: OperandInfo = .{
            .may_contain_strings = if (frame.negated) false else frame.may_contain_strings,
            .from_property = if (frame.negated) false else frame.strings_from_property,
        };

        apply_unicode_sets_operand(stack.top(), operand);
    }

    return null;
}

fn step_unicode_sets_operator(
    frame: *ClassFrame,
    pattern: []const u8,
    position: *u32,
) OperatorStep {
    assert(frame.operand_count > 0);
    assert(!frame.expect_operand);
    assert(position.* < pattern.len);

    const is_and = position.* + 1 < pattern.len and
        pattern[position.*] == '&' and
        pattern[position.* + 1] == '&';

    if (is_and) {
        const triple_and = position.* + 2 < pattern.len and pattern[position.* + 2] == '&';

        if (triple_and) {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = position.* } };
        }

        const wrong_op = frame.operator != .undecided and frame.operator != .intersection;

        if (wrong_op) {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = position.* } };
        }

        frame.operator = .intersection;
        frame.expect_operand = true;
        position.* += 2;

        return .operator_consumed;
    }

    const is_sub = position.* + 1 < pattern.len and
        pattern[position.*] == '-' and
        pattern[position.* + 1] == '-';

    if (is_sub) {
        const wrong_op = frame.operator != .undecided and frame.operator != .subtraction;

        if (wrong_op) {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = position.* } };
        }

        frame.operator = .subtraction;
        frame.expect_operand = true;
        position.* += 2;

        return .operator_consumed;
    }

    const needs_operator = frame.operator == .intersection or frame.operator == .subtraction;

    if (needs_operator) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = position.* } };
    }

    frame.operator = .union_op;

    return .continue_union;
}

fn step_unicode_sets_operand(stack: *ClassStack, pattern: []const u8, position: *u32) OperandStep {
    assert(stack.depth > 0);
    assert(position.* < pattern.len);

    if (pattern[position.*] == '[') {
        push_unicode_sets_frame(stack, pattern, position) catch |err| switch (err) {
            error.Exhausted => return .exhausted,
        };

        return .ok;
    }

    const frame = stack.top();

    if (pattern[position.*] == '\\') {
        if (position.* + 1 < pattern.len) {
            const next = pattern[position.* + 1];

            if (next == 'q') {
                const outcome = parse_string_disjunction(pattern, position.*);

                switch (outcome) {
                    .ok => |ok| {
                        position.* = ok.end;
                        apply_unicode_sets_operand(frame, .{
                            .may_contain_strings = ok.may_contain_strings,
                            .from_property = false,
                        });

                        return .ok;
                    },
                    .err => |err| return .{ .err = err },
                }
            }

            if (is_class_escape_letter(next)) {
                if (step_unicode_sets_class_escape(frame, pattern, position)) |err| {
                    return .{ .err = err };
                }

                return .ok;
            }
        }
    }

    if (step_unicode_sets_char_or_range(frame, pattern, position)) |err| return .{ .err = err };
    return .ok;
}

fn is_class_escape_letter(byte: u8) bool {
    return switch (byte) {
        'd', 'D', 's', 'S', 'w', 'W', 'p', 'P' => true,
        else => false,
    };
}

fn step_unicode_sets_class_escape(
    frame: *ClassFrame,
    pattern: []const u8,
    position: *u32,
) ?ValidationError {
    assert(position.* + 1 < pattern.len);
    assert(pattern[position.*] == '\\');

    const next = pattern[position.* + 1];
    const property = next == 'p' or next == 'P';

    if (property) {
        const outcome = escape.parse_property_escape(
            pattern,
            position.*,
            .unicode_sets,
            next == 'P',
        );

        switch (outcome) {
            .ok => |ok| {
                position.* = ok.end;
                apply_unicode_sets_operand(frame, .{
                    .may_contain_strings = ok.is_string_property,
                    .from_property = ok.is_string_property,
                });

                return null;
            },
            .err => |err| return err,
        }
    }

    position.* += 2;
    apply_unicode_sets_operand(frame, .{
        .may_contain_strings = false,
        .from_property = false,
    });

    return null;
}

fn step_unicode_sets_char_or_range(
    frame: *ClassFrame,
    pattern: []const u8,
    position: *u32,
) ?ValidationError {
    assert(position.* < pattern.len);
    assert(pattern[position.*] != ']');

    const start_offset = position.*;

    const first = parse_v_class_char(pattern, position.*) orelse {
        return .{ .kind = .invalid_pattern, .offset = start_offset };
    };

    position.* = first.end;

    const can_range = (frame.operator == .undecided or frame.operator == .union_op) and
        position.* < pattern.len and
        pattern[position.*] == '-' and
        !(position.* + 1 < pattern.len and pattern[position.* + 1] == '-');

    if (can_range) {
        position.* += 1;

        if (position.* >= pattern.len) {
            return .{ .kind = .invalid_pattern, .offset = start_offset };
        }

        const second = parse_v_class_char(pattern, position.*) orelse {
            return .{ .kind = .invalid_pattern, .offset = position.* };
        };

        if (first.value > second.value) {
            return .{ .kind = .invalid_pattern, .offset = start_offset };
        }

        position.* = second.end;
        frame.operator = .union_op;
    }

    apply_unicode_sets_operand(frame, .{
        .may_contain_strings = false,
        .from_property = false,
    });

    return null;
}

fn apply_unicode_sets_operand(frame: *ClassFrame, operand: OperandInfo) void {
    assert(frame.operand_count < std.math.maxInt(u32));

    if (frame.operand_count == 0) {
        frame.may_contain_strings = operand.may_contain_strings;
        frame.strings_from_property = operand.from_property;
    } else {
        switch (frame.operator) {
            .union_op => {
                frame.may_contain_strings = frame.may_contain_strings or
                    operand.may_contain_strings;
                frame.strings_from_property = frame.strings_from_property or
                    operand.from_property;
            },
            .intersection => {
                const combined = frame.may_contain_strings and operand.may_contain_strings;

                frame.may_contain_strings = combined;
                frame.strings_from_property = combined and
                    (frame.strings_from_property or operand.from_property);
            },
            .subtraction => {},
            .undecided => unreachable,
        }
    }

    frame.operand_count += 1;
    frame.expect_operand = false;

    assert(!frame.expect_operand);
}

fn parse_string_disjunction(pattern: []const u8, slash_position: u32) StringDisjunctionOutcome {
    assert(slash_position + 1 < pattern.len);
    assert(pattern[slash_position] == '\\');
    assert(pattern[slash_position + 1] == 'q');

    const missing_brace = slash_position + 2 >= pattern.len or pattern[slash_position + 2] != '{';

    if (missing_brace) {
        return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
    }

    var cursor = slash_position + 3;
    var alternative_length: u32 = 0;
    var may_contain_strings = false;

    while (cursor < pattern.len) {
        if (pattern[cursor] == '}') {
            if (alternative_length != 1) may_contain_strings = true;

            return .{
                .ok = .{
                    .end = cursor + 1,
                    .may_contain_strings = may_contain_strings,
                },
            };
        }

        if (pattern[cursor] == '|') {
            if (alternative_length != 1) may_contain_strings = true;

            alternative_length = 0;
            cursor += 1;

            continue;
        }

        const item = parse_v_class_char(pattern, cursor) orelse {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = cursor } };
        };

        assert(item.end > cursor);

        alternative_length += 1;
        cursor = item.end;
    }

    return .{ .err = .{ .kind = .invalid_pattern, .offset = slash_position } };
}

fn parse_v_class_char(pattern: []const u8, position: u32) ?escape.CodePointSpan {
    assert(position < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    const byte = pattern[position];

    if (byte == '\\') return parse_v_class_escape(pattern, position);
    if (escape.is_class_set_syntax_character(byte)) return null;

    if (position + 1 < pattern.len) {
        if (escape.is_class_set_double_punctuator(.{
            .first = byte,
            .second = pattern[position + 1],
        })) return null;
    }

    const step = escape.decode_scalar_or_byte(pattern, position);

    assert(step.width >= 1);

    return .{ .value = step.value, .end = position + step.width };
}

fn parse_v_class_escape(pattern: []const u8, slash_position: u32) ?escape.CodePointSpan {
    assert(slash_position < pattern.len);
    assert(pattern[slash_position] == '\\');

    if (slash_position + 1 >= pattern.len) return null;

    const next = pattern[slash_position + 1];

    switch (next) {
        'b' => return .{ .value = 0x08, .end = slash_position + 2 },
        'f', 'n', 'r', 't', 'v' => {
            return .{ .value = control_escape_value(next), .end = slash_position + 2 };
        },
        'c' => {
            if (slash_position + 2 >= pattern.len) return null;

            const control = pattern[slash_position + 2];
            if (!std.ascii.isAlphabetic(control)) return null;
            return .{ .value = control % 32, .end = slash_position + 3 };
        },
        '0' => {
            const octal_follow = slash_position + 2 < pattern.len and
                std.ascii.isDigit(pattern[slash_position + 2]);
            if (octal_follow) return null;
            return .{ .value = 0, .end = slash_position + 2 };
        },
        'x' => {
            const value = escape.parse_hex2(pattern, slash_position + 2) orelse return null;
            return .{ .value = value, .end = slash_position + 4 };
        },
        'u' => return escape.parse_unicode_escape_unicode_mode(pattern, slash_position + 2),
        else => {
            const allowed = escape.is_syntax_character(next) or
                next == '/' or
                escape.is_class_set_reserved_punctuator(next);

            if (!allowed) return null;
            return .{ .value = next, .end = slash_position + 2 };
        },
    }
}

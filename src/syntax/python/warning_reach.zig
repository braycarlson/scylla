const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CheckError = @import("check.zig").CheckError;
const Confirmation = @import("confirm.zig").Confirmation;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const MalformedReason = @import("lex.zig").MalformedReason;
const Phase = @import("check_order.zig").Phase;
const Program = @import("confirm.zig").Program;
const phase_of = @import("check_order.zig").phase_of;
const warning = @import("warning.zig");
const CheckWarning = warning.CheckWarning;
const Reach = warning.Reach;
const WarningSink = warning.WarningSink;

pub const Request = struct {
    checks: []const CheckError,
    confirmation: *const Confirmation,
    diagnostics: []const Diagnostic,
    phase: Phase,
    program: *const Program,

    fn failure(request: *const Request) ?Failure {
        const program = request.program;

        assert(program.tokens.len == program.raw.len);

        if (request.diagnostics.len > 0) {
            const first = diagnostic_first(request.diagnostics);

            const is_built = !program.version.at_least(.py39) and
                (request.phase == .ast or is_accepted(&first, program));

            return .{ .offset = first.span.offset, .phase = if (is_built) .ast else .parse };
        }

        if (request.checks.len == 0) return null;

        const first = request.checks[0];

        return .{
            .offset = first.span.offset,
            .phase = phase_of(first, program.source, program.version),
        };
    }

    fn reach_of(request: *const Request, held: Failure) Reach {
        const program = request.program;

        assert(held.offset <= program.source.len);
        assert(held.phase == .ast or held.phase == .parse);

        if (is_unread(diagnostic_first(request.diagnostics).kind)) return .none;

        if (!program.version.at_least(.py39)) {
            if (held.phase != .ast) return .none;

            return reach_built(request, held.offset);
        }

        if (request.confirmation.fault == null) {
            return .{
                .decoded_end = held.offset,
                .fetched_end = held.offset,
                .field_end = held.offset,
            };
        }

        return reach_modelled(request, held.offset);
    }
};

const Argument = struct {
    index: u32,
    program: *const Program,
};

const Failure = struct {
    offset: u32,
    phase: Phase,
};

const FieldRange = struct {
    offset: u32,
    program: *const Program,
};

fn diagnostic_first(diagnostics: []const Diagnostic) Diagnostic {
    assert(diagnostics.len > 0);

    var first = diagnostics[0];

    for (diagnostics[1..]) |diagnostic| {
        if (diagnostic.span.offset < first.span.offset) first = diagnostic;
    }

    return first;
}

fn field_start(range: *const FieldRange) ?u32 {
    const program = range.program;

    assert(program.tokens.len == program.raw.len);
    assert(range.offset <= program.source.len);

    var depth: u32 = 0;
    var start: u32 = 0;

    for (program.raw, program.tokens) |kind, token| {
        switch (kind) {
            .f_string_end => {
                depth -|= 1;

                const covers = depth == 0 and range.offset < token.end();
                if (covers) return if (range.offset > start) start else null;
            },
            .f_string_start => {
                if (depth == 0) start = token.offset;

                depth += 1;
            },
            else => {},
        }
    }

    return null;
}

fn is_accepted(first: *const Diagnostic, program: *const Program) bool {
    assert(first.span.offset <= program.source.len);
    assert(!program.version.at_least(.py39));

    switch (first.kind) {
        .duplicate_property, .invalid_assignment_target, .invalid_delete => return true,
        else => {},
    }

    if (MalformedReason.of_u8(first.detail)) |reason| {
        if (is_decoding(reason)) return true;
    }

    const field: FieldRange = .{ .offset = first.span.offset, .program = program };
    if (field_start(&field) != null) return true;

    const index = token_at(program, first.span.offset) orelse return false;

    switch (program.raw[index]) {
        .f_string_start, .string_bytes, .string_format, .string_plain => {
            if (is_operand_expected(program.raw[0..index])) return true;
        },
        else => {},
    }

    const found = Kind.of_u16(first.found orelse return false) orelse return false;
    if (is_augmented(found)) return true;

    const argument: Argument = .{ .index = index, .program = program };
    if (!is_argument(&argument)) return false;

    return found == .equal or found == program.raw[index] or found == .comma;
}

fn is_argument(argument: *const Argument) bool {
    const raw = argument.program.raw;

    assert(argument.index < raw.len);

    switch (raw[argument.index]) {
        .brace_open,
        .bracket_open,
        .identifier,
        .number_float,
        .number_integer,
        .paren_open,
        .string_bytes,
        .string_plain,
        => {},
        else => return false,
    }

    if (argument.index == 0) return false;

    const previous = raw[argument.index - 1];
    const is_leading = previous == .comma or previous == .paren_open;
    if (!is_leading) return false;

    var depth: u32 = 0;
    var index = argument.index;

    for (0..argument.index) |_| {
        index -= 1;

        switch (raw[index]) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open => if (depth == 0) return false else {
                depth -= 1;
            },
            .newline => return false,
            .paren_open => {
                if (depth == 0) return index > 0 and raw[index - 1] == .identifier;

                depth -= 1;
            },
            else => {},
        }
    }

    return false;
}

fn is_augmented(kind: Kind) bool {
    assert(kind.to_u16() <= std.math.maxInt(u16));

    return switch (kind) {
        .ampersand_equal,
        .at_equal,
        .bar_equal,
        .caret_equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .percent_equal,
        .plus_equal,
        .slash_equal,
        .slash_slash_equal,
        .star_equal,
        .star_star_equal,
        => true,
        else => false,
    };
}

fn is_decoding(reason: MalformedReason) bool {
    return switch (reason) {
        .f_string_nested_too_deeply,
        .f_string_single_rbrace,
        .invalid_bytes_escape,
        .invalid_string_escape,
        .mixed_bytes_and_string,
        .non_ascii_bytes,
        => true,
        else => false,
    };
}

fn is_operand_expected(raw: []const Kind) bool {
    if (raw.len == 0) return true;

    const previous = raw[raw.len - 1];

    assert(previous.is_token());

    return switch (previous) {
        .as_keyword,
        .brace_close,
        .bracket_close,
        .break_keyword,
        .class_keyword,
        .comment,
        .continue_keyword,
        .def_keyword,
        .dot,
        .ellipsis,
        .error_token,
        .f_string_end,
        .false_keyword,
        .from_keyword,
        .global_keyword,
        .identifier,
        .import_keyword,
        .none_keyword,
        .nonlocal_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .paren_close,
        .pass_keyword,
        .string_bytes,
        .string_format,
        .string_plain,
        .true_keyword,
        => false,
        else => true,
    };
}

fn is_run_read(first: *const Diagnostic, program: *const Program) bool {
    assert(first.span.offset <= program.source.len);
    assert(program.tokens.len == program.raw.len);

    if (MalformedReason.of_u8(first.detail)) |reason| {
        if (is_decoding(reason)) return true;
    }

    const index = token_at(program, first.span.offset) orelse return false;
    const argument: Argument = .{ .index = index, .program = program };

    return !is_argument(&argument);
}

fn is_unread(kind: Diagnostic.Kind) bool {
    return switch (kind) {
        .encoding_invalid, .encoding_unsupported, .invalid_utf8_byte, .null_byte => true,
        else => false,
    };
}

fn reach_built(request: *const Request, offset: u32) Reach {
    const program = request.program;
    const first = diagnostic_first(request.diagnostics);

    assert(!program.version.at_least(.py39));
    assert(first.span.offset == offset);

    const held: FieldRange = .{ .offset = offset, .program = program };

    if (field_start(&held)) |start| {
        return .{ .decoded_end = start, .fetched_end = start, .field_end = offset };
    }

    var end = offset;

    if (first.kind == .invalid_assignment_target) {
        end = first.span.end();
    } else if (is_run_read(&first, program)) {
        end = strings_end(program, offset);
    } else {
        assert(end == offset);
    }

    return .{ .decoded_end = end, .fetched_end = end, .field_end = end };
}

fn reach_modelled(request: *const Request, offset: u32) Reach {
    const program = request.program;
    const machine = &request.confirmation.machine;
    const context = &machine.contexts[0];

    assert(offset <= program.source.len);
    assert(request.confirmation.fault != null);
    assert(context.fill > 0);

    const reads_twice = !program.version.at_least(.py311);
    const last = if (reads_twice) context.fill - 1 else context.last;
    const is_failed = machine.tokens[last].kind == .failed;
    const is_grouped = is_failed and !program.version.at_least(.py312);
    var index = last;

    if (is_grouped) {
        for (0..last) |_| {
            if (machine.tokens[index - 1].kind != .string) break;

            index -= 1;
        }
    }

    const decoded_end = if (index == 0) 0 else machine.tokens[index - 1].end;
    const held: FieldRange = .{ .offset = offset, .program = program };
    const field = if (program.version.at_least(.py312)) null else field_start(&held);

    return .{
        .decoded_end = @min(decoded_end, field orelse decoded_end),
        .fetched_end = @min(context.tokenizer.cursor, @as(u32, @intCast(program.source.len))),
        .field_end = if (field == null) 0 else offset,
    };
}

pub fn settle(request: *const Request, warnings: *ArrayType(CheckWarning)) void {
    assert(warnings.count() <= warnings.capacity());

    const held = request.failure() orelse return;
    const program = request.program;
    const is_unparsed = held.phase == .ast or held.phase == .parse;

    if (!is_unparsed) return retain(warnings, held, std.math.maxInt(u32));

    const reach = request.reach_of(held);

    retain(warnings, held, reach.decoded_end);

    var sink: WarningSink = .init(program.source, warnings);

    warning.scan_tokens(
        &.{
            .raw = program.raw,
            .reach = reach,
            .source = program.source,
            .tokens = program.tokens,
            .version = program.version,
        },
        &sink,
    );
}

fn retain(warnings: *ArrayType(CheckWarning), held: Failure, parsed_end: u32) void {
    assert(warnings.count() <= warnings.capacity());

    const is_parsed = held.phase != .ast and held.phase != .parse;
    const slice = warnings.slice();
    var kept: u32 = 0;

    for (slice) |found| {
        const is_kept = switch (found.kind.stage()) {
            .compile => held.phase == .compile and found.span.offset < held.offset,
            .parse => found.span.end() <= parsed_end,
            .preprocess => is_parsed and held.phase != .future,
            .token => is_parsed,
        };

        if (!is_kept) continue;

        slice[kept] = found;
        kept += 1;
    }

    warnings.truncate(kept);

    assert(warnings.count() == kept);
}

fn strings_end(program: *const Program, offset: u32) u32 {
    assert(offset <= program.source.len);
    assert(program.tokens.len == program.raw.len);

    var end = offset;
    var depth: u32 = 0;
    const start = token_at(program, offset) orelse return offset;

    for (program.raw[start..], program.tokens[start..]) |kind, token| {
        switch (kind) {
            .comment => continue,
            .f_string_end => depth -|= 1,
            .f_string_start => depth += 1,
            .string_bytes, .string_format, .string_plain => {},
            else => if (depth == 0) break,
        }

        end = token.end();
    }

    assert(end >= offset);

    return end;
}

fn token_at(program: *const Program, offset: u32) ?u32 {
    assert(program.tokens.len == program.raw.len);
    assert(offset <= program.source.len);

    var low: u32 = 0;
    var high: u32 = @intCast(program.tokens.len);

    for (0..33) |_| {
        if (low >= high) break;

        const middle = low + (high - low) / 2;

        if (program.tokens[middle].offset < offset) low = middle + 1 else high = middle;
    }

    for (program.tokens[low..], low..) |token, index| {
        if (token.offset != offset) return null;
        if (token.length > 0) return @intCast(index);
    }

    return null;
}

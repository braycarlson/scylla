const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CheckError = @import("check.zig").CheckError;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const MalformedReason = @import("lex.zig").MalformedReason;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const check_order = @import("check_order.zig");
const cpython = @import("cpython.zig");
const encoding = @import("encoding.zig");
const limits = @import("limits.zig");
const pgen = @import("pgen.zig");
const recovery = @import("recovery.zig");
const Tree = TreeType(Kind);
pub const Fault = cpython.Fault;

pub const Confirmation = struct {
    checker: pgen.Checker,
    fault: ?Fault,
    machine: cpython.Machine,

    pub fn apply(
        held: *Confirmation,
        program: *const Program,
        diagnostics: *ArrayType(Diagnostic),
    ) void {
        assert(program.source.len <= std.math.maxInt(u32));
        assert(program.tokens.len == program.raw.len);

        held.fault = null;

        if (diagnostics.count() == 0) return;
        if (is_refused(program, diagnostics.const_slice())) return;

        const outcome = held.outcome_of(program, diagnostics.const_slice());

        switch (outcome) {
            .accepted, .exhausted => {},
            .fault => |fault| {
                if (!fault.category.is_syntax()) return;

                held.fault = fault;
                lead(program.source, diagnostics, &fault);
            },
        }
    }

    pub fn confine(held: *Confirmation, program: *const Program, tree: *Tree) void {
        assert(program.source.len <= std.math.maxInt(u32));
        assert(program.tokens.len == program.raw.len);

        if (tree.diagnostics.count() > 0) return;

        const offset = limits.deepest(
            program.tokens,
            program.raw,
            tree,
            program.version,
        ) orelse return;

        switch (held.outcome_at(program, offset)) {
            .accepted, .exhausted => {},
            .fault => |fault| if (fault.category == .memory) {
                tree.diagnostics.push(.{
                    .expected = null,
                    .found = null,
                    .kind = .depth_exceeded,
                    .span = .{ .length = 0, .offset = 0 },
                });
            },
        }
    }

    pub fn reconcile(
        held: *Confirmation,
        program: *const Program,
        diagnostics: *ArrayType(Diagnostic),
        checks: *ArrayType(CheckError),
    ) void {
        assert(program.source.len <= std.math.maxInt(u32));

        const source = program.source;
        const version = program.version;

        if (held.fault != null) {
            return check_order.reconcile_fault(source, diagnostics, checks, version);
        }

        const is_confirmed = diagnostics.count() > 0;

        check_order.reconcile_errors(source, diagnostics, checks, version);

        if (held.is_probed(program, diagnostics, checks)) {
            return check_order.reconcile_fault(source, diagnostics, checks, version);
        }

        if (!is_confirmed) {
            held.apply(program, diagnostics);

            if (held.fault == null) return;

            drop_before(checks, diagnostics.const_slice()[0].span.offset);
            held.label(diagnostics.slice());
        }
    }

    pub fn label(held: *const Confirmation, diagnostics: []Diagnostic) void {
        if (held.fault == null) return;

        assert(diagnostics.len > 0);

        const reason = MalformedReason.of_u8(diagnostics[0].detail);
        const is_named = !std.mem.eql(u8, held.fault.?.format, "invalid syntax");
        const is_replaced = if (reason) |found|
            is_replaced_always(found) or (is_named and found.is_lexical())
        else
            true;

        if (is_replaced) diagnostics[0].detail = detail;

        assert(diagnostics[0].detail != 0);
    }

    pub fn reject(
        held: *Confirmation,
        source: []const u8,
        offset: u32,
        version: PythonVersion,
    ) Diagnostic {
        assert(offset < source.len);

        var diagnostic: Diagnostic = .{
            .expected = null,
            .found = null,
            .kind = .invalid_utf8_byte,
            .span = .{ .offset = offset, .length = 0 },
        };

        if (!encoding.decodes_strictly(source, version)) return diagnostic;

        const is_ascii = encoding.declaration_for(source, version).codec == .ascii;

        held.fault = cpython.Fault.undecodable(source, offset, is_ascii);
        diagnostic.detail = detail;

        if (is_ascii) diagnostic.kind = .encoding_undecodable;

        return diagnostic;
    }

    pub fn settle(
        held: *Confirmation,
        program: *const Program,
        diagnostics: *ArrayType(Diagnostic),
    ) void {
        assert(program.source.len <= std.math.maxInt(u32));
        assert(program.tokens.len == program.raw.len);

        held.apply(program, diagnostics);

        if (held.fault != null) return;

        recovery.apply(
            program.source,
            program.tokens,
            program.raw,
            diagnostics,
            program.version,
        );
    }

    fn is_probed(
        held: *Confirmation,
        program: *const Program,
        diagnostics: *ArrayType(Diagnostic),
        checks: *const ArrayType(CheckError),
    ) bool {
        assert(held.fault == null);

        if (program.version.at_least(.py39)) return false;
        if (diagnostics.count() > 0) return false;
        if (checks.count() == 0) return false;

        const fault = switch (held.checker.check(&request_of(program))) {
            .accepted, .exhausted => return false,
            .fault => |fault| fault,
        };

        if (!fault.category.is_syntax()) return false;

        held.fault = fault;
        diagnostics.push(leading_of(&.{}, &fault, fault.offset_in(program.source)));

        return true;
    }

    fn outcome_of(
        held: *Confirmation,
        program: *const Program,
        diagnostics: []const Diagnostic,
    ) cpython.Outcome {
        assert(diagnostics.len > 0);

        const limit = diagnostics[index_first(diagnostics)].span.offset;

        return held.outcome_at(program, limit);
    }

    fn outcome_at(held: *Confirmation, program: *const Program, limit: u32) cpython.Outcome {
        assert(limit <= program.source.len);
        assert(program.tokens.len == program.raw.len);

        var request = request_of(program);

        if (!program.version.at_least(.py39)) return held.checker.check(&request);

        const outcome = held.machine.check(&request);
        if (outcome != .exhausted) return outcome;

        request.start = resume_before(program, limit);
        if (request.start == 0) return outcome;

        request.line = recovery.line_number_of(program.source, request.start);

        return held.machine.check(&request);
    }
};

pub const Program = struct {
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    version: PythonVersion,
};

const Named = struct {
    detail: u8,
    kind: Diagnostic.Kind,
};

pub const detail = cpython.detail;

fn drop_before(checks: *ArrayType(CheckError), offset: u32) void {
    assert(checks.count() <= checks.capacity());

    const slice = checks.slice();
    var write: u32 = 0;

    for (slice) |err| {
        if (err.span.offset < offset) continue;

        slice[write] = err;
        write += 1;
    }

    checks.truncate(write);

    assert(checks.count() == write);
}

fn has_declaration(source: []const u8, version: PythonVersion) bool {
    assert(source.len <= std.math.maxInt(u32));

    if (std.mem.startsWith(u8, source, cpython.bom)) return true;

    return encoding.declaration_for(source, version).name.length > 0;
}

fn index_first(diagnostics: []const Diagnostic) u32 {
    assert(diagnostics.len > 0);

    var first: u32 = 0;

    for (diagnostics, 0..) |diagnostic, index| {
        if (diagnostic.span.offset < diagnostics[first].span.offset) first = @intCast(index);
    }

    assert(first < diagnostics.len);

    return first;
}

fn is_refused(program: *const Program, diagnostics: []const Diagnostic) bool {
    assert(diagnostics.len > 0);

    for (diagnostics) |diagnostic| {
        switch (diagnostic.kind) {
            .encoding_invalid,
            .encoding_undecodable,
            .encoding_unsupported,
            .null_byte,
            => return true,
            else => {},
        }
    }

    if (std.unicode.utf8ValidateSlice(program.source)) return false;
    if (program.version.at_least(.py314)) return true;

    const declared = encoding.declaration_for(program.source, program.version);

    return declared.codec != .utf_8 or
        encoding.decodes_strictly(program.source, program.version);
}

fn is_replaced_always(reason: MalformedReason) bool {
    return switch (reason) {
        .invalid_non_printable_character, .invalid_utf8 => true,
        else => false,
    };
}

fn lead(source: []const u8, diagnostics: *ArrayType(Diagnostic), fault: *const Fault) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostics.count() > 0);

    const list = diagnostics.slice();
    const offset = fault.offset_in(source);
    const replaced = index_first(list);
    const leading = leading_of(list, fault, offset);

    std.mem.rotate(Diagnostic, list[0 .. replaced + 1], replaced);

    list[0] = leading;

    var kept: u32 = 1;

    for (list[1..]) |diagnostic| {
        if (diagnostic.span.offset <= offset) continue;

        list[kept] = diagnostic;
        kept += 1;
    }

    diagnostics.truncate(kept);

    assert(diagnostics.count() >= 1);
    assert(diagnostics.const_slice()[0].span.offset == offset);
}

fn leading_of(list: []const Diagnostic, fault: *const Fault, offset: u32) Diagnostic {
    assert(offset <= std.math.maxInt(u32) - fault.width_from(offset));

    const named = named_of(fault);

    for (list) |diagnostic| {
        if (diagnostic.span.offset != offset) continue;

        var held = diagnostic;
        const length = fault.width_from(offset);

        if (length > 0) held.span.length = length;
        if (named.kind == .depth_exceeded) held.kind = named.kind;

        return held;
    }

    return .{
        .detail = named.detail,
        .expected = null,
        .found = null,
        .kind = named.kind,
        .span = .{ .length = fault.width_from(offset), .offset = offset },
    };
}

fn named_of(fault: *const Fault) Named {
    assert(fault.category.is_syntax());

    if (std.mem.startsWith(u8, fault.format, "too many levels of indentation")) {
        return .{ .detail = detail, .kind = .depth_exceeded };
    }

    if (std.mem.startsWith(u8, fault.format, "expected an indented block")) {
        return .{ .detail = detail, .kind = .expected_block };
    }

    if (fault.category != .syntax) return .{ .detail = detail, .kind = .unexpected_indent };

    if (std.mem.startsWith(u8, fault.format, "cannot assign to %s")) {
        return .{
            .detail = @backingInt(MalformedReason.check_target_assign_invalid),
            .kind = .invalid_assignment_target,
        };
    }

    if (std.mem.startsWith(u8, fault.format, "cannot delete %s")) {
        return .{
            .detail = @backingInt(MalformedReason.check_target_delete_invalid),
            .kind = .invalid_delete,
        };
    }

    return .{ .detail = detail, .kind = .unexpected_token };
}

fn request_of(program: *const Program) cpython.Request {
    assert(program.tokens.len == program.raw.len);

    return .{
        .has_encoding = has_declaration(program.source, program.version),
        .line = 1,
        .source = program.source,
        .start = 0,
        .version = program.version,
    };
}

fn resume_before(program: *const Program, limit: u32) u32 {
    assert(limit <= program.source.len);
    assert(program.tokens.len == program.raw.len);

    if (std.mem.find(u8, program.source, "barry_as_FLUFL") != null) return 0;

    var after_decorator = false;
    var after_newline = false;
    var last: u32 = 0;
    var previous: u32 = 0;

    for (program.raw, program.tokens) |kind, token| {
        if (token.offset >= limit) break;

        if (kind == .newline) {
            after_newline = true;

            continue;
        }

        const is_layout = kind.is_trivia() or kind == .dedent or kind == .indent;
        if (is_layout) continue;
        if (!after_newline) continue;

        after_newline = false;

        if (!is_line_start(program.source, token.offset)) continue;

        const is_joined = after_decorator or continues_statement(kind);

        after_decorator = kind == .at;

        if (is_joined) continue;

        previous = last;
        last = token.offset;
    }

    assert(previous <= last);

    return previous;
}

fn is_line_start(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    if (offset == 0) return true;

    return source[offset - 1] == '\n' or source[offset - 1] == '\r';
}

fn continues_statement(kind: Kind) bool {
    assert(!kind.is_trivia());

    return switch (kind) {
        .elif_keyword, .else_keyword, .except_keyword, .finally_keyword => true,
        else => false,
    };
}

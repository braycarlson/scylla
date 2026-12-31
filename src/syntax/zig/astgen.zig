const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BuiltinFn = std.zig.BuiltinFn;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const astgen_builtin = @import("astgen_builtin.zig");
const astgen_error = @import("astgen_error.zig");
const astgen_literal = @import("astgen_literal.zig");
const astgen_state = @import("astgen_state.zig");
const astgen_types = @import("astgen_types.zig");
const astgen_zon = @import("astgen_zon.zig");
const ArrayShape = astgen_types.ArrayShape;
const Binding = astgen_types.Binding;
const BindingTarget = astgen_types.BindingTarget;
const Bound = astgen_types.Bound;
const Capture = astgen_types.Capture;
const CaptureKey = astgen_types.CaptureKey;
const CaptureKind = astgen_types.CaptureKind;
const CaptureLimit = astgen_types.CaptureLimit;
const CaptureSource = astgen_types.CaptureSource;
const CaptureSwitch = astgen_types.CaptureSwitch;
const CaptureTarget = astgen_types.CaptureTarget;
const Conditional = astgen_types.Conditional;
const ContainerShape = astgen_state.ContainerShape;
const Count = astgen_types.Count;
const Declaration = astgen_state.Declaration;
const DeclarationKey = astgen_types.DeclarationKey;
const Decoder = astgen_error.Decoder;
const DuplicateField = astgen_types.DuplicateField;
const DuplicateMember = astgen_types.DuplicateMember;
const Entry = astgen_state.Entry;
const EntryTag = astgen_types.EntryTag;
const ErrorSpan = astgen_types.ErrorSpan;
const Field = astgen_types.Field;
const Frame = astgen_state.Frame;
const FunctionShape = astgen_types.FunctionShape;
const Gen = astgen_types.Gen;
const Items = astgen_state.Items;
const Jump = astgen_types.Jump;
const JumpCandidate = astgen_types.JumpCandidate;
const Literal = astgen_literal.Literal;
const Location = astgen_types.Location;
const MemberName = astgen_types.MemberName;
const Mode = astgen_types.Mode;
const NamespaceSpan = astgen_types.NamespaceSpan;
const NodeIndex = astgen_types.NodeIndex;
const NodeToken = astgen_types.NodeToken;
const Parameter = astgen_state.Parameter;
const ParameterCursor = astgen_types.ParameterCursor;
const Plan = astgen_state.Plan;
const PointerShape = astgen_types.PointerShape;
const PointerSlot = astgen_types.PointerSlot;
const Procedure = astgen_types.Procedure;
const Purpose = astgen_types.Purpose;
const RegroupBounds = astgen_types.RegroupBounds;
const Resolution = astgen_types.Resolution;
const ResolveQuery = astgen_types.ResolveQuery;
const Result = astgen_state.Result;
const Scan = astgen_types.Scan;
const ScopeMark = astgen_types.ScopeMark;
const Slot = astgen_types.Slot;
const SlotLookup = astgen_types.SlotLookup;
const Space = astgen_types.Space;
const StaticRef = astgen_literal.StaticRef;
const SwitchItem = astgen_types.SwitchItem;
const TokenHead = astgen_types.TokenHead;
const TokenPair = astgen_types.TokenPair;
const TunnelTarget = astgen_types.TunnelTarget;
const Value = astgen_types.Value;
const ZonDisallowed = astgen_zon.Disallowed;
const builtin_argument = astgen_builtin.builtin_argument;
const builtin_parameter_bounds = astgen_builtin.builtin_parameter_bounds;
const builtin_prepares = astgen_builtin.builtin_prepares;
const builtin_traces = astgen_builtin.builtin_traces;
const cast_bit = astgen_builtin.cast_bit;
const cast_builtin = astgen_builtin.cast_builtin;
const cast_constant = astgen_builtin.cast_constant;
const cast_flags_builtin = astgen_builtin.cast_flags_builtin;
const cast_pointer = astgen_builtin.cast_pointer;
const cast_volatile = astgen_builtin.cast_volatile;
const char_literal_parse = astgen_literal.char_literal_parse;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const instruction_reference = astgen_state.instruction_reference;
const instruction_static = astgen_state.instruction_static;
const instruction_static_base = astgen_state.instruction_static_base;
const instruction_stride = astgen_state.instruction_stride;
const is_assignment = astgen_literal.is_assignment;
const is_assignment_saturating = astgen_literal.is_assignment_saturating;
const is_null_test_string = astgen_literal.is_null_test_string;
const is_operation = astgen_literal.is_operation;
const is_primitive = astgen_literal.is_primitive;
const is_trivia = astgen_state.is_trivia;
const literal_kind = astgen_literal.literal_kind;
const literal_scan = astgen_literal.literal_scan;
const number_base_of = astgen_literal.number_base_of;
const number_kind = astgen_literal.number_kind;
const number_offset = astgen_literal.number_offset;
const primitive_kind = astgen_literal.primitive_kind;
const primitive_static_reference = astgen_literal.primitive_static_reference;
const static_reference_coerced = astgen_literal.static_reference_coerced;
const static_reference_of = astgen_state.static_reference_of;
const zon_disallowed = astgen_zon.disallowed;
const zon_is_keyword_value = astgen_zon.is_keyword_value;
const Tree = TreeType(Kind);
pub const CastBuiltin = astgen_error.CastBuiltin;
pub const Category = astgen_error.Category;
pub const CompileError = astgen_error.CompileError;
pub const CompileErrorKind = astgen_error.CompileErrorKind;
pub const ContainerKind = astgen_error.ContainerKind;
pub const Detail = astgen_error.Detail;
pub const Equality = astgen_error.Equality;
pub const Layout = astgen_error.Layout;
pub const Note = astgen_error.Note;
pub const NoteKind = astgen_error.NoteKind;
pub const NumberBase = astgen_error.NumberBase;
pub const Shadow = astgen_error.Shadow;

pub const Input = struct {
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

pub const Completion = enum {
    bindings_full,
    complete,
    entries_full,
    errors_full,
    frames_full,
};

pub const Capacity = struct {
    binding_count_max: u32,
    entry_count_max: u32,
};

pub const Scratch = struct {
    bindings: ArrayType(Binding),
    captures: ArrayType(Capture),
    capture_slots: []u32,
    entries: ArrayType(Entry),
    frames: ArrayType(Frame),
    gens: ArrayType(Gen),
    notes_truncated: bool,
    slots: []Slot,

    pub fn init(
        scratch: *Scratch,
        gpa: std.mem.Allocator,
        capacity: *const Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.binding_count_max > 0);
        assert(capacity.binding_count_max <= binding_count_limit);
        assert(capacity.entry_count_max > 0);

        scratch.bindings = try .init(gpa, capacity.binding_count_max);
        errdefer scratch.bindings.deinit(gpa);

        scratch.captures = try .init(gpa, capacity.binding_count_max);
        errdefer scratch.captures.deinit(gpa);

        const slot_count = std.math.ceilPowerOfTwoAssert(u32, capacity.binding_count_max * 2);

        scratch.capture_slots = try gpa.alloc(u32, slot_count);
        errdefer gpa.free(scratch.capture_slots);

        @memset(scratch.capture_slots, none);

        scratch.entries = try .init(gpa, capacity.entry_count_max);
        errdefer scratch.entries.deinit(gpa);

        scratch.frames = try .init(gpa, frame_count_max);
        errdefer scratch.frames.deinit(gpa);

        scratch.gens = try .init(gpa, generate_count_max);
        errdefer scratch.gens.deinit(gpa);

        scratch.notes_truncated = false;
        scratch.slots = try gpa.alloc(Slot, slot_count);
        @memset(scratch.slots, slot_empty);

        assert(scratch.bindings.empty());
        assert(scratch.captures.empty());
        assert(std.math.isPowerOfTwo(scratch.slots.len));
    }

    pub fn deinit(scratch: *Scratch, gpa: std.mem.Allocator) void {
        assert(scratch.bindings.empty());
        assert(scratch.captures.empty());
        assert(scratch.frames.empty());

        gpa.free(scratch.slots);
        scratch.gens.deinit(gpa);
        scratch.frames.deinit(gpa);
        scratch.entries.deinit(gpa);
        gpa.free(scratch.capture_slots);
        scratch.captures.deinit(gpa);
        scratch.bindings.deinit(gpa);
        scratch.* = undefined;
    }
};

const Generator = struct {
    capture_root: u32,
    completion: Completion,
    errors: *ArrayType(CompileError),
    input: *const Input,
    instruction: u32,
    instruction_next: u32,
    namespace_next: u32,
    noreturn: bool,
    notes: *ArrayType(Note),
    scratch: *Scratch,
    static_reference: StaticRef,
    step_count: u64,
    step_count_max: u64,

    fn start(generator: *Generator) void {
        assert(generator.scratch.frames.empty());
        assert(generator.input.tree.kind_at(0) == .root);

        const scope = generator.generate_push(.{ .comptime_scope = true }) orelse return;

        generator.enter(.container, 0, &.{
            .depth = 0,
            .enclosing = none,
            .generate = scope,
            .head = none,
            .reachable = none,
            .result = .of(.none),
            .flags = .{},
            .mode = .expression,
        });
    }

    fn run(generator: *Generator) void {
        assert(generator.step_count == 0);
        assert(generator.step_count_max > 0);

        for (0..generator.step_count_max) |_| {
            if (generator.scratch.frames.empty()) break;
            if (generator.completion != .complete) break;

            generator.step_count += 1;
            generator.step();
        }

        assert(generator.completion != .complete or generator.scratch.frames.empty());
    }

    fn release(generator: *Generator) void {
        generator.unbind_to(0);
        generator.captures_clear();
        generator.scratch.entries.clear();
        generator.scratch.gens.clear();
        generator.scratch.frames.clear();

        assert(generator.scratch.bindings.empty());
        assert(generator.scratch.captures.empty());
        assert(generator.scratch.entries.empty());
    }

    fn step(generator: *Generator) void {
        const procedure = generator.top().procedure;

        switch (procedure) {
            .array_type => generator.step_array_type(),
            .assembly => generator.step_assembly(),
            .assign => generator.step_assign(),
            .block => generator.step_block(),
            .break_expression => generator.step_break(),
            .builtin => generator.step_builtin(),
            .call => generator.step_call(),
            .catch_expression => generator.step_catch(),
            .children => generator.step_children(),
            .comptime_declaration => generator.step_comptime_declaration(),
            .comptime_expression => generator.step_comptime_expression(),
            .container => generator.step_container(),
            .continue_expression => generator.step_continue(),
            .defer_statement => generator.step_defer(),
            .destructure => generator.step_destructure(),
            .for_expression => generator.step_for(),
            .function_declaration => generator.step_function_declaration(),
            .function_type => generator.step_function_type(),
            .global_variable => generator.step_global_variable(),
            .if_expression => generator.step_if(),
            .initializer => generator.step_initializer(),
            .local_variable => generator.step_local_variable(),
            .nosuspend_expression => generator.step_nosuspend(),
            .pointer_type => generator.step_pointer_type(),
            .return_expression => generator.step_return(),
            .suspend_expression => generator.step_suspend(),
            .switch_expression => generator.step_switch(),
            .test_declaration => generator.step_test_declaration(),
            .while_expression => generator.step_while(),
        }
    }

    fn top(generator: *Generator) *Frame {
        const frames = generator.scratch.frames.slice();

        assert(frames.len > 0);

        return &frames[frames.len - 1];
    }

    fn enter(generator: *Generator, procedure: Procedure, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        if (generator.scratch.frames.full()) return generator.halt(.frames_full);

        const generate_count = generator.scratch.gens.count();

        generator.scratch.frames.push(.{
            .auxiliary = none,
            .cursor = none,
            .extra = none,
            .gens_base = generate_count,
            .index = 0,
            .inner = plan.*,
            .limit = none,
            .mark_bindings = generator.scratch.bindings.count(),
            .mark_entries = generator.scratch.entries.count(),
            .mark_gens = generate_count,
            .node = node,
            .plan = plan.*,
            .flags = .{},
            .procedure = procedure,
            .stage = 0,
            .variant = 0,
        });
    }

    fn finish(generator: *Generator, diverges: bool) void {
        generator.finish_value(&.{ .diverges = diverges });
    }

    fn finish_forward(generator: *Generator) void {
        generator.frame_release(false);

        const frame = generator.scratch.frames.pop().?;

        generator.settle(&frame.plan, frame.node);
    }

    fn finish_keep(generator: *Generator) void {
        generator.frame_release(true);

        const frame = generator.scratch.frames.pop().?;

        generator.complete_value(&frame.plan, &.{}, frame.node);
    }

    fn finish_reference(generator: *Generator, diverges: bool, static_reference: StaticRef) void {
        generator.finish_value(&.{ .diverges = diverges, .static_reference = static_reference });
    }

    fn finish_value(generator: *Generator, value: *const Value) void {
        generator.frame_release(false);

        const frame = generator.scratch.frames.pop().?;

        generator.complete_value(&frame.plan, value, frame.node);
    }

    fn frame_release(generator: *Generator, keep: bool) void {
        const frame = generator.top();

        assert(generator.scratch.bindings.count() >= frame.mark_bindings);
        assert(generator.scratch.entries.count() >= frame.mark_entries);

        if (!keep) {
            generator.unbind_to(frame.mark_bindings);
            generator.entries_truncate(frame.mark_entries);
        }

        generator.scratch.gens.truncate(frame.mark_gens);
    }

    fn complete(generator: *Generator, plan: *const Plan) void {
        assert(plan.reachable == none or plan.reachable < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        generator.complete_value(plan, &.{}, none);
    }

    fn complete_value(
        generator: *Generator,
        plan: *const Plan,
        value: *const Value,
        source_node: u32,
    ) void {
        assert(plan.generate < generator.scratch.gens.count());
        assert(source_node == none or source_node < generator.input.tree.count());
        assert(value.instruction == none or value.static_reference == .none);

        const scope = &generator.scratch.gens.slice()[plan.generate];

        if (value.appended) scope.diverted = value.diverges;

        const passes = value.settled or scope.diverted or plan.result.passes();
        const referenced = plan.result.referenced() and !passes;

        generator.noreturn = value.diverges and passes;
        generator.static_reference = if (referenced) .none else value.static_reference;
        generator.instruction = if (passes)
            value.instruction
        else if (referenced)
            instruction_reference(value.instruction)
        else
            none;
        generator.settle(plan, source_node);
    }

    fn settle(generator: *Generator, plan: *const Plan, source_node: u32) void {
        assert(plan.reachable == none or plan.reachable < generator.input.tree.count());
        assert(source_node == none or source_node < generator.input.tree.count());

        if (plan.flags.mask) {
            generator.divert_end(plan.generate);
            generator.instruction = none;
            generator.noreturn = false;
            generator.static_reference = .none;
        }

        if (!generator.noreturn) return;
        if (plan.reachable == none) return;

        assert(source_node < generator.input.tree.count());

        const diverted = generator.regroup(.{ .node = source_node, .stop = plan.reachable });

        generator.report_node_notes(.unreachable_code, plan.reachable, &.{
            generator.note_node(.control_flow_diverted, diverted),
        });
    }

    fn divert_end(generator: *Generator, index: u32) void {
        assert(index < generator.scratch.gens.count());

        generator.scratch.gens.slice()[index].diverted = false;

        assert(!generator.generate_at(index).diverted);
    }

    fn divert_end_debug(generator: *Generator, index: u32) void {
        assert(index < generator.scratch.gens.count());

        if (generator.generate_at(index).comptime_scope) return;

        generator.divert_end(index);
    }

    fn regroup(generator: *const Generator, bounds: RegroupBounds) u32 {
        assert(bounds.node < generator.input.tree.count());
        assert(bounds.stop < generator.input.tree.count());

        var current = bounds.node;

        for (0..generator.input.tree.count()) |_| {
            const parent = generator.input.tree.at(current).parent;

            if (parent == bounds.stop) break;
            if (parent == current) break;
            if (generator.kind_of(parent) != .grouped_expression) break;

            current = parent;
        }

        return current;
    }

    fn fail(generator: *Generator, kind: CompileErrorKind, span: Span) void {
        assert(span.end() <= generator.input.source.len);

        generator.report(kind, span);
        generator.abort();
    }

    fn fail_detail(
        generator: *Generator,
        kind: CompileErrorKind,
        span: Span,
        detail: Detail,
    ) void {
        assert(span.end() <= generator.input.source.len);

        generator.report_entry(kind, .{ .main = span.offset, .span = span }, detail);
        generator.abort();
    }

    fn abort(generator: *Generator) void {
        var remaining = generator.scratch.frames.count();

        assert(remaining > 0);

        while (remaining > 0) : (remaining -= 1) {
            const frame = generator.scratch.frames.pop().?;

            generator.unbind_to(frame.mark_bindings);
            generator.entries_truncate(frame.mark_entries);
            generator.scratch.gens.truncate(frame.mark_gens);

            if (frame.flags.boundary) break;
        }

        generator.instruction = none;
        generator.noreturn = false;
        generator.static_reference = .none;
    }

    fn entries_truncate(generator: *Generator, mark: u32) void {
        assert(mark <= generator.scratch.entries.count());

        generator.scratch.entries.truncate(mark);

        if (generator.capture_root != none) {
            if (mark <= generator.capture_root) generator.captures_clear();
        }
    }

    fn halt(generator: *Generator, completion: Completion) void {
        assert(completion != .complete);

        if (generator.completion == .complete) generator.completion = completion;
    }

    fn note_token(generator: *const Generator, kind: NoteKind, token: u32) Note {
        assert(token < generator.input.tokens.len);

        const span = generator.span_token(token);

        return .{ .kind = kind, .main = span.offset, .span = span };
    }

    fn note_node(generator: *const Generator, kind: NoteKind, node: u32) Note {
        assert(node < generator.input.tree.count());

        const where = generator.node_error_span(node);

        return .{ .kind = kind, .main = where.main, .span = where.span };
    }

    fn note_push(generator: *Generator, note: Note) bool {
        assert(note.span.end() <= generator.input.source.len);
        assert(note.span.offset <= note.main);
        assert(note.main <= note.span.end());

        if (generator.notes.full()) {
            generator.scratch.notes_truncated = true;

            return false;
        }

        generator.notes.push(note);

        return true;
    }

    fn report_entry(
        generator: *Generator,
        kind: CompileErrorKind,
        where: ErrorSpan,
        detail: Detail,
    ) void {
        assert(where.span.end() <= generator.input.source.len);

        generator.report_entry_notes(kind, where, detail, &.{});
    }

    fn report_entry_notes(
        generator: *Generator,
        kind: CompileErrorKind,
        where: ErrorSpan,
        detail: Detail,
        attached: []const Note,
    ) void {
        assert(where.span.end() <= generator.input.source.len);
        assert(where.span.offset <= where.main);
        assert(where.main <= where.span.end());
        assert(attached.len <= std.math.maxInt(u16));

        if (generator.completion != .complete) return;
        if (generator.errors.full()) return generator.halt(.errors_full);

        const note_start = generator.notes.count();
        var pushed: u16 = 0;

        for (attached) |note| {
            if (pushed == std.math.maxInt(u16)) break;
            if (!generator.note_push(note)) break;

            pushed += 1;
        }

        generator.errors.push(.{
            .detail = detail,
            .kind = kind,
            .main = where.main,
            .note_count = pushed,
            .note_start = note_start,
            .span = where.span,
        });
    }

    fn report_entry_ranged(
        generator: *Generator,
        kind: CompileErrorKind,
        where: ErrorSpan,
        detail: Detail,
        note_start: u32,
        note_count: u16,
    ) void {
        assert(where.span.end() <= generator.input.source.len);
        assert(where.span.offset <= where.main);
        assert(where.main <= where.span.end());
        assert(note_start <= generator.notes.count());
        assert(note_count <= generator.notes.count() - note_start);

        if (generator.completion != .complete) return;

        if (generator.errors.full()) {
            generator.notes.truncate(note_start);
            return generator.halt(.errors_full);
        }

        generator.errors.push(.{
            .detail = detail,
            .kind = kind,
            .main = where.main,
            .note_count = note_count,
            .note_start = note_start,
            .span = where.span,
        });
    }

    fn report(generator: *Generator, kind: CompileErrorKind, span: Span) void {
        assert(span.end() <= generator.input.source.len);

        generator.report_entry(kind, .{ .main = span.offset, .span = span }, .none);
    }

    fn report_token(generator: *Generator, kind: CompileErrorKind, token: u32) void {
        assert(token < generator.input.tokens.len);

        generator.report(kind, generator.span_token(token));
    }

    fn report_token_notes(
        generator: *Generator,
        kind: CompileErrorKind,
        token: u32,
        attached: []const Note,
    ) void {
        assert(token < generator.input.tokens.len);
        assert(attached.len > 0);

        const span = generator.span_token(token);

        generator.report_entry_notes(kind, .{ .main = span.offset, .span = span }, .none, attached);
    }

    fn report_node(generator: *Generator, kind: CompileErrorKind, node: u32) void {
        assert(node < generator.input.tree.count());

        generator.report_entry(kind, generator.node_error_span(node), .none);
    }

    fn report_node_notes(
        generator: *Generator,
        kind: CompileErrorKind,
        node: u32,
        attached: []const Note,
    ) void {
        assert(node < generator.input.tree.count());
        assert(attached.len > 0);

        generator.report_entry_notes(kind, generator.node_error_span(node), .none, attached);
    }

    fn fail_token(generator: *Generator, kind: CompileErrorKind, token: u32) void {
        assert(token < generator.input.tokens.len);

        generator.fail(kind, generator.span_token(token));
    }

    fn fail_token_notes(
        generator: *Generator,
        kind: CompileErrorKind,
        token: u32,
        attached: []const Note,
    ) void {
        assert(token < generator.input.tokens.len);
        assert(attached.len > 0);

        generator.report_token_notes(kind, token, attached);
        generator.abort();
    }

    fn fail_token_detail(
        generator: *Generator,
        kind: CompileErrorKind,
        token: u32,
        detail: Detail,
    ) void {
        assert(token < generator.input.tokens.len);

        generator.fail_detail(kind, generator.span_token(token), detail);
    }

    fn fail_node(generator: *Generator, kind: CompileErrorKind, node: u32) void {
        assert(node < generator.input.tree.count());

        generator.report_entry(kind, generator.node_error_span(node), .none);
        generator.abort();
    }

    fn fail_node_notes(
        generator: *Generator,
        kind: CompileErrorKind,
        node: u32,
        attached: []const Note,
    ) void {
        assert(node < generator.input.tree.count());
        assert(attached.len > 0);

        generator.report_entry_notes(kind, generator.node_error_span(node), .none, attached);
        generator.abort();
    }

    fn fail_node_detail(
        generator: *Generator,
        kind: CompileErrorKind,
        node: u32,
        detail: Detail,
    ) void {
        assert(node < generator.input.tree.count());

        generator.report_entry(kind, generator.node_error_span(node), detail);
        generator.abort();
    }

    fn fail_node_detail_notes(
        generator: *Generator,
        kind: CompileErrorKind,
        node: u32,
        detail: Detail,
        attached: []const Note,
    ) void {
        assert(node < generator.input.tree.count());
        assert(attached.len > 0);

        generator.report_entry_notes(kind, generator.node_error_span(node), detail, attached);
        generator.abort();
    }

    fn span_token(generator: *const Generator, token: u32) Span {
        assert(token < generator.input.tokens.len);

        const held = generator.input.tokens[token];

        return .{ .offset = held.offset, .length = held.length };
    }

    fn root_main_token(generator: *const Generator) u32 {
        assert(generator.input.tokens.len > 0);

        for (generator.input.raw, 0..) |kind, index| {
            if (kind != .comment) return @intCast(index);
        }

        return 0;
    }

    fn node_error_span(generator: *const Generator, node: u32) ErrorSpan {
        assert(node < generator.input.tree.count());

        if (generator.kind_of(node) == .root) {
            const first = generator.root_main_token();
            const held = generator.input.tokens[first];

            return .{
                .main = held.offset,
                .span = .{ .length = held.length, .offset = held.offset },
            };
        }

        const first = generator.node_token_first(node);
        const last = generator.node_token_last(node);
        const main = generator.main_token(node);

        assert(first <= main);
        assert(main <= last);

        var head = first;
        var tail = last;

        if (generator.tokens_same_line(.{ .first = first, .second = last })) {
            head = first;
            tail = last;
        } else if (generator.tokens_same_line(.{ .first = first, .second = main })) {
            tail = main;
        } else if (generator.tokens_same_line(.{ .first = main, .second = last })) {
            head = main;
        } else {
            head = main;
            tail = main;
        }

        const head_token = generator.input.tokens[head];
        const tail_token = generator.input.tokens[tail];
        const main_offset = generator.input.tokens[main].offset;
        const span = Span.between(.{
            .start = head_token.offset,
            .stop = tail_token.offset + tail_token.length,
        });

        assert(span.offset <= main_offset);
        assert(main_offset <= span.end());

        return .{ .main = main_offset, .span = span };
    }

    fn tokens_same_line(
        generator: *const Generator,
        pair: struct { first: u32, second: u32 },
    ) bool {
        assert(pair.first <= pair.second);
        assert(pair.second < generator.input.tokens.len);

        const head = generator.input.tokens[pair.first].offset;
        const tail = generator.input.tokens[pair.second].offset;

        assert(head <= tail);
        assert(tail <= generator.input.source.len);

        return std.mem.findScalar(u8, generator.input.source[head..tail], '\n') == null;
    }

    fn span_offset(generator: *const Generator, token: u32, offset: u64) Span {
        assert(token < generator.input.tokens.len);
        assert(offset <= generator.input.tokens[token].length);

        const held = generator.input.tokens[token];
        const position = held.offset + @as(u32, @intCast(offset));
        const end = held.offset + held.length;

        assert(position <= end);

        return .between(.{ .start = position, .stop = end });
    }

    fn token_text(generator: *const Generator, token: u32) []const u8 {
        assert(token < generator.input.tokens.len);

        const held = generator.input.tokens[token];
        const text = generator.input.source[held.offset..][0..held.length];

        assert(text.len == held.length);

        return text;
    }

    fn token_kind(generator: *const Generator, token: u32) Kind {
        assert(token < generator.input.raw.len);

        return generator.input.raw[token];
    }

    fn token_next(generator: *const Generator, token: u32) u32 {
        assert(token < generator.input.raw.len);

        var position = token + 1;

        while (position < generator.input.raw.len) : (position += 1) {
            if (is_trivia(generator.input.raw[position])) continue;

            assert(position > token);

            return position;
        }

        return none;
    }

    fn token_previous(generator: *const Generator, token: u32) u32 {
        assert(token <= generator.input.raw.len);

        var position = token;

        while (position > 0) {
            position -= 1;

            if (!is_trivia(generator.input.raw[position])) return position;
        }

        return none;
    }

    fn token_is(generator: *const Generator, token: u32, kind: Kind) bool {
        if (token == none) return false;

        assert(token < generator.input.raw.len);

        return generator.input.raw[token] == kind;
    }

    fn kind_of(generator: *const Generator, node: u32) Kind {
        assert(node != none);

        return generator.input.tree.kind_at(node);
    }

    fn child_first(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        return generator.input.tree.at(node).child_first;
    }

    fn sibling_next(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        return generator.input.tree.at(node).sibling_next;
    }

    fn child_count(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        var count: u32 = 0;
        var child = generator.child_first(node);

        while (child != none) : (child = generator.sibling_next(child)) {
            count += 1;

            assert(count <= generator.input.tree.count());
        }

        return count;
    }

    fn items_of(generator: *const Generator, node: u32) Items {
        assert(node < generator.input.tree.count());

        const held = generator.input.tree.at(node);

        assert(held.token_start <= held.token_end);

        return .{
            .child = held.child_first,
            .raw = generator.input.raw,
            .token = held.token_start,
            .token_end = held.token_end,
            .tree = generator.input.tree,
        };
    }

    fn own_token(generator: *const Generator, node: u32, kind: Kind) u32 {
        assert(node < generator.input.tree.count());

        var items = generator.items_of(node);

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .token => |token| if (generator.input.raw[token] == kind) return token,
                .node => {},
            }
        }

        return none;
    }

    fn own_token_first(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        var items = generator.items_of(node);

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .token => |token| return token,
                .node => {},
            }
        }

        return none;
    }

    fn own_token_after(generator: *const Generator, node: u32, kind: Kind) u32 {
        assert(node < generator.input.tree.count());

        const token = generator.own_token(node, kind);

        if (token == none) return none;

        return generator.token_next(token);
    }

    fn main_token(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        var current = node;
        var depth: u32 = 0;

        while (depth < generator.input.tree.count()) : (depth += 1) {
            const token = generator.main_token_own(current);

            if (token != none) return token;

            const child = generator.child_first(current);

            if (child == none) break;

            current = child;
        }

        return generator.node_token_first(node);
    }

    fn main_token_own(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const held = generator.input.tree.at(node);

        return switch (held.kind) {
            .var_decl => generator.own_token_mutability(node),
            .fn_decl => generator.own_token(held.child_first, .fn_keyword),
            .fn_proto => generator.own_token(node, .fn_keyword),
            .container_decl => generator.own_token_container(node),
            .tagged_union => generator.own_token(node, .union_keyword),
            .container_field => generator.field_main_token(node),
            .@"while" => generator.own_token(node, .while_keyword),
            .@"for" => generator.own_token(node, .for_keyword),
            .@"if" => generator.own_token(node, .if_keyword),
            .@"switch" => generator.own_token_first(node),
            .block,
            .struct_init,
            .struct_init_dot,
            .array_init,
            .array_init_dot,
            => generator.own_token(node, .brace_open),
            .assign_destructure => generator.own_token(node, .equal),
            .switch_case => generator.own_token(node, .arrow),
            .enum_literal, .asm_output, .asm_input => generator.own_token(node, .identifier),
            .error_value => generator.own_token(node, .error_keyword),
            else => generator.own_token_first(node),
        };
    }

    fn own_token_mutability(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const constant = generator.own_token(node, .const_keyword);

        if (constant != none) return constant;

        return generator.own_token(node, .var_keyword);
    }

    fn own_token_container(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        var items = generator.items_of(node);

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .token => |token| switch (generator.input.raw[token]) {
                    .struct_keyword, .enum_keyword, .union_keyword, .opaque_keyword => return token,
                    else => {},
                },
                .node => {},
            }
        }

        return none;
    }

    fn field_main_token(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const name = generator.own_token(node, .identifier);

        if (name != none) return name;

        const child = generator.child_first(node);

        if (child == none) return none;

        return generator.node_token_first(child);
    }

    fn ungroup(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        var current = node;
        var depth: u32 = 0;

        while (depth < generator.input.tree.count()) : (depth += 1) {
            if (generator.kind_of(current) != .grouped_expression) return current;

            const child = generator.child_first(current);

            if (child == none) return current;

            current = child;
        }

        return current;
    }

    fn generate_push(generator: *Generator, scope: Gen) ?u32 {
        assert(scope.comptime_scope or generator.scratch.gens.count() > 0);

        if (generator.scratch.gens.full()) {
            generator.halt(.frames_full);
            return null;
        }

        const index = generator.scratch.gens.count();
        var held = scope;

        held.diverted = false;
        generator.scratch.gens.push(held);

        assert(generator.scratch.gens.count() == index + 1);

        return index;
    }

    fn generate_child(generator: *Generator, scope: Gen) ?u32 {
        assert(scope._ == 0);

        const frame = generator.top();

        assert(generator.scratch.gens.count() >= frame.gens_base);
        assert(frame.gens_base <= generate_count_max);

        generator.scratch.gens.truncate(frame.gens_base);

        return generator.generate_push(scope);
    }

    fn generate_keep(generator: *Generator, scope: Gen) ?u32 {
        assert(scope._ == 0);

        const index = generator.generate_child(scope) orelse return null;

        generator.top().gens_base = generator.scratch.gens.count();

        assert(generator.top().gens_base == index + 1);
        assert(index < generate_count_max);

        return index;
    }

    fn generate_at(generator: *const Generator, index: u32) Gen {
        assert(index < generator.scratch.gens.count());

        return generator.scratch.gens.const_slice()[index];
    }

    fn entry_push(generator: *Generator, entry: *const Entry) ?u32 {
        assert(entry.parent == none or entry.parent < generator.scratch.entries.count());

        if (generator.scratch.entries.full()) {
            generator.halt(.entries_full);
            return null;
        }

        const index = generator.scratch.entries.count();

        generator.scratch.entries.push(entry.*);

        return index;
    }

    fn entry_at(generator: *Generator, index: u32) *Entry {
        assert(index < generator.scratch.entries.count());

        return &generator.scratch.entries.slice()[index];
    }

    fn namespaces_of(generator: *Generator, enclosing: u32) u16 {
        assert(enclosing == none or enclosing < generator.scratch.entries.count());

        if (enclosing == none) return 0;

        return generator.entry_at(enclosing).namespaces;
    }

    fn generate_entry(generator: *Generator, plan: *const Plan, label: u32, result: Result) ?u32 {
        assert(label == none or generator.token_is(label, .identifier));
        assert(plan.generate < generator.scratch.gens.count());
        assert(result.location != .destructure or result.owner != none);

        return generator.entry_push(&.{
            .data = label,
            .depth = plan.depth + 1,
            .detail = .{
                .generate = .{
                    .location = result.location,
                    .owner = result.owner,
                    .purpose = result.purpose,
                    .target = .none,
                },
            },
            .flags = .{},
            .namespaces = generator.namespaces_of(plan.enclosing),
            .parent = plan.enclosing,
            .tag = .generate,
        });
    }

    fn local_push(
        generator: *Generator,
        plan: *const Plan,
        token: u32,
        category: Category,
        tag: EntryTag,
    ) ?u32 {
        assert(tag == .local_value or tag == .local_pointer or tag == .local_noreturn);
        assert(generator.token_is(token, .identifier));
        assert(plan.generate < generator.scratch.gens.count());

        const index = generator.entry_push(&.{
            .data = token,
            .depth = plan.depth,
            .detail = .{
                .local = .{
                    .discarded = none,
                    .instruction = generator.instruction_next,
                    .used = none,
                },
            },
            .flags = .{ .category = category },
            .namespaces = generator.namespaces_of(plan.enclosing),
            .parent = plan.enclosing,
            .tag = tag,
        }) orelse return null;

        if (generator.instruction_next >= instruction_static_base - instruction_stride) {
            generator.halt(.bindings_full);
            return null;
        }

        generator.instruction_next += instruction_stride;

        _ = generator.bind(.binding, .{ .owner = index, .token = token }) orelse return null;

        return index;
    }

    fn locals_check(generator: *Generator, base: u32) void {
        var index = generator.scratch.entries.count();

        assert(base <= index);

        while (index > base) {
            index -= 1;

            const entry = generator.entry_at(index);

            switch (entry.tag) {
                .local_noreturn, .local_pointer, .local_value => generator.local_check(entry),
                .generate, .namespace => {},
            }
        }
    }

    fn local_check(generator: *Generator, entry: *const Entry) void {
        assert(
            entry.tag == .local_value or
                entry.tag == .local_pointer or
                entry.tag == .local_noreturn,
        );

        const local = entry.detail.local;
        const discarded = local.discarded != none;
        const variable = entry.tag == .local_pointer and entry.flags.category == .local_variable;

        if (entry.flags.used) {
            if (discarded) {
                assert(local.used < generator.input.tokens.len);

                const kind: CompileErrorKind = .{ .discard_pointless = entry.flags.category };

                generator.report_token_notes(kind, local.discarded, &.{
                    generator.note_token(.used_here, local.used),
                });
            }
        } else {
            if (!discarded) {
                const kind: CompileErrorKind = .{ .local_unused = entry.flags.category };

                return generator.report_token(kind, entry.data);
            }
        }

        if (variable) {
            if (!entry.flags.lvalue) {
                generator.report_token_notes(.local_never_mutated, entry.data, &.{
                    generator.note_token(.consider_const, entry.data),
                });
            }
        }
    }

    fn locals_release(generator: *Generator, mark: ScopeMark) void {
        assert(mark.entry_base <= generator.scratch.entries.count());
        assert(mark.binding_base <= generator.scratch.bindings.count());

        generator.unbind_to(mark.binding_base);
        generator.entries_truncate(mark.entry_base);
    }

    fn visit(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const frame = generator.top();
        const keep = @max(frame.gens_base, plan.generate + 1);

        if (generator.scratch.gens.count() > keep) generator.scratch.gens.truncate(keep);

        switch (plan.mode) {
            .body => generator.visit_body(node, plan),
            .comptime_expression => generator.visit_comptime(node, plan),
            .expression => generator.visit_expression(node, plan),
            .lvalue => generator.visit_lvalue(node, plan),
        }
    }

    fn plan_child(generator: *const Generator, plan: *const Plan) Plan {
        assert(plan.generate < generator.scratch.gens.count());

        return .{
            .depth = plan.depth,
            .enclosing = plan.enclosing,
            .generate = plan.generate,
            .head = plan.head,
            .reachable = none,
            .result = .of(.none),
            .flags = .{},
            .mode = .expression,
        };
    }

    fn name_hash(generator: *const Generator, space: Space, token: u32) u32 {
        assert(token < generator.input.tokens.len);

        var decoder: Decoder = .init(generator.token_text(token));
        var hash: u32 = 0x811c9dc5 ^ @as(u32, @backingInt(space));
        var count: u32 = 0;

        while (decoder.next()) |byte| : (count += 1) {
            assert(count <= generator.input.source.len);

            hash = (hash ^ byte) *% 0x01000193;
        }

        assert(count > 0 or hash == 0x811c9dc5 ^ @as(u32, @backingInt(space)));

        return hash;
    }

    fn names_equal(generator: *const Generator, pair: struct { first: u32, second: u32 }) bool {
        assert(pair.first < generator.input.tokens.len);
        assert(pair.second < generator.input.tokens.len);

        var left: Decoder = .init(generator.token_text(pair.first));
        var right: Decoder = .init(generator.token_text(pair.second));
        var count: u32 = 0;

        while (count <= generator.input.source.len) : (count += 1) {
            const byte_left = left.next() orelse return right.next() == null;
            const byte_right = right.next() orelse return false;

            if (byte_left != byte_right) return false;
        }

        return false;
    }

    fn bind(generator: *Generator, space: Space, target: BindingTarget) ?Bound {
        assert(target.token < generator.input.tokens.len);
        assert(target.owner == none or target.owner < generator.scratch.entries.count());

        if (generator.scratch.bindings.full()) {
            generator.halt(.bindings_full);
            return null;
        }

        const hash = generator.name_hash(space, target.token);
        const slot_index = generator.slot_find(space, .{ .hash = hash, .token = target.token });
        const slot = &generator.scratch.slots[slot_index];
        const existing = slot.top != none;
        const binding_index = generator.scratch.bindings.count();

        generator.scratch.bindings.push(.{
            .owner = target.owner,
            .previous = slot.top,
            .slot = slot_index,
            .token = target.token,
        });

        if (existing) {
            slot.top = binding_index;
        } else {
            slot.* = .{
                .duplicate = false,
                .hash = hash,
                .space = space,
                .token = target.token,
                .top = binding_index,
            };
        }

        return .{ .existing = existing, .slot = slot_index };
    }

    fn slot_find(generator: *const Generator, space: Space, query: SlotLookup) u32 {
        assert(query.token < generator.input.tokens.len);
        assert(query.hash == generator.name_hash(space, query.token));

        const slots = generator.scratch.slots;
        const mask: u32 = @intCast(slots.len - 1);
        var index = query.hash & mask;
        var probes: u32 = 0;

        assert(std.math.isPowerOfTwo(slots.len));

        while (probes < slots.len) : (probes += 1) {
            assert(index < slots.len);

            const slot = slots[index];

            if (slot.top == none) return index;

            const same = slot.hash == query.hash and slot.space == space;

            if (same) {
                if (generator.names_equal(.{ .first = slot.token, .second = query.token })) {
                    return index;
                }
            }

            index = (index + 1) & mask;
        }

        unreachable;
    }

    fn lookup(generator: *const Generator, space: Space, token: u32) u32 {
        assert(token < generator.input.tokens.len);

        const hash = generator.name_hash(space, token);
        const slot_index = generator.slot_find(space, .{ .hash = hash, .token = token });
        const binding = generator.scratch.slots[slot_index].top;

        assert(binding == none or binding < generator.scratch.bindings.count());

        return binding;
    }

    fn unbind_to(generator: *Generator, count: u32) void {
        assert(count <= generator.scratch.bindings.count());

        while (generator.scratch.bindings.count() > count) {
            const index = generator.scratch.bindings.count() - 1;
            const binding = generator.scratch.bindings.pop().?;
            const slot = &generator.scratch.slots[binding.slot];

            assert(slot.top == index);

            if (binding.previous == none) {
                slot.* = slot_empty;
            } else {
                slot.top = binding.previous;
            }
        }
    }

    fn visible(generator: *Generator, bounds: struct { binding: u32, head: u32 }) bool {
        assert(bounds.binding < generator.scratch.bindings.count());
        assert(bounds.head == none or bounds.head < generator.scratch.entries.count());

        const owner = generator.scratch.bindings.const_slice()[bounds.binding].owner;

        if (owner == none) return false;
        if (bounds.head == none) return false;
        if (owner > bounds.head) return false;

        return !generator.entry_at(owner).flags.hidden;
    }

    fn binding_previous(generator: *const Generator, binding: u32) u32 {
        assert(binding < generator.scratch.bindings.count());

        return generator.scratch.bindings.const_slice()[binding].previous;
    }

    fn binding_owner(generator: *const Generator, binding: u32) u32 {
        assert(binding < generator.scratch.bindings.count());

        return generator.scratch.bindings.const_slice()[binding].owner;
    }

    fn identifier_valid(generator: *Generator, token: u32) bool {
        assert(token < generator.input.tokens.len);

        const text = generator.token_text(token);

        assert(text.len > 0);

        if (text[0] != '@') return true;

        const scanned = literal_scan(text[1..]);

        if (scanned.failure) |failure| {
            generator.fail(failure.kind, generator.span_offset(token, 1 + failure.index));
            return false;
        }

        if (scanned.has_null) {
            generator.fail_token(.identifier_null, token);
            return false;
        }

        if (scanned.length == 0) {
            generator.fail_token(.identifier_empty, token);
            return false;
        }

        return true;
    }

    fn string_scan(generator: *Generator, token: u32) ?Literal {
        assert(token < generator.input.tokens.len);

        const text = generator.token_text(token);

        assert(text.len > 0);

        if (text[0] != '"') return .{ .failure = null, .has_null = false, .length = 1 };

        const scanned = literal_scan(text);

        if (scanned.failure) |failure| {
            generator.fail(failure.kind, generator.span_offset(token, failure.index));
            return null;
        }

        return scanned;
    }

    fn names_equal_checked(generator: *Generator, pair: TokenPair) ?bool {
        if (!generator.identifier_valid(pair.first)) return null;
        if (!generator.identifier_valid(pair.second)) return null;

        return generator.names_equal(.{ .first = pair.first, .second = pair.second });
    }

    fn shadow_check(
        generator: *Generator,
        target: TokenHead,
        category: Category,
        depth: u16,
    ) bool {
        assert(generator.token_is(target.token, .identifier));
        assert(target.head == none or target.head < generator.scratch.entries.count());

        if (is_primitive(generator.token_text(target.token))) {
            generator.fail_token_notes(.primitive_shadow, target.token, &.{
                generator.note_token(.consider_quoted_identifier, target.token),
            });
            return false;
        }

        var binding = generator.lookup(.binding, target.token);

        for (0..generator.scratch.bindings.count()) |_| {
            if (binding == none) break;

            const current = binding;

            binding = generator.binding_previous(current);

            if (!generator.visible(.{ .binding = current, .head = target.head })) continue;

            const owner_index = generator.binding_owner(current);
            const owner = generator.entry_at(owner_index).*;

            if (owner.tag == .namespace) {
                const declaration = generator.declaration_node_of(.{
                    .binding = current,
                    .namespace = owner_index,
                });

                generator.fail_token_notes(.{ .shadows_declaration = category }, target.token, &.{
                    generator.note_node(.declared_here, declaration),
                });
                return false;
            }

            const note = generator.note_token(.declaration_previous, owner.data);

            if (depth > owner.depth) {
                const shadow: Shadow = .{
                    .category = category,
                    .previous = owner.flags.category,
                };

                generator.fail_token_notes(.{ .shadows_outer = shadow }, target.token, &.{note});
            } else {
                const kind: CompileErrorKind = .{ .redeclaration = owner.flags.category };

                generator.fail_token_notes(kind, target.token, &.{note});
            }

            return false;
        }

        return true;
    }

    fn captures_clear(generator: *Generator) void {
        const slots = generator.scratch.capture_slots;

        assert(std.math.isPowerOfTwo(slots.len));

        for (generator.scratch.captures.const_slice()) |capture| {
            assert(capture.slot < slots.len);

            slots[capture.slot] = none;
        }

        generator.scratch.captures.clear();

        generator.capture_root = none;

        assert(generator.scratch.captures.empty());
    }

    fn capture_slot_find(generator: *const Generator, key: CaptureKey) u32 {
        assert(key.namespace < none);
        assert(key.data < none);

        const slots = generator.scratch.capture_slots;
        const captures = generator.scratch.captures.const_slice();
        const mask: u32 = @intCast(slots.len - 1);
        var index = capture_slot_start(key, mask);

        assert(std.math.isPowerOfTwo(slots.len));
        assert(generator.scratch.captures.count() < slots.len);

        for (0..slots.len) |_| {
            const held = slots[index];

            if (held == none) return index;

            const capture = captures[held];
            const same = capture.namespace == key.namespace and
                capture.kind == key.kind and
                capture.data == key.data;

            if (same) return index;

            index = (index + 1) & mask;
        }

        unreachable;
    }

    fn capture_put(
        generator: *Generator,
        target: CaptureTarget,
        kind: CaptureKind,
        source: CaptureSource,
    ) ?u16 {
        assert(target.entry_index < generator.scratch.entries.count());
        assert(target.data < none);
        assert(target.reference_node < generator.input.tree.count());
        assert(source != .token or source.token < generator.input.tokens.len);

        const entry = generator.entry_at(target.entry_index);

        assert(entry.tag == .namespace);

        const key: CaptureKey = .{
            .data = target.data,
            .kind = kind,
            .namespace = entry.detail.namespace.id,
        };
        const slot_index = generator.capture_slot_find(key);
        const held = generator.scratch.capture_slots[slot_index];

        if (held != none) return generator.scratch.captures.const_slice()[held].index;

        const count = entry.detail.namespace.captures;

        if (count >= namespace_capture_count_max) {
            const limit: CaptureLimit = .{
                .namespace_node = entry.data,
                .reference_node = target.reference_node,
            };

            generator.fail_capture_limit(limit, source);
            return null;
        }

        if (generator.scratch.captures.full()) {
            generator.halt(.bindings_full);
            return null;
        }

        const index = generator.scratch.captures.count();
        const captured: u16 = @intCast(count);

        generator.scratch.captures.push(.{
            .data = target.data,
            .index = captured,
            .kind = kind,
            .namespace = key.namespace,
            .slot = slot_index,
        });
        generator.scratch.capture_slots[slot_index] = index;
        entry.detail.namespace.captures = count + 1;

        if (generator.capture_root == none) {
            generator.capture_root = target.entry_index;
        } else if (target.entry_index < generator.capture_root) {
            generator.capture_root = target.entry_index;
        } else {}

        assert(captured < namespace_capture_count_max);

        return captured;
    }

    fn fail_capture_limit(
        generator: *Generator,
        limit: CaptureLimit,
        source: CaptureSource,
    ) void {
        assert(limit.namespace_node < generator.input.tree.count());
        assert(limit.reference_node < generator.input.tree.count());
        assert(source != .token or source.token < generator.input.tokens.len);

        const captured = switch (source) {
            .declaration => |declaration| generator.note_node(
                .captured_value_here,
                generator.declaration_node_of(declaration),
            ),
            .token => |token| generator.note_token(.captured_value_here, token),
        };

        generator.fail_node_notes(.namespace_capture_count, limit.namespace_node, &.{
            captured,
            generator.note_node(.value_used_here, limit.reference_node),
        });
    }

    fn tunnel(
        generator: *Generator,
        target: TunnelTarget,
        kind: CaptureKind,
        source: CaptureSource,
    ) bool {
        assert(target.crossed > 0);
        assert(target.crossed <= frame_count_max);
        assert(target.enclosing < generator.scratch.entries.count());
        assert(target.data < none);
        assert(target.reference_node < generator.input.tree.count());
        assert(source != .token or source.token < generator.input.tokens.len);

        var namespaces: [frame_count_max]u32 = undefined;
        var found: u32 = 0;
        var current = target.enclosing;

        for (0..generator.scratch.entries.count()) |_| {
            if (current == none) break;

            const entry = generator.entry_at(current).*;

            if (entry.tag == .namespace) {
                namespaces[found] = current;
                found += 1;

                if (found == target.crossed) break;
            }

            current = entry.parent;
        }

        assert(found == target.crossed);

        var capture_kind = kind;
        var capture_data = target.data;
        var remaining = target.crossed;

        while (remaining > 0) : (remaining -= 1) {
            const capture: CaptureTarget = .{
                .data = capture_data,
                .entry_index = namespaces[remaining - 1],
                .reference_node = target.reference_node,
            };
            const index = generator.capture_put(capture, capture_kind, source) orelse return false;

            capture_kind = .nested;
            capture_data = index;
        }

        return true;
    }

    fn declaration_node_of(generator: *const Generator, key: DeclarationKey) u32 {
        assert(key.namespace < generator.scratch.entries.count());
        assert(key.binding < generator.scratch.bindings.count());

        const entry = generator.scratch.entries.const_slice()[key.namespace];

        assert(entry.tag == .namespace);

        const target = generator.scratch.bindings.const_slice()[key.binding].token;
        const shape = generator.container_shape(entry.data);
        var member = generator.container_members(entry.data, shape);

        while (member != none) : (member = generator.sibling_next(member)) {
            const name = generator.member_name(member, false);

            if (name.space != .member) continue;
            if (name.field) continue;
            if (name.token == target) return member;
        }

        unreachable;
    }

    fn outermost_namespace_of(generator: *const Generator, span: NamespaceSpan) u32 {
        assert(span.crossed > 0);
        assert(span.enclosing < generator.scratch.entries.count());

        const entries = generator.scratch.entries.const_slice();
        var current = span.enclosing;
        var found: u32 = 0;

        for (0..entries.len) |_| {
            if (current == none) break;

            const entry = entries[current];

            if (entry.tag == .namespace) {
                found += 1;

                if (found == span.crossed) return entry.data;
            }

            current = entry.parent;
        }

        unreachable;
    }

    fn defer_node_of(generator: *const Generator, enclosing: u32) u32 {
        assert(enclosing < generator.scratch.entries.count());

        const entries = generator.scratch.entries.const_slice();
        var index = enclosing;

        for (0..entries.len) |_| {
            if (index == none) break;

            const entry = entries[index];

            assert(entry.tag != .namespace);

            if (entry.flags.defer_current) return entry.detail.generate.owner;

            index = entry.parent;
        }

        unreachable;
    }

    fn enclosing_frame_node(generator: *const Generator, procedure: Procedure) u32 {
        const frames = generator.scratch.frames.const_slice();

        assert(frames.len >= 2);

        var index = frames.len - 1;

        while (index > 0) {
            index -= 1;

            if (frames[index].procedure == procedure) return frames[index].node;
        }

        unreachable;
    }

    fn resolve(generator: *Generator, query: ResolveQuery) Resolution {
        assert(query.token < generator.input.tokens.len);
        assert(query.head == none or query.head < generator.scratch.entries.count());
        assert(query.enclosing == none or query.enclosing < generator.scratch.entries.count());

        var binding = generator.lookup(.binding, query.token);
        var declaration_binding = none;
        var declaration_crossed: u32 = 0;
        var declaration_entry = none;

        for (0..generator.scratch.bindings.count()) |_| {
            if (binding == none) break;

            const current = binding;

            binding = generator.binding_previous(current);

            if (!generator.visible(.{ .binding = current, .head = query.head })) continue;

            const owner_index = generator.binding_owner(current);
            const owner = generator.entry_at(owner_index).*;
            const namespaces = generator.namespaces_of(query.enclosing);

            assert(namespaces >= owner.namespaces);

            if (owner.tag == .namespace) {
                if (declaration_entry != none) {
                    return .{
                        .binding = declaration_binding,
                        .crossed = 0,
                        .entry = declaration_entry,
                        .kind = .ambiguous,
                        .other_binding = current,
                        .other_entry = owner_index,
                    };
                }

                declaration_binding = current;
                declaration_crossed = namespaces - owner.namespaces;
                declaration_entry = owner_index;
                continue;
            }

            return .{
                .binding = current,
                .crossed = namespaces - owner.namespaces,
                .entry = owner_index,
                .kind = .local,
            };
        }

        if (declaration_entry != none) {
            return .{
                .binding = declaration_binding,
                .crossed = declaration_crossed,
                .entry = declaration_entry,
                .kind = .declaration,
            };
        }

        return .{ .binding = none, .crossed = 0, .entry = none, .kind = .undeclared };
    }

    fn reference(
        generator: *Generator,
        site: NodeToken,
        plan: *const Plan,
    ) ?Value {
        assert(site.node < generator.input.tree.count());
        assert(generator.token_is(site.token, .identifier));
        assert(plan.generate < generator.scratch.gens.count());

        const resolution = generator.resolve(.{
            .enclosing = plan.enclosing,
            .head = plan.head,
            .token = site.token,
        });

        switch (resolution.kind) {
            .ambiguous => {
                const first = generator.declaration_node_of(.{
                    .binding = resolution.binding,
                    .namespace = resolution.entry,
                });
                const second = generator.declaration_node_of(.{
                    .binding = resolution.other_binding,
                    .namespace = resolution.other_entry,
                });

                generator.fail_node_notes(.reference_ambiguous, site.node, &.{
                    generator.note_node(.declared_here, first),
                    generator.note_node(.also_declared_here, second),
                });
                return null;
            },
            .undeclared => {
                generator.fail_node_detail(
                    .identifier_undeclared,
                    site.node,
                    .{ .span = generator.span_token(site.token) },
                );
                return null;
            },
            .declaration => return generator.reference_declaration(site.node, plan, &resolution),
            .local => {},
        }

        return generator.reference_local(site, plan, &resolution);
    }

    fn reference_declaration(
        generator: *Generator,
        node: u32,
        plan: *const Plan,
        resolution: *const Resolution,
    ) ?Value {
        assert(node < generator.input.tree.count());
        assert(resolution.kind == .declaration);

        if (resolution.crossed > 0) {
            if (generator.entry_at(resolution.entry).flags.maybe_generic) {
                const kind: CaptureKind = if (plan.result.referenced())
                    .declaration_reference
                else
                    .declaration_value;
                const source: CaptureSource = .{
                    .declaration = .{
                        .binding = resolution.binding,
                        .namespace = resolution.entry,
                    },
                };

                const tunnel_target: TunnelTarget = .{
                    .crossed = resolution.crossed,
                    .data = resolution.binding,
                    .enclosing = plan.enclosing,
                    .reference_node = node,
                };

                if (!generator.tunnel(tunnel_target, kind, source)) return null;
            }
        }

        return .{};
    }

    fn reference_local(
        generator: *Generator,
        site: NodeToken,
        plan: *const Plan,
        resolution: *const Resolution,
    ) ?Value {
        assert(site.node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());
        assert(resolution.kind == .local);
        assert(resolution.entry < generator.scratch.entries.count());

        const entry = generator.entry_at(resolution.entry);
        const discard = plan.result.location == .discard and plan.result.purpose == .assignment;

        if (discard) {
            entry.detail.local.discarded = site.token;
        } else {
            entry.flags.used = true;
            entry.detail.local.used = site.token;
        }

        if (entry.tag == .local_pointer) {
            return generator.reference_local_pointer(site, plan, resolution, entry);
        }

        const instruction = entry.detail.local.instruction;
        const constant = instruction >= instruction_static_base;
        const tunneled = resolution.crossed > 0 and !constant;

        if (tunneled) {
            const tunnel_target: TunnelTarget = .{
                .crossed = resolution.crossed,
                .data = instruction,
                .enclosing = plan.enclosing,
                .reference_node = site.node,
            };

            if (!generator.tunnel(tunnel_target, .instruction, .{ .token = entry.data })) {
                return null;
            }

            return .{};
        }

        return .{
            .appended = false,
            .diverges = entry.tag == .local_noreturn,
            .instruction = if (constant) none else instruction,
            .static_reference = if (constant) static_reference_of(instruction) else .none,
        };
    }

    fn reference_local_pointer(
        generator: *Generator,
        site: NodeToken,
        plan: *const Plan,
        resolution: *const Resolution,
        entry: *Entry,
    ) ?Value {
        assert(entry.tag == .local_pointer);
        assert(site.node < generator.input.tree.count());
        assert(generator.token_is(site.token, .identifier));
        assert(plan.generate < generator.scratch.gens.count());
        assert(resolution.kind == .local);

        const scope = generator.generate_at(plan.generate);
        const runtime = !entry.flags.maybe_comptime and !scope.typeof_scope;

        if (runtime) {
            if (resolution.crossed != 0) {
                const boundary = generator.outermost_namespace_of(.{
                    .crossed = resolution.crossed,
                    .enclosing = plan.enclosing,
                });

                generator.fail_node_detail_notes(
                    .mutable_inaccessible,
                    site.node,
                    .{ .span = generator.span_token(site.token) },
                    &.{
                        generator.note_token(.declared_mutable_here, entry.data),
                        generator.note_node(.crosses_namespace, boundary),
                    },
                );
                return null;
            }

            if (plan.result.purpose == .return_address) {
                generator.fail_node_detail_notes(
                    .local_address_expired,
                    site.node,
                    .{ .span = generator.span_token(site.token) },
                    &.{generator.note_token(.declared_runtime_known_here, entry.data)},
                );
                return null;
            }
        }

        if (resolution.crossed > 0) {
            const referenced = plan.result.referenced();
            const kind: CaptureKind = if (referenced) .instruction else .instruction_load;
            const tunnel_target: TunnelTarget = .{
                .crossed = resolution.crossed,
                .data = entry.detail.local.instruction,
                .enclosing = plan.enclosing,
                .reference_node = site.node,
            };

            if (!generator.tunnel(tunnel_target, kind, .{ .token = entry.data })) return null;
        }

        if (!plan.result.referenced()) return .{};
        if (plan.result.location != .reference_constant) entry.flags.lvalue = true;

        const direct = resolution.crossed == 0;

        return .{
            .appended = !direct,
            .instruction = if (direct) entry.detail.local.instruction else none,
            .settled = true,
        };
    }

    fn label_check(generator: *Generator, plan: *const Plan, label: u32) bool {
        assert(generator.token_is(label, .identifier));
        assert(plan.enclosing == none or plan.enclosing < generator.scratch.entries.count());

        var index = plan.enclosing;

        for (0..generator.scratch.entries.count()) |_| {
            if (index == none) break;

            const entry = generator.entry_at(index).*;

            if (entry.tag == .namespace) break;

            if (entry.data != none) {
                const equal = generator.names_equal_checked(.{
                    .first = label,
                    .second = entry.data,
                }) orelse return false;

                if (equal) {
                    generator.fail_token_notes(.label_redefinition, label, &.{
                        generator.note_token(.definition_previous, entry.data),
                    });
                    return false;
                }
            }

            index = entry.parent;
        }

        return true;
    }

    fn jump_target(generator: *Generator, plan: *const Plan, node: u32, jump: Jump) u32 {
        assert(jump.label == none or generator.token_is(jump.label, .identifier));
        assert(node < generator.input.tree.count());
        assert(plan.enclosing == none or plan.enclosing < generator.scratch.entries.count());

        var index = plan.enclosing;

        for (0..generator.scratch.entries.count()) |_| {
            if (index == none) break;

            const entry = generator.entry_at(index);

            if (entry.tag == .namespace) break;

            if (entry.flags.defer_current) {
                const kind: CompileErrorKind = if (jump.is_continue)
                    .continue_defer
                else
                    .break_defer;
                const defer_node = entry.detail.generate.owner;

                generator.fail_node_notes(kind, node, &.{
                    generator.note_node(.defer_expression_here, defer_node),
                });
                return none;
            }

            const matched = generator.jump_matches(
                .{ .index = index, .node = node },
                jump,
            ) orelse return none;

            if (matched) return index;

            index = entry.parent;
        }

        if (jump.label == none) {
            const kind: CompileErrorKind = if (jump.is_continue)
                .continue_outside_loop
            else
                .break_outside_loop;

            generator.fail_node(kind, node);
        } else {
            if (generator.identifier_valid(jump.label)) {
                generator.fail_token(.label_not_found, jump.label);
            }
        }

        return none;
    }

    fn jump_matches(generator: *Generator, candidate: JumpCandidate, jump: Jump) ?bool {
        assert(candidate.index < generator.scratch.entries.count());
        assert(candidate.node < generator.input.tree.count());
        assert(jump.label == none or generator.token_is(jump.label, .identifier));

        const entry = generator.entry_at(candidate.index);

        assert(entry.tag == .generate);

        if (jump.label == none) {
            if (!jump.is_continue) return entry.flags.unlabeled_allowed;

            return entry.flags.unlabeled_allowed and entry.detail.generate.target == .loop;
        }

        if (entry.data == none) return false;

        const equal = generator.names_equal_checked(.{
            .first = entry.data,
            .second = jump.label,
        }) orelse return null;

        if (!equal) return false;

        if (jump.is_continue) {
            const failure: ?CompileErrorKind = switch (entry.detail.generate.target) {
                .none => .continue_outside_target,
                .loop => if (jump.has_operand) .continue_loop_operand else null,
                .switch_continue => switch (jump.has_operand) {
                    true => null,
                    false => .continue_switch_operand_missing,
                },
            };

            if (failure) |kind| {
                generator.fail_node(kind, candidate.node);
                return null;
            }
        }

        generator.entry_at(candidate.index).flags.label_used = true;

        return true;
    }

    fn visit_body(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.mode == .body);

        if (generator.kind_of(node) == .block) return generator.enter(.block, node, plan);

        var held = plan.*;

        held.mode = .expression;
        held.flags.hint = false;

        generator.visit_expression(node, &held);
    }

    fn visit_comptime(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.mode == .comptime_expression);

        var held = plan.*;

        held.mode = .expression;

        if (generator.generate_at(plan.generate).comptime_scope) {
            return generator.visit_expression(node, &held);
        }

        switch (generator.kind_of(node)) {
            .identifier_node => {
                if (generator.is_primitive_name(node)) {
                    return generator.visit_expression(node, &held);
                }

                held.result = .{
                    .location = .none,
                    .owner = none,
                    .purpose = plan.result.purpose,
                };
                held.flags.mask = true;

                return generator.visit_expression(node, &held);
            },
            .number_literal,
            .char_literal,
            .string_literal,
            .multiline_string_literal,
            .enum_literal,
            .error_value,
            .anyframe_literal,
            .error_set_decl,
            .error_union,
            .merge_error_sets,
            .optional_type,
            .anyframe_type,
            .ptr_type,
            .array_type,
            .fn_proto,
            .container_decl,
            .tagged_union,
            => return generator.visit_expression(node, &held),
            .block => if (generator.label_of(node) != none) {
                held.result = plan.result.type_only();
                held.flags.hint = false;

                return generator.enter_variant(.block, node, &held, variant_comptime);
            },
            else => {},
        }

        var scope = generator.generate_at(plan.generate);

        scope.comptime_scope = true;
        generator.divert_end(plan.generate);
        held.generate = generator.generate_push(scope) orelse return;
        held.depth = plan.depth + 1;
        held.result = plan.result.type_only();
        held.flags.mask = true;
        held.flags.hint = false;
        held.mode = .body;

        generator.visit_body(node, &held);
    }

    fn is_primitive_name(generator: *const Generator, node: u32) bool {
        assert(generator.kind_of(node) == .identifier_node);

        const text = generator.token_text(generator.own_token(node, .identifier));

        assert(text.len > 0);

        if (text[0] == '@') return false;

        return primitive_kind(text) != .other;
    }

    fn visit_lvalue(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.mode == .lvalue);

        const allowed = switch (generator.kind_of(node)) {
            .unwrap_optional,
            .deref,
            .field_access,
            .array_access,
            .identifier_node,
            .grouped_expression,
            .@"orelse",
            => true,
            .builtin_call => generator.builtin_assignable(node),
            else => false,
        };

        if (!allowed) return generator.fail_node(.assignment_invalid, node);

        var held = plan.*;

        held.mode = .expression;
        held.result = .of(.reference);

        generator.visit_expression(node, &held);
    }

    fn builtin_assignable(generator: *const Generator, node: u32) bool {
        assert(node < generator.input.tree.count());

        const token = generator.own_token(node, .builtin);

        assert(token != none);

        const information = BuiltinFn.list.get(generator.token_text(token)) orelse return true;

        return information.allows_lvalue;
    }

    fn visit_expression(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const inner = generator.ungroup(node);
        var held = plan.*;

        held.mode = .expression;
        held.flags.hint = false;

        switch (generator.kind_of(inner)) {
            .identifier_node => generator.leaf_identifier(inner, &held),
            .number_literal => generator.leaf_number(inner, &held, false),
            .negation => generator.visit_negation(inner, &held),
            .char_literal => generator.leaf_character(inner, &held),
            .string_literal => generator.leaf_string(inner, &held),
            .enum_literal, .error_value => generator.leaf_name(inner, &held),
            .error_set_decl => generator.leaf_error_set(inner, &held),
            .unreachable_literal => generator.complete_value(
                &held,
                &.{ .diverges = true, .static_reference = .unreachable_value },
                node,
            ),
            .multiline_string_literal, .anyframe_literal => generator.complete(&held),
            .@"comptime" => generator.visit_comptime_node(inner, &held),
            .@"if" => generator.visit_if(inner, &held),
            .@"catch" => generator.visit_catch(inner, &held),
            else => generator.visit_procedure(inner, &held),
        }
    }

    fn visit_procedure(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const procedure: Procedure = switch (generator.kind_of(node)) {
            .builtin_call => .builtin,
            .call => .call,
            .@"while" => .while_expression,
            .@"for" => .for_expression,
            .@"switch" => .switch_expression,
            .block => .block,
            .@"orelse" => .catch_expression,
            .@"return" => .return_expression,
            .@"break" => .break_expression,
            .@"continue" => .continue_expression,
            .container_decl, .tagged_union => .container,
            .struct_init, .struct_init_dot, .array_init, .array_init_dot => .initializer,
            .ptr_type => .pointer_type,
            .array_type => .array_type,
            .fn_proto => .function_type,
            .@"asm" => .assembly,
            .@"nosuspend" => .nosuspend_expression,
            .@"suspend" => .suspend_expression,
            .assign_destructure => .destructure,
            else => |kind| if (is_assignment(kind))
                .assign
            else if (is_operation(kind))
                .children
            else
                return generator.complete(plan),
        };

        generator.enter(procedure, node, plan);
    }

    fn visit_comptime_node(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        if (generator.generate_at(plan.generate).comptime_scope) {
            generator.report_token(.comptime_redundant, generator.main_token(node));
        }

        if (generator.child_first(node) == none) return generator.complete(plan);

        generator.enter(.comptime_expression, node, plan);
    }

    fn step_comptime_expression(generator: *Generator) void {
        const frame = generator.top();

        assert(generator.kind_of(frame.node) == .@"comptime");
        assert(frame.plan.mode == .expression);

        if (frame.stage != 0) return generator.finish_forward();

        frame.stage = 1;

        var plan = frame.plan;

        plan.reachable = none;
        plan.mode = .comptime_expression;
        generator.visit(generator.child_first(frame.node), &plan);
    }

    fn visit_negation(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const child = generator.child_first(node);

        if (child != none) {
            if (generator.kind_of(child) == .number_literal) {
                return generator.leaf_number(child, plan, true);
            }
        }

        generator.enter(.children, node, plan);
    }

    fn enter_variant(
        generator: *Generator,
        procedure: Procedure,
        node: u32,
        plan: *const Plan,
        variant: u8,
    ) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const count = generator.scratch.frames.count();

        generator.enter(procedure, node, plan);

        if (generator.scratch.frames.count() == count + 1) generator.top().variant = variant;
    }

    fn leaf_identifier(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const token = generator.own_token(node, .identifier);

        assert(token != none);

        const text = generator.token_text(token);

        if (std.mem.eql(u8, text, "_")) return generator.fail_node(.identifier_underscore, node);

        if (text[0] != '@') {
            switch (primitive_kind(text)) {
                .primitive => {
                    const static_reference = primitive_static_reference(text);
                    const value: Value = .{
                        .appended = static_reference == .none,
                        .static_reference = static_reference,
                    };

                    return generator.complete_value(plan, &value, node);
                },
                .signed_zero => return generator.fail_node(.integer_signed_zero, node),
                .bit_width_exceeded => {
                    return generator.fail_node(.integer_bit_width_exceeded, node);
                },
                .leading_zero => return generator.fail_node(.integer_leading_zero, node),
                .other => {},
            }
        }

        if (!generator.identifier_valid(token)) return;

        const value = generator.reference(.{ .node = node, .token = token }, plan) orelse return;

        generator.complete_value(plan, &value, node);
    }

    fn leaf_number(generator: *Generator, node: u32, plan: *const Plan, negative: bool) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const token = generator.own_token_first(node);

        assert(token != none);

        var static_reference: StaticRef = .none;

        switch (std.zig.parseNumberLiteral(generator.token_text(token))) {
            .int => |value| {
                if (value == 0) {
                    if (negative) {
                        return generator.fail_token_notes(.number_negative_zero, token, &.{
                            generator.note_token(.use_integer_zero, token),
                            generator.note_token(.use_float_signed_zero, token),
                        });
                    }

                    static_reference = .zero;
                } else if (value == 1) {
                    static_reference = if (negative) .negative_one else .one;
                } else {}
            },
            .big_int, .float => {},
            .failure => |failure| if (number_kind(failure) != null) {
                return generator.report_number_failure(token, failure, true);
            },
        }

        const value: Value = .{
            .appended = static_reference == .none,
            .static_reference = static_reference,
        };

        generator.complete_value(plan, &value, node);
    }

    fn report_number_failure(
        generator: *Generator,
        token: u32,
        failure: std.zig.number_literal.Error,
        abort_after: bool,
    ) void {
        assert(token < generator.input.tokens.len);

        const kind = number_kind(failure).?;
        const span = generator.span_offset(token, number_offset(failure));
        const detail = generator.number_detail(token, failure);
        const octal_hint = kind == .number_leading_zero and
            std.mem.findScalar(u8, generator.token_text(token), '.') == null;

        if (octal_hint) {
            const note = generator.note_token(.use_octal_prefix, token);

            generator.report_entry_notes(
                kind,
                .{ .main = span.offset, .span = span },
                detail,
                &.{note},
            );
        } else {
            generator.report_entry(kind, .{ .main = span.offset, .span = span }, detail);
        }

        if (abort_after) generator.abort();
    }

    fn leaf_character(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const token = generator.own_token_first(node);

        assert(token != none);

        switch (char_literal_parse(generator.token_text(token))) {
            .success => {},
            .failure => |failure| {
                const span = generator.span_offset(token, failure.offset());

                return generator.fail(literal_kind(failure), span);
            },
        }

        generator.complete(plan);
    }

    fn leaf_string(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const token = generator.own_token_first(node);

        assert(token != none);

        _ = generator.string_scan(token) orelse return;

        generator.complete(plan);
    }

    fn leaf_name(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const token = generator.own_token(node, .identifier);

        if (token != none) {
            if (!generator.identifier_valid(token)) return;
        }

        generator.complete(plan);
    }

    fn leaf_error_set(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const base = generator.scratch.bindings.count();
        var items = generator.items_of(node);

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;
            const token = switch (item) {
                .token => |held| held,
                .node => continue,
            };

            if (!generator.token_is(token, .identifier)) continue;
            if (!generator.identifier_valid(token)) return;

            const bound = generator.bind(.error_field, .{
                .owner = none,
                .token = token,
            }) orelse return;

            if (bound.existing) {
                const previous = generator.scratch.slots[bound.slot].token;

                return generator.fail_token_notes(.error_set_duplicate, token, &.{
                    generator.note_token(.declaration_previous, previous),
                });
            }
        }

        generator.unbind_to(base);
        generator.complete(plan);
    }

    fn plan_same(generator: *const Generator, base: *const Plan, result: Result, mode: Mode) Plan {
        assert(base.generate < generator.scratch.gens.count());
        assert(base.head == none or base.head < generator.scratch.entries.count());
        assert(result.location != .destructure or result.owner != none);

        return .{
            .depth = base.depth,
            .enclosing = base.enclosing,
            .generate = base.generate,
            .head = base.head,
            .reachable = none,
            .result = result,
            .flags = .{},
            .mode = mode,
        };
    }

    fn plan_sub(generator: *Generator, base: *const Plan, result: Result, mode: Mode) ?Plan {
        assert(base.generate < generator.scratch.gens.count());
        assert(result.location != .destructure or result.owner != none);

        var plan = generator.plan_same(base, result, mode);

        plan.generate = generator.generate_child(generator.generate_at(base.generate)) orelse
            return null;
        plan.depth = base.depth + 1;

        assert(plan.generate > base.generate);

        return plan;
    }

    fn plan_generate(
        generator: *Generator,
        base: *const Plan,
        scope: Gen,
        result: Result,
        mode: Mode,
    ) ?Plan {
        assert(base.generate < generator.scratch.gens.count());
        assert(result.location != .destructure or result.owner != none);
        assert(scope._ == 0);

        var plan = generator.plan_same(base, result, mode);

        plan.generate = generator.generate_child(scope) orelse return null;

        assert(plan.generate > base.generate);

        return plan;
    }

    fn label_of(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const token = generator.own_token_first(node);

        if (!generator.token_is(token, .identifier)) return none;
        if (!generator.token_is(generator.token_next(token), .colon)) return none;

        return token;
    }

    fn step_block(generator: *Generator) void {
        const frame = generator.top();

        assert(generator.kind_of(frame.node) == .block);

        switch (frame.stage) {
            0 => generator.block_open(frame),
            1 => generator.block_statement(frame),
            2 => generator.block_settle(frame),
            else => generator.block_close(frame),
        }
    }

    fn block_open(generator: *Generator, frame: *Frame) void {
        const label = generator.label_of(frame.node);
        var inner = frame.plan;

        assert(frame.stage == 0);

        if (label != none) {
            if (!generator.label_check(&frame.plan, label)) return;

            const branch = frame.plan.result.branch();

            inner.enclosing = generator.generate_entry(&frame.plan, label, branch) orelse return;
            inner.head = inner.enclosing;
        }

        var scope = generator.generate_at(frame.plan.generate);

        if (frame.variant == variant_comptime) scope.comptime_scope = true;

        inner.generate = generator.generate_keep(scope) orelse return;
        inner.depth = frame.plan.depth + 1;
        inner.reachable = none;
        inner.result = .of(.none);
        inner.flags = .{ .hint = frame.plan.flags.hint };
        inner.mode = .expression;
        frame.inner = inner;
        frame.auxiliary = label;
        frame.cursor = generator.child_first(frame.node);
        frame.limit = none;
        frame.stage = 1;
    }

    fn block_statement(generator: *Generator, frame: *Frame) void {
        const statement = frame.cursor;

        if (statement == none) {
            frame.stage = 3;
            return;
        }

        if (frame.flags.diverted) {
            assert(frame.limit < generator.input.tree.count());

            generator.report_node_notes(.unreachable_code, statement, &.{
                generator.note_node(.control_flow_diverted, frame.limit),
            });
        }

        var plan = frame.inner;

        plan.flags.hint = frame.inner.flags.hint and statement == generator.child_first(frame.node);
        frame.extra = generator.scratch.entries.count();
        frame.flags.track = generator.statement_tracked(statement);
        frame.stage = 2;
        generator.statement_visit(statement, &plan);
    }

    fn block_settle(generator: *Generator, frame: *Frame) void {
        const count = generator.scratch.entries.count();

        assert(count >= frame.extra);

        if (frame.flags.track) {
            frame.flags.diverted = generator.noreturn;
            frame.limit = if (generator.noreturn) generator.ungroup(frame.cursor) else none;
        }

        if (count > frame.extra) frame.inner.head = count - 1;

        frame.cursor = generator.sibling_next(frame.cursor);
        frame.stage = 1;
    }

    fn block_close(generator: *Generator, frame: *Frame) void {
        const label = frame.auxiliary;
        const base = frame.mark_entries + @intFromBool(label != none);

        assert(base <= generator.scratch.entries.count());

        generator.locals_check(base);

        if (label != none) {
            const used = generator.entry_at(frame.mark_entries).flags.label_used;

            if (!used) generator.report_token(.label_block_unused, label);

            return generator.finish(false);
        }

        const inlined = generator.generate_at(frame.plan.generate).comptime_scope;
        const diverted = generator.generate_at(frame.inner.generate).diverted;
        const empty = generator.child_first(frame.node) == none;

        if (!inlined) return generator.finish_reference(false, .void_value);
        if (!empty) generator.scratch.gens.slice()[frame.plan.generate].diverted = diverted;

        generator.finish_value(&.{ .appended = false, .static_reference = .void_value });
    }

    fn statement_tracked(generator: *const Generator, statement: u32) bool {
        assert(statement < generator.input.tree.count());

        const kind = generator.kind_of(generator.ungroup(statement));

        return switch (kind) {
            .var_decl, .assign_destructure, .@"defer", .@"errdefer", .@"while", .@"for" => false,
            else => !is_assignment(kind) or is_assignment_saturating(kind),
        };
    }

    fn statement_visit(generator: *Generator, statement: u32, plan: *const Plan) void {
        assert(statement < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const inner = generator.ungroup(statement);
        const kind = generator.kind_of(inner);
        var held = plan.*;

        held.flags.hint = plan.flags.hint and kind == .builtin_call;
        generator.divert_end_debug(plan.generate);

        switch (kind) {
            .var_decl => generator.enter(.local_variable, inner, &held),
            .assign_destructure => generator.enter_variant(
                .destructure,
                inner,
                &held,
                variant_statement,
            ),
            .@"defer", .@"errdefer" => generator.enter(.defer_statement, inner, &held),
            .@"while" => generator.enter(.while_expression, inner, &held),
            .@"for" => generator.enter(.for_expression, inner, &held),
            .builtin_call => generator.enter(.builtin, inner, &held),
            else => generator.visit_expression(inner, &held),
        }
    }

    fn step_local_variable(generator: *Generator) void {
        const frame = generator.top();
        const declaration = generator.declaration_of(frame.node);

        assert(declaration.name != none);

        switch (frame.stage) {
            0 => generator.local_variable_open(frame, &declaration),
            1 => generator.local_variable_alignment(frame, &declaration),
            2 => generator.local_variable_initializer(frame, &declaration),
            else => generator.local_variable_close(frame, &declaration),
        }
    }

    fn local_variable_open(
        generator: *Generator,
        frame: *Frame,
        declaration: *const Declaration,
    ) void {
        assert(declaration.name < generator.input.tokens.len);

        const name = declaration.name;
        const category = declaration.category();

        if (std.mem.eql(u8, generator.token_text(name), "_")) {
            return generator.fail_token(.identifier_underscore, name);
        }

        if (!generator.identifier_valid(name)) return;
        if (!generator.shadow_check(
            .{ .head = frame.plan.head, .token = name },
            category,
            frame.plan.depth,
        )) return;

        if (declaration.initializer == none) {
            return generator.fail_node(.variable_uninitialized, frame.node);
        }

        if (declaration.address_space != none) {
            return generator.fail_token_detail(
                .address_space_local,
                generator.main_token(declaration.address_space),
                .{ .span = generator.span_token(name) },
            );
        }

        if (declaration.section != none) {
            return generator.fail_token_detail(
                .section_local,
                generator.main_token(declaration.section),
                .{ .span = generator.span_token(name) },
            );
        }

        frame.stage = 1;

        if (declaration.annotation == none) return;

        const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

        generator.visit(declaration.annotation, &plan);
    }

    fn local_variable_alignment(
        generator: *Generator,
        frame: *Frame,
        declaration: *const Declaration,
    ) void {
        assert(declaration.name < generator.input.tokens.len);

        if (declaration.annotation != none) {
            frame.variant = @backingInt(generator.static_reference);
        }

        frame.stage = 2;

        if (declaration.alignment == none) return;

        const plan = generator.plan_same(&frame.plan, .of(.coerced), .comptime_expression);

        generator.visit(declaration.alignment, &plan);
    }

    fn local_variable_initializer(
        generator: *Generator,
        frame: *Frame,
        declaration: *const Declaration,
    ) void {
        assert(declaration.name < generator.input.tokens.len);

        const constant = declaration.category() == .local_constant;
        const token = declaration.comptime_token;
        const forced = token != none;

        if (forced) {
            if (constant) {
                generator.report_token(.comptime_const_redundant, token);
            } else {
                const comptime_scope = generator.generate_at(frame.plan.generate).comptime_scope;

                if (comptime_scope) {
                    return generator.fail_token(.comptime_variable_redundant, token);
                }
            }
        }

        const location: Location = if (declaration.annotation != none)
            .pointer
        else if (declaration.alignment != none)
            .inferred_pointer
        else if (constant)
            .none
        else
            .inferred_pointer;
        var plan = generator.plan_same(
            &frame.plan,
            .{
                .location = location,
                .owner = generator.scratch.frames.count() - 1,
                .purpose = .none,
            },
            .expression,
        );

        frame.stage = 3;

        if (generator.is_named_container(declaration.initializer)) {
            return generator.visit(declaration.initializer, &plan);
        }

        plan.reachable = frame.node;

        if (forced) plan.mode = .comptime_expression;

        generator.visit(declaration.initializer, &plan);
    }

    fn local_variable_close(
        generator: *Generator,
        frame: *Frame,
        declaration: *const Declaration,
    ) void {
        assert(declaration.name < generator.input.tokens.len);

        const category = declaration.category();
        const constant = category == .local_constant;
        const held = generator.value_held();
        const diverted = generator.generate_at(frame.plan.generate).diverted;
        const pointer = !constant or declaration.alignment != none or
            frame.flags.allocated;
        const tag: EntryTag = if (pointer)
            .local_pointer
        else if (generator.noreturn)
            .local_noreturn
        else
            .local_value;
        const comptime_scope = generator.generate_at(frame.plan.generate).comptime_scope;
        const index = generator.local_push(&frame.plan, declaration.name, category, tag) orelse
            return;

        assert(generator.scratch.entries.count() == index + 1);

        const forced = declaration.comptime_token != none;
        const entry = generator.entry_at(index);

        entry.flags.maybe_comptime = constant or forced or comptime_scope;

        if (!pointer) {
            const annotation_reference: StaticRef = @fromBackingInt(frame.variant);
            const unchanged = declaration.annotation == none or diverted;
            const static_reference = if (unchanged)
                held.static_reference
            else
                static_reference_coerced(.{
                    .target = annotation_reference,
                    .value = held.static_reference,
                });

            if (static_reference == .none) {
                if (held.instruction != none) entry.detail.local.instruction = held.instruction;
            } else {
                entry.detail.local.instruction = instruction_static(static_reference);
            }
        }

        generator.finish_keep();
    }

    fn allocate(
        generator: *Generator,
        result: *const Result,
        consumer: enum { frame_address, initializer },
    ) void {
        const local = result.location == .none or result.location == .pointer;

        if (!local) return;
        if (result.owner == none) return;

        const frames = generator.scratch.frames.slice();

        assert(result.owner < frames.len);
        assert(frames[result.owner].procedure == .local_variable);

        const declaration = generator.declaration_of(frames[result.owner].node);

        assert(declaration.initializer != none);

        const consumed = consumer == .frame_address or declaration.annotation != none;

        if (!consumed) return;

        frames[result.owner].flags.allocated = true;
    }

    fn is_named_container(generator: *const Generator, node: u32) bool {
        assert(node < generator.input.tree.count());

        switch (generator.kind_of(node)) {
            .container_decl, .tagged_union => return true,
            .builtin_call => {},
            else => return false,
        }

        const token = generator.own_token(node, .builtin);
        const information = BuiltinFn.list.get(generator.token_text(token)) orelse return false;

        return switch (information.tag) {
            .Enum, .Struct, .Union => true,
            else => false,
        };
    }

    fn step_defer(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish(false);

        const body = generator.child_first(frame.node);
        var scope = generator.generate_at(frame.plan.generate);

        assert(body != none);

        scope.defer_scope = true;
        frame.stage = 1;

        const entry = generator.generate_entry(&frame.plan, none, .of(.none)) orelse return;
        const held = generator.entry_at(entry);

        held.flags.defer_current = true;
        held.detail.generate.owner = frame.node;

        var plan = generator.plan_generate(
            &frame.plan,
            scope,
            .of(.none),
            .expression,
        ) orelse return;

        plan.depth = frame.plan.depth + 1;
        plan.enclosing = entry;
        plan.head = entry;
        generator.visit(body, &plan);
    }

    fn is_discard(generator: *const Generator, node: u32) bool {
        if (generator.kind_of(node) != .identifier_node) return false;

        const token = generator.own_token(node, .identifier);

        assert(token != none);

        return std.mem.eql(u8, generator.token_text(token), "_");
    }

    fn step_assign(generator: *Generator) void {
        const frame = generator.top();
        const left = generator.child_first(frame.node);
        const right = generator.sibling_next(left);
        const kind = generator.kind_of(frame.node);

        assert(right != none);

        switch (frame.stage) {
            0 => {
                const discard = kind == .assign and generator.is_discard(left);

                if (discard) {
                    const result: Result = .{
                        .location = .discard,
                        .owner = none,
                        .purpose = .assignment,
                    };

                    const plan = generator.plan_same(&frame.plan, result, .expression);

                    frame.stage = 2;

                    return generator.visit(right, &plan);
                }

                const plan = generator.plan_same(&frame.plan, .of(.reference), .lvalue);

                frame.stage = 1;
                generator.visit(left, &plan);
            },
            1 => {
                const location: Location = if (kind == .assign_shl_sat) .none else .typed;
                const plan = generator.plan_same(&frame.plan, .of(location), .expression);

                frame.stage = 2;
                generator.visit(right, &plan);
            },
            else => generator.finish(false),
        }
    }

    fn destructure_value(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const token = generator.own_token(node, .equal);
        var child = generator.child_first(node);

        assert(token != none);

        while (child != none) : (child = generator.sibling_next(child)) {
            if (generator.input.tree.at(child).token_start > token) return child;
        }

        unreachable;
    }

    fn destructure_comptime(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const first = generator.child_first(node);

        assert(first != none);

        if (generator.kind_of(first) == .var_decl) {
            return generator.declaration_of(first).comptime_token;
        }

        const previous = generator.token_previous(generator.input.tree.at(first).token_start);

        if (generator.token_is(previous, .comptime_keyword)) return previous;

        return none;
    }

    fn destructure_location(generator: *const Generator, target: NodeIndex) Location {
        assert(target.node < generator.input.tree.count());

        const value = generator.destructure_value(target.node);
        var child = generator.child_first(target.node);
        var position: u32 = 0;

        while (child != value) : (child = generator.sibling_next(child)) {
            if (position == target.index) break;

            position += 1;
        }

        assert(child != value);

        if (generator.is_discard(child)) return .discard;
        if (generator.kind_of(child) != .var_decl) return .typed;
        if (generator.declaration_of(child).annotation == none) return .inferred_pointer;

        return .typed;
    }

    fn destructure_count(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const value = generator.destructure_value(node);
        var child = generator.child_first(node);
        var count: u32 = 0;

        while (child != value) : (child = generator.sibling_next(child)) {
            count += 1;
        }

        assert(count >= 1);

        return count;
    }

    fn step_destructure(generator: *Generator) void {
        const frame = generator.top();

        assert(generator.kind_of(frame.node) == .assign_destructure);

        switch (frame.stage) {
            0 => generator.destructure_open(frame),
            1 => generator.destructure_component(frame),
            2 => generator.destructure_alignment(frame),
            3 => generator.destructure_lvalues(frame),
            4 => generator.destructure_locals(frame),
            else => generator.destructure_close(frame),
        }
    }

    fn destructure_open(generator: *Generator, frame: *Frame) void {
        const token = generator.destructure_comptime(frame.node);

        if (token != none) {
            const comptime_scope = generator.generate_at(frame.plan.generate).comptime_scope;

            if (comptime_scope) {
                generator.report_token(.comptime_redundant, token);

                if (frame.variant != variant_statement) return generator.finish(false);
            }
        }

        frame.auxiliary = token;
        frame.cursor = generator.child_first(frame.node);
        frame.stage = if (frame.variant == variant_statement) 1 else 3;
    }

    fn destructure_component(generator: *Generator, frame: *Frame) void {
        const component = frame.cursor;

        if (component == generator.destructure_value(frame.node)) {
            if (frame.auxiliary != none) {
                if (!frame.flags.mutable) {
                    generator.report_token(.comptime_const_redundant, frame.auxiliary);
                }
            }

            frame.cursor = generator.child_first(frame.node);
            frame.stage = 3;
            return;
        }

        if (generator.kind_of(component) != .var_decl) {
            frame.flags.mutable = true;
            frame.cursor = generator.sibling_next(component);
            return;
        }

        const declaration = generator.declaration_of(component);
        const name = declaration.name;

        if (std.mem.eql(u8, generator.token_text(name), "_")) {
            return generator.fail_token(.identifier_underscore, name);
        }

        if (declaration.address_space != none) {
            return generator.fail_token_detail(
                .address_space_local,
                generator.main_token(declaration.address_space),
                .{ .span = generator.span_token(name) },
            );
        }

        if (declaration.section != none) {
            return generator.fail_token_detail(
                .section_local,
                generator.main_token(declaration.section),
                .{ .span = generator.span_token(name) },
            );
        }

        if (!declaration.constant) frame.flags.mutable = true;

        frame.stage = 2;

        if (declaration.annotation == none) return;

        const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

        generator.visit(declaration.annotation, &plan);
    }

    fn destructure_alignment(generator: *Generator, frame: *Frame) void {
        const declaration = generator.declaration_of(frame.cursor);

        frame.cursor = generator.sibling_next(frame.cursor);
        frame.stage = 1;

        if (declaration.alignment == none) return;

        const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

        generator.visit(declaration.alignment, &plan);
    }

    fn destructure_inner(generator: *Generator, frame: *Frame, result: Result, mode: Mode) ?Plan {
        assert(result.location != .destructure or result.owner != none);

        if (frame.auxiliary == none) return generator.plan_same(&frame.plan, result, mode);

        var scope = generator.generate_at(frame.plan.generate);

        scope.comptime_scope = true;

        return generator.plan_generate(&frame.plan, scope, result, mode);
    }

    fn destructure_lvalues(generator: *Generator, frame: *Frame) void {
        const value = generator.destructure_value(frame.node);
        const component = frame.cursor;

        if (component == value) {
            const result: Result = .{
                .location = .destructure,
                .owner = frame.node,
                .purpose = .none,
            };
            var plan = generator.destructure_inner(frame, result, .expression) orelse return;

            if (frame.variant == variant_statement) plan.reachable = frame.node;

            frame.cursor = generator.child_first(frame.node);
            frame.stage = 4;
            return generator.visit(value, &plan);
        }

        frame.cursor = generator.sibling_next(component);

        if (generator.is_discard(component)) return;
        if (generator.kind_of(component) == .var_decl) return;

        const plan = generator.destructure_inner(frame, .of(.reference), .lvalue) orelse return;

        generator.visit(component, &plan);
    }

    fn destructure_locals(generator: *Generator, frame: *Frame) void {
        const value = generator.destructure_value(frame.node);
        const component = frame.cursor;

        if (frame.variant != variant_statement) {
            frame.stage = 5;
            return;
        }

        if (component == value) {
            frame.stage = 5;
            return;
        }

        frame.cursor = generator.sibling_next(component);

        if (generator.kind_of(component) != .var_decl) return;

        const declaration = generator.declaration_of(component);
        const category = declaration.category();
        const head = generator.destructure_head(frame);

        if (!generator.identifier_valid(declaration.name)) return;
        if (!generator.shadow_check(
            .{ .head = head, .token = declaration.name },
            category,
            frame.plan.depth,
        )) return;

        const comptime_scope = generator.generate_at(frame.plan.generate).comptime_scope;
        const name = declaration.name;
        const pushed = generator.local_push(&frame.plan, name, category, .local_pointer);
        const index = pushed orelse return;
        const forced = frame.auxiliary != none or comptime_scope;

        generator.entry_at(index).flags.maybe_comptime = declaration.constant or forced;
    }

    fn destructure_head(generator: *Generator, frame: *const Frame) u32 {
        const count = generator.scratch.entries.count();

        assert(count >= frame.mark_entries);

        if (count > frame.mark_entries) {
            assert(count - 1 >= frame.mark_entries);

            return count - 1;
        }

        return frame.plan.head;
    }

    fn destructure_close(generator: *Generator, frame: *Frame) void {
        assert(frame.stage == 5);

        if (frame.variant == variant_statement) return generator.finish_keep();

        generator.finish(false);
    }

    fn step_children(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage == 0) {
            frame.stage = 1;
            frame.cursor = generator.child_first(frame.node);
            frame.extra = 0;

            return generator.children_check(frame);
        }

        const child = frame.cursor;

        if (child == none) {
            if (generator.is_slice_start(frame.node)) {
                return generator.finish_value(&.{ .appended = false });
            }

            if (generator.kind_of(frame.node) != .address_of) return generator.finish(false);

            return generator.finish_value(&generator.value_held());
        }

        const index = frame.extra;
        const plan = generator.operand_plan(frame, index) orelse return;

        frame.cursor = generator.sibling_next(child);
        frame.extra = index + 1;
        generator.visit(child, &plan);
    }

    fn is_slice_sentinel(generator: *const Generator, node: u32) bool {
        assert(node < generator.input.tree.count());

        const slice = generator.input.tree.parent_of(node).?;

        assert(generator.kind_of(slice) == .slice);

        if (generator.sibling_next(node) != none) return false;

        return generator.own_token(slice, .colon) != none;
    }

    fn is_slice_start(generator: *const Generator, node: u32) bool {
        if (generator.kind_of(node) != .slice) return false;

        const outer = generator.input.tree.parent_of(node).?;

        if (generator.kind_of(outer) != .slice) return false;
        if (generator.child_first(outer) != node) return false;
        if (generator.child_count(node) != 2) return false;

        assert(generator.own_token(node, .colon) == none);

        const offset = generator.sibling_next(node);
        const end = generator.sibling_next(offset);

        if (end == none) return false;
        if (generator.is_slice_sentinel(end)) return false;
        if (generator.kind_of(offset) != .number_literal) return false;

        const token = generator.own_token_first(offset);

        return switch (std.zig.parseNumberLiteral(generator.token_text(token))) {
            .int => |number| number == 0,
            .big_int, .float, .failure => false,
        };
    }

    fn value_held(generator: *const Generator) Value {
        assert(generator.scratch.frames.count() > 0);
        assert(generator.instruction == none or generator.static_reference == .none);

        return .{
            .appended = false,
            .diverges = generator.noreturn,
            .instruction = generator.instruction,
            .static_reference = generator.static_reference,
        };
    }

    fn children_check(generator: *Generator, frame: *Frame) void {
        const node = frame.node;

        switch (generator.kind_of(node)) {
            .equal_equal_node, .bang_equal_node => |kind| {
                const left = generator.child_first(node);
                const right = generator.sibling_next(left);
                const literal = generator.kind_of(left) == .string_literal or
                    generator.kind_of(right) == .string_literal;
                const equality: Equality = if (kind == .equal_equal_node) .equal else .not_equal;

                if (literal) generator.fail_node(.{ .string_compare = equality }, node);
            },
            .field_access => _ = generator.identifier_valid(generator.field_name_of(node)),
            .@"try" => {
                const scope = generator.generate_at(frame.plan.generate);

                if (!scope.function_scope) return generator.fail_node(.try_outside_function, node);

                if (scope.defer_scope) {
                    const defer_node = generator.defer_node_of(frame.plan.enclosing);

                    return generator.fail_node_notes(.try_defer, node, &.{
                        generator.note_node(.defer_expression_here, defer_node),
                    });
                }
            },
            else => {},
        }
    }

    fn field_name_of(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const token = generator.own_token(node, .identifier);

        assert(generator.kind_of(node) == .field_access);
        assert(token != none);

        return token;
    }

    fn operand_plan(generator: *Generator, frame: *const Frame, index: u32) ?Plan {
        const plan = &frame.plan;
        const typed = generator.plan_same(plan, .of(.typed), .expression);
        const type_plan = generator.plan_same(plan, .of(.coerced), .comptime_expression);
        var held = generator.plan_same(plan, .of(.none), .expression);

        switch (generator.kind_of(frame.node)) {
            .shl, .shr => if (index > 0) {
                generator.divert_end(plan.generate);
                return typed;
            },
            .error_union, .merge_error_sets => {
                held = type_plan;
                held.reachable = frame.node;
            },
            .bool_and, .bool_or => {
                if (index == 0) return typed;

                held = generator.plan_sub(plan, .of(.typed), .body) orelse return null;
                held.flags.hint = true;
            },
            .address_of => {
                if (plan.result.has_type()) generator.divert_end(plan.generate);

                held.result = generator.address_result(plan.result);
            },
            .optional_type, .anyframe_type => return type_plan,
            .unwrap_optional => held.result = plan.result.operand(),
            .field_access => held.result = plan.result.object(),
            .array_access => if (index == 0) {
                held.result = plan.result.object();
            } else {
                return typed;
            },
            .slice => if (index == 0) {
                held.result = .of(.reference);
            } else {
                if (generator.is_slice_sentinel(frame.cursor)) generator.divert_end(plan.generate);

                return typed;
            },
            .@"try" => {
                generator.divert_end_debug(plan.generate);
                held.result = plan.result.operand();
                held.reachable = frame.node;
            },
            .@"resume" => held.result = .of(.reference),
            .bool_not, .bit_not, .negation, .negation_wrap, .deref => {},
            else => held.reachable = frame.node,
        }

        return held;
    }

    fn address_result(generator: *const Generator, result: Result) Result {
        assert(result.location != .destructure or result.owner != none);

        const location: Location = if (result.has_type()) .reference_typed else .reference;
        const purpose: Purpose = if (result.purpose == .return_value) .return_address else .none;
        const held: Result = .{ .location = location, .owner = none, .purpose = purpose };

        assert(held.referenced());
        assert(generator.scratch.gens.count() > 0);

        return held;
    }

    fn step_call(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage == 0) return generator.call_callee(frame);

        const argument = frame.cursor;

        if (argument == none) return generator.finish(false);

        frame.cursor = generator.sibling_next(argument);

        const plan = generator.plan_sub(&frame.plan, .of(.typed), .body) orelse return;

        generator.visit(argument, &plan);
    }

    fn call_callee(generator: *Generator, frame: *Frame) void {
        const callee = generator.child_first(frame.node);

        assert(callee != none);

        frame.cursor = generator.sibling_next(callee);
        frame.stage = 1;

        switch (generator.kind_of(callee)) {
            .field_access => {
                if (!generator.identifier_valid(generator.field_name_of(callee))) return;

                const object = generator.child_first(callee);
                const plan = generator.plan_same(&frame.plan, .of(.reference), .expression);

                generator.visit(object, &plan);
            },
            .enum_literal => {
                const token = generator.own_token(callee, .identifier);

                _ = generator.identifier_valid(token);
            },
            else => {
                const plan = generator.plan_same(&frame.plan, .of(.none), .expression);

                generator.visit(callee, &plan);
            },
        }
    }

    fn step_return(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish_reference(true, .unreachable_value);

        const scope = generator.generate_at(frame.plan.generate);
        const operand = generator.child_first(frame.node);

        if (!scope.function_scope) return generator.fail_node(.return_outside_function, frame.node);

        if (scope.defer_scope) {
            const defer_node = generator.defer_node_of(frame.plan.enclosing);

            return generator.fail_node_notes(.return_defer, frame.node, &.{
                generator.note_node(.defer_expression_here, defer_node),
            });
        }

        frame.stage = 1;
        generator.divert_end_debug(frame.plan.generate);

        if (operand == none) return;

        if (generator.kind_of(operand) == .error_value) {
            const token = generator.own_token(operand, .identifier);

            _ = generator.identifier_valid(token);
            return;
        }

        const result: Result = .{
            .location = .coerced,
            .owner = none,
            .purpose = .return_value,
        };
        var plan = generator.plan_same(&frame.plan, result, .expression);

        if (!generator.is_named_container(operand)) plan.reachable = frame.node;

        generator.visit(operand, &plan);
    }

    fn step_break(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish_reference(true, .unreachable_value);

        const label = generator.jump_label(frame.node);
        const operand = generator.child_first(frame.node);
        const jump: Jump = .{
            .has_operand = operand != none,
            .is_continue = false,
            .label = label,
        };
        const target = generator.jump_target(&frame.plan, frame.node, jump);

        if (target == none) return;

        frame.stage = 1;

        if (operand == none) return;

        const target_result = generator.entry_at(target).result_of();
        var plan = generator.plan_same(&frame.plan, target_result, .expression);

        plan.reachable = frame.node;
        generator.visit(operand, &plan);
    }

    fn step_continue(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish_reference(true, .unreachable_value);

        const label = generator.jump_label(frame.node);
        const operand = generator.child_first(frame.node);

        if (label == none) {
            if (operand != none) {
                return generator.fail_node(.continue_operand_unlabeled, frame.node);
            }
        }

        const jump: Jump = .{ .has_operand = operand != none, .is_continue = true, .label = label };
        const target = generator.jump_target(&frame.plan, frame.node, jump);

        if (target == none) return;

        frame.stage = 1;

        if (operand == none) return;

        const entry = generator.entry_at(target);
        const location: Location = if (entry.flags.continue_reference)
            .reference_typed
        else
            .coerced;
        var plan = generator.plan_same(&frame.plan, .of(location), .expression);

        plan.reachable = frame.node;
        generator.visit(operand, &plan);
    }

    fn jump_label(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const colon = generator.own_token(node, .colon);

        if (colon == none) return none;

        const label = generator.token_next(colon);

        assert(generator.token_is(label, .identifier));

        return label;
    }

    fn step_nosuspend(generator: *Generator) void {
        const frame = generator.top();
        const gens = generator.scratch.gens.slice();

        if (frame.stage != 0) {
            gens[frame.plan.generate].nosuspend_scope = false;
            return generator.finish_forward();
        }

        if (gens[frame.plan.generate].nosuspend_scope) {
            const outer = generator.enclosing_frame_node(.nosuspend_expression);

            generator.report_node_notes(.nosuspend_redundant, frame.node, &.{
                generator.note_node(.other_nosuspend_block, outer),
            });
        }

        gens[frame.plan.generate].nosuspend_scope = true;
        frame.stage = 1;

        var plan = frame.plan;

        plan.reachable = none;
        plan.flags = .{};
        plan.mode = .expression;
        generator.visit(generator.child_first(frame.node), &plan);
    }

    fn step_suspend(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish(false);

        const scope = generator.generate_at(frame.plan.generate);

        if (scope.nosuspend_scope) {
            const outer = generator.enclosing_frame_node(.nosuspend_expression);

            return generator.fail_node_notes(.suspend_nosuspend, frame.node, &.{
                generator.note_node(.nosuspend_block_here, outer),
            });
        }

        if (scope.suspend_scope) {
            const outer = generator.enclosing_frame_node(.suspend_expression);

            return generator.fail_node_notes(.suspend_nested, frame.node, &.{
                generator.note_node(.other_suspend_block, outer),
            });
        }

        var held = scope;

        held.suspend_scope = true;
        frame.stage = 1;

        var plan = generator.plan_generate(&frame.plan, held, .of(.none), .body) orelse return;

        plan.depth = frame.plan.depth + 1;
        generator.visit(generator.child_first(frame.node), &plan);
    }

    fn visit_if(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const shape = generator.conditional_of(node);
        const target = generator.switch_on_capture(
            .{ .capture = shape.error_token, .node = shape.otherwise },
            false,
        ) orelse return;

        if (target == none) return generator.enter(.if_expression, node, plan);

        generator.enter_variant(.switch_expression, node, plan, variant_if);
    }

    fn visit_catch(generator: *Generator, node: u32, plan: *const Plan) void {
        assert(node < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const capture = generator.own_token(node, .identifier);
        const right = generator.sibling_next(generator.child_first(node));
        const target = generator.switch_on_capture(
            .{ .capture = capture, .node = right },
            false,
        ) orelse return;

        if (target == none) return generator.enter(.catch_expression, node, plan);

        generator.enter_variant(.switch_expression, node, plan, variant_catch);
    }

    fn switch_on_capture(
        generator: *Generator,
        candidate: CaptureSwitch,
        labeled: bool,
    ) ?u32 {
        assert(candidate.node == none or candidate.node < generator.input.tree.count());
        assert(candidate.capture == none or candidate.capture < generator.input.tokens.len);

        if (candidate.node == none) return none;
        if (candidate.capture == none) return none;
        if (generator.kind_of(candidate.node) != .@"switch") return none;
        if ((generator.label_of(candidate.node) != none) != labeled) return none;

        const condition = generator.child_first(candidate.node);

        if (generator.kind_of(condition) != .identifier_node) return none;

        const token = generator.own_token(condition, .identifier);
        const equal = generator.names_equal_checked(.{
            .first = candidate.capture,
            .second = token,
        }) orelse return null;

        if (equal) return candidate.node;

        return none;
    }

    fn step_catch(generator: *Generator) void {
        const frame = generator.top();
        const left = generator.child_first(frame.node);
        const right = generator.sibling_next(left);

        switch (frame.stage) {
            0 => {
                const result = frame.plan.result.operand();
                const scope = generator.generate_keep(
                    generator.generate_at(frame.plan.generate),
                ) orelse return;
                var plan = generator.plan_same(&frame.plan, result, .expression);

                plan.generate = scope;
                plan.depth = frame.plan.depth + 1;
                frame.inner = plan;
                plan.reachable = right;
                frame.stage = 1;
                generator.visit(left, &plan);
            },
            1 => generator.catch_else(frame, right),
            else => {
                generator.locals_check(frame.mark_entries);
                generator.finish(false);
            },
        }
    }

    fn catch_else(generator: *Generator, frame: *Frame, right: u32) void {
        assert(right < generator.input.tree.count());

        const capture = generator.own_token(frame.node, .identifier);
        const scope = generator.generate_child(
            generator.generate_at(frame.inner.generate),
        ) orelse return;
        var plan = generator.plan_same(&frame.plan, frame.plan.result.branch(), .body);

        plan.generate = scope;
        plan.depth = frame.plan.depth + 1;
        plan.flags.hint = true;
        frame.stage = 2;

        if (capture != none) {
            if (std.mem.eql(u8, generator.token_text(capture), "_")) {
                generator.report_token(.capture_error_discard, capture);
            } else {
                if (!generator.identifier_valid(capture)) return;
                if (!generator.shadow_check(
                    .{ .head = plan.head, .token = capture },
                    .capture,
                    frame.plan.depth,
                )) return;

                const head = generator.local_push(&plan, capture, .capture, .local_value);

                plan.head = head orelse return;
            }

            const peer = generator.switch_on_capture(
                .{ .capture = capture, .node = right },
                true,
            ) orelse return;

            if (peer != none) {
                plan.mode = .expression;
                plan.flags.hint = false;

                return generator.enter_variant(.switch_expression, peer, &plan, variant_peer);
            }
        }

        generator.visit(right, &plan);
    }

    fn conditional_of(generator: *const Generator, node: u32) Conditional {
        assert(node < generator.input.tree.count());

        var shape: Conditional = .{
            .condition = none,
            .continuation = none,
            .error_token = none,
            .otherwise = none,
            .payload = none,
            .then = none,
        };
        var items = generator.items_of(node);
        var previous: Kind = .if_keyword;
        var otherwise = false;

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .node => |child| {
                    if (shape.condition == none) {
                        shape.condition = child;
                    } else if (previous == .paren_open) {
                        shape.continuation = child;
                    } else if (otherwise) {
                        shape.otherwise = child;
                    } else {
                        shape.then = child;
                    }

                    previous = .if_keyword;
                },
                .token => |token| {
                    const kind = generator.token_kind(token);
                    const captured = previous == .pipe and (kind == .identifier or kind == .star);

                    if (kind == .else_keyword) otherwise = true;

                    if (captured) {
                        if (otherwise) {
                            shape.error_token = token;
                        } else {
                            shape.payload = token;
                        }
                    }

                    previous = kind;
                },
            }
        }

        assert(shape.condition != none);
        assert(shape.then != none);

        return shape;
    }

    fn capture_identifier(generator: *const Generator, token: u32) u32 {
        assert(token < generator.input.tokens.len);

        if (!generator.token_is(token, .star)) return token;

        const identifier = generator.token_next(token);

        assert(generator.token_is(identifier, .identifier));

        return identifier;
    }

    fn is_underscore(generator: *const Generator, token: u32) bool {
        assert(generator.token_is(token, .identifier));

        return std.mem.eql(u8, generator.token_text(token), "_");
    }

    fn capture_push(generator: *Generator, plan: *Plan, token: u32, category: Category) bool {
        assert(generator.token_is(token, .identifier));

        if (!generator.identifier_valid(token)) return false;
        if (!generator.shadow_check(
            .{ .head = plan.head, .token = token },
            category,
            plan.depth,
        )) return false;

        plan.head = generator.local_push(plan, token, category, .local_value) orelse return false;

        return true;
    }

    fn payload_push(generator: *Generator, plan: *Plan, payload: u32) bool {
        if (payload == none) return true;

        const identifier = generator.capture_identifier(payload);

        if (!generator.is_underscore(identifier)) {
            return generator.capture_push(plan, identifier, .capture);
        }

        if (identifier != payload) {
            generator.fail_token(.pointer_discard, payload);
            return false;
        }

        return true;
    }

    fn condition_result(generator: *const Generator, shape: *const Conditional) Result {
        assert(shape.condition != none);

        if (generator.token_is(shape.payload, .star)) return .of(.reference);
        if (shape.payload != none) return .of(.none);
        if (shape.error_token != none) return .of(.none);

        return .of(.typed);
    }

    fn plan_branch(generator: *Generator, base: *const Plan, result: Result) ?Plan {
        assert(base.generate < generator.scratch.gens.count());
        assert(result.location != .destructure or result.owner != none);

        var plan = generator.plan_sub(base, result, .body) orelse return null;

        plan.flags.hint = true;

        assert(plan.depth == base.depth + 1);

        return plan;
    }

    fn step_if(generator: *Generator) void {
        const frame = generator.top();
        const shape = generator.conditional_of(frame.node);

        switch (frame.stage) {
            0 => {
                const result = generator.condition_result(&shape);
                const plan = generator.plan_sub(&frame.plan, result, .expression) orelse return;

                frame.stage = 1;
                generator.visit(shape.condition, &plan);
            },
            1 => {
                const branch = frame.plan.result.branch();
                var plan = generator.plan_branch(&frame.plan, branch) orelse return;

                if (!generator.payload_push(&plan, shape.payload)) return;

                frame.stage = 2;
                generator.visit(shape.then, &plan);
            },
            2 => generator.if_otherwise(frame, &shape),
            else => {
                generator.locals_check(frame.mark_entries);
                generator.finish(false);
            },
        }
    }

    fn if_otherwise(generator: *Generator, frame: *Frame, shape: *const Conditional) void {
        assert(shape.condition != none);
        assert(shape.then != none);

        generator.locals_check(frame.mark_entries);
        generator.locals_release(.{
            .binding_base = frame.mark_bindings,
            .entry_base = frame.mark_entries,
        });

        if (shape.otherwise == none) return generator.finish(false);

        const capture = shape.error_token;
        var plan = generator.plan_branch(&frame.plan, frame.plan.result.branch()) orelse return;

        frame.stage = 3;

        if (capture != none) {
            if (!generator.is_underscore(capture)) {
                if (!generator.capture_push(&plan, capture, .capture)) return;
            }
        }

        const peer = generator.switch_on_capture(
            .{ .capture = capture, .node = shape.otherwise },
            true,
        ) orelse return;

        if (peer == none) return generator.visit(shape.otherwise, &plan);

        plan.mode = .expression;
        plan.flags.hint = false;
        generator.enter_variant(.switch_expression, peer, &plan, variant_peer);
    }

    fn loop_open(generator: *Generator, frame: *Frame) bool {
        const label = generator.label_of(frame.node);

        if (label != none) {
            if (!generator.label_check(&frame.plan, label)) return false;
        }

        const inline_token = generator.own_token(frame.node, .inline_keyword);

        if (inline_token != none) {
            if (generator.generate_at(frame.plan.generate).comptime_scope) {
                generator.report_token(.inline_redundant, inline_token);
            }
        }

        return true;
    }

    fn loop_push(generator: *Generator, frame: *Frame) bool {
        assert(generator.scratch.entries.count() == frame.mark_entries);

        const entry = generator.generate_entry(
            &frame.plan,
            none,
            frame.plan.result.branch(),
        ) orelse return false;

        assert(entry == frame.mark_entries);

        return true;
    }

    fn loop_activate(generator: *Generator, frame: *const Frame) void {
        const entry = generator.entry_at(frame.mark_entries);

        assert(entry.tag == .generate);

        entry.data = generator.label_of(frame.node);
        entry.flags.unlabeled_allowed = true;
        entry.detail.generate.target = .loop;
    }

    fn loop_deactivate(generator: *Generator, frame: *const Frame) void {
        const entry = generator.entry_at(frame.mark_entries);

        assert(entry.tag == .generate);

        entry.flags.unlabeled_allowed = false;
        entry.detail.generate.target = .none;
    }

    fn loop_plan(generator: *Generator, frame: *const Frame, depth: u16, mode: Mode) ?Plan {
        assert(depth > frame.plan.depth);

        var plan = generator.plan_sub(&frame.plan, .of(.none), mode) orelse return null;

        plan.depth = depth;
        plan.enclosing = frame.mark_entries;
        plan.head = frame.mark_entries;

        assert(plan.enclosing < generator.scratch.entries.count());

        return plan;
    }

    fn loop_release(generator: *Generator, frame: *const Frame) void {
        generator.locals_check(frame.mark_entries + 1);
        generator.locals_release(.{
            .binding_base = frame.mark_bindings,
            .entry_base = frame.mark_entries + 1,
        });
        generator.loop_deactivate(frame);
    }

    fn loop_close(generator: *Generator, frame: *Frame, unused: CompileErrorKind) void {
        const entry = generator.entry_at(frame.mark_entries).*;

        assert(entry.tag == .generate);

        generator.locals_check(frame.mark_entries + 1);

        if (entry.data != none) {
            if (!entry.flags.label_used) generator.report_token(unused, entry.data);
        }

        generator.finish(false);
    }

    fn step_while(generator: *Generator) void {
        const frame = generator.top();
        const shape = generator.conditional_of(frame.node);

        switch (frame.stage) {
            0 => {
                if (!generator.loop_open(frame)) return;
                if (!generator.loop_push(frame)) return;

                var plan = generator.loop_plan(frame, frame.plan.depth + 2, .body) orelse return;

                plan.result = generator.condition_result(&shape);
                frame.stage = 1;
                generator.visit(shape.condition, &plan);
            },
            1 => generator.while_then(frame, &shape),
            2 => {
                var plan = generator.loop_plan(frame, frame.plan.depth + 4, .body) orelse return;

                plan.head = frame.inner.head;
                plan.flags.hint = true;
                frame.stage = 3;
                generator.visit(shape.then, &plan);
            },
            3 => generator.while_otherwise(frame, &shape),
            else => generator.loop_close(frame, .label_while_unused),
        }
    }

    fn while_then(generator: *Generator, frame: *Frame, shape: *const Conditional) void {
        assert(shape.condition != none);
        assert(shape.then != none);

        var plan = generator.loop_plan(frame, frame.plan.depth + 3, .expression) orelse return;

        if (!generator.payload_push(&plan, shape.payload)) return;

        generator.loop_activate(frame);
        frame.inner.head = plan.head;
        frame.stage = 2;

        if (shape.continuation == none) return;

        generator.visit(shape.continuation, &plan);
    }

    fn while_otherwise(generator: *Generator, frame: *Frame, shape: *const Conditional) void {
        assert(shape.condition != none);
        assert(shape.then != none);

        generator.loop_release(frame);
        frame.stage = 4;

        if (shape.otherwise == none) return;

        const capture = shape.error_token;
        var plan = generator.loop_plan(frame, frame.plan.depth + 3, .body) orelse return;

        plan.result = generator.entry_at(frame.mark_entries).result_of();
        plan.flags.hint = true;

        if (capture != none) {
            if (!generator.is_underscore(capture)) {
                if (!generator.capture_push(&plan, capture, .capture)) return;
            }
        }

        generator.visit(shape.otherwise, &plan);
    }

    fn for_body(generator: *const Generator, frame: *const Frame) u32 {
        var child = generator.child_first(frame.node);

        assert(frame.limit != none);

        while (child != none) : (child = generator.sibling_next(child)) {
            if (generator.input.tree.at(child).token_start > frame.limit) return child;
        }

        unreachable;
    }

    fn for_is_input(generator: *const Generator, frame: *const Frame, node: u32) bool {
        assert(frame.limit != none);

        if (node == none) return false;

        return generator.input.tree.at(node).token_start < frame.limit;
    }

    fn step_for(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => {
                if (!generator.loop_open(frame)) return;

                frame.limit = generator.own_token(frame.node, .paren_close);
                frame.extra = generator.own_token_after(frame.node, .pipe);
                frame.cursor = generator.child_first(frame.node);
                frame.stage = 1;
                generator.divert_end(frame.plan.generate);
            },
            1 => generator.for_input(frame),
            2 => generator.for_range_end(frame),
            3 => generator.for_then(frame),
            4 => {
                const otherwise = generator.sibling_next(generator.for_body(frame));

                generator.loop_release(frame);
                frame.stage = 5;

                if (otherwise == none) return;

                var plan = generator.loop_plan(frame, frame.plan.depth + 3, .body) orelse return;

                plan.result = generator.entry_at(frame.mark_entries).result_of();
                plan.flags.hint = true;
                generator.visit(otherwise, &plan);
            },
            else => generator.loop_close(frame, .label_for_unused),
        }
    }

    fn for_input(generator: *Generator, frame: *Frame) void {
        const input = frame.cursor;

        if (!generator.for_is_input(frame, input)) return generator.for_inputs_close(frame);

        const capture = frame.extra;
        const by_reference = generator.token_is(capture, .star);
        const identifier = if (by_reference) generator.token_next(capture) else capture;

        if (!generator.token_is(identifier, .identifier)) {
            return generator.fail_node(.for_input_uncaptured, input);
        }

        const discard = generator.is_underscore(identifier);

        if (discard) {
            if (by_reference) return generator.fail_token(.pointer_discard, capture);
        }

        frame.extra = generator.token_next(generator.token_next(identifier));
        generator.divert_end_debug(frame.plan.generate);

        if (generator.kind_of(input) != .for_range) {
            const plan = generator.plan_same(&frame.plan, .of(.none), .expression);

            frame.flags.bounded = true;
            frame.cursor = generator.sibling_next(input);

            return generator.visit(input, &plan);
        }

        if (by_reference) return generator.fail_token(.capture_range_reference, identifier);

        const plan = generator.plan_same(&frame.plan, .of(.typed), .expression);

        frame.auxiliary = identifier;
        frame.stage = 2;
        generator.visit(generator.child_first(input), &plan);
    }

    fn for_range_end(generator: *Generator, frame: *Frame) void {
        const input = frame.cursor;
        const end = generator.sibling_next(generator.child_first(input));

        assert(generator.kind_of(input) == .for_range);

        frame.cursor = generator.sibling_next(input);
        frame.stage = 1;

        if (end == none) {
            if (generator.is_underscore(frame.auxiliary)) {
                generator.report_token(.for_counter_discard, frame.auxiliary);
            }

            return;
        }

        const plan = generator.plan_same(&frame.plan, .of(.typed), .expression);

        frame.flags.bounded = true;
        generator.visit(end, &plan);
    }

    fn for_inputs_close(generator: *Generator, frame: *Frame) void {
        const capture = frame.extra;
        const previous = if (capture == none) none else generator.token_previous(capture);
        const closed = generator.token_is(capture, .pipe) or generator.token_is(previous, .pipe);

        if (!closed) {
            if (capture != none) return generator.fail_token(.for_capture_extra, capture);

            const end: u32 = @intCast(generator.input.source.len);

            return generator.fail(.for_capture_extra, .{ .offset = end, .length = 0 });
        }

        if (!frame.flags.bounded) return generator.fail_node(.for_unbounded, frame.node);

        frame.stage = 3;
    }

    fn for_then(generator: *Generator, frame: *Frame) void {
        if (!generator.loop_push(frame)) return;

        generator.loop_activate(frame);

        var plan = generator.loop_plan(frame, frame.plan.depth + 3, .body) orelse return;
        var input = generator.child_first(frame.node);
        var capture = generator.own_token_after(frame.node, .pipe);

        for (0..generator.input.tree.count()) |_| {
            if (!generator.for_is_input(frame, input)) break;

            const identifier = generator.capture_identifier(capture);

            capture = generator.token_next(generator.token_next(identifier));
            input = generator.sibling_next(input);

            if (generator.is_underscore(identifier)) continue;
            if (!generator.capture_push(&plan, identifier, .capture)) return;
        }

        plan.flags.hint = true;
        frame.stage = 4;
        generator.visit(generator.for_body(frame), &plan);
    }

    fn switch_node_of(generator: *const Generator, frame: *const Frame) u32 {
        return switch (frame.variant) {
            variant_if => generator.conditional_of(frame.node).otherwise,
            variant_catch => generator.sibling_next(generator.child_first(frame.node)),
            else => frame.node,
        };
    }

    fn switch_capture_of(generator: *const Generator, frame: *const Frame) u32 {
        return switch (frame.variant) {
            variant_if => generator.conditional_of(frame.node).error_token,
            variant_catch => generator.own_token(frame.node, .identifier),
            else => none,
        };
    }

    fn switch_is_error(frame: *const Frame) bool {
        return frame.variant == variant_if or frame.variant == variant_catch or
            frame.variant == variant_peer;
    }

    fn switch_payload_of(generator: *const Generator, case: u32) u32 {
        assert(generator.kind_of(case) == .switch_case);

        const token = generator.own_token_after(case, .pipe);

        assert(token == none or token < generator.input.tokens.len);

        return token;
    }

    fn step_switch(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => generator.switch_open(frame),
            1 => generator.switch_block(frame),
            2 => {
                generator.locals_check(frame.mark_entries + 1);
                generator.locals_release(.{
                    .binding_base = frame.mark_bindings,
                    .entry_base = frame.mark_entries + 1,
                });
                frame.stage = 3;
            },
            3 => generator.switch_case_open(frame),
            4 => generator.switch_item(frame),
            5 => generator.switch_prong(frame),
            6 => {
                const base = frame.mark_entries + 1 + @intFromBool(frame.auxiliary != none);

                generator.locals_check(base);
                generator.locals_release(.{
                    .binding_base = frame.mark_bindings,
                    .entry_base = frame.mark_entries + 1,
                });
                frame.cursor = generator.sibling_next(frame.cursor);
                frame.stage = 3;
            },
            else => {
                const label = generator.label_of(generator.switch_node_of(frame));

                if (label != none) {
                    const used = generator.entry_at(frame.mark_entries).flags.label_used;

                    if (!used) generator.report_token(.label_switch_unused, label);
                }

                generator.finish(false);
            },
        }
    }

    fn switch_open(generator: *Generator, frame: *Frame) void {
        const node = generator.switch_node_of(frame);
        const capture = generator.switch_capture_of(frame);
        const label = generator.label_of(node);

        if (label != none) {
            if (!generator.label_check(&frame.plan, label)) return;
        }

        if (capture != none) {
            if (generator.is_underscore(capture)) {
                return generator.fail_token(.capture_error_discard, capture);
            }

            const plan = frame.plan;

            if (!generator.identifier_valid(capture)) return;
            if (!generator.shadow_check(
                .{ .head = plan.head, .token = capture },
                .capture,
                plan.depth,
            )) return;
        }

        if (!generator.switch_prescan(frame, node)) return;

        var result: Result = .of(if (frame.flags.reference) .reference else .none);
        var plan = generator.plan_same(&frame.plan, .of(.none), .expression);
        var operand = generator.child_first(node);

        if (frame.variant == variant_if) {
            const shape = generator.conditional_of(frame.node);

            if (generator.token_is(shape.payload, .star)) result = .of(.reference);

            operand = shape.condition;
            plan.reachable = node;
        }

        if (frame.variant == variant_catch) {
            if (frame.plan.result.referenced()) result = frame.plan.result.object();

            operand = generator.child_first(frame.node);
            plan.reachable = node;
        }

        plan.result = result;
        frame.auxiliary = capture;
        frame.stage = 1;
        generator.visit(operand, &plan);
    }

    fn switch_prescan(generator: *Generator, frame: *Frame, node: u32) bool {
        assert(node < generator.input.tree.count());

        var case = generator.sibling_next(generator.child_first(node));
        var otherwise_token: u32 = none;
        var underscore_node: u32 = none;

        while (case != none) : (case = generator.sibling_next(case)) {
            const payload = generator.switch_payload_of(case);
            const arrow = generator.own_token(case, .arrow);

            if (generator.token_is(payload, .star)) frame.flags.reference = true;

            if (generator.own_token(case, .else_keyword) != none) {
                const else_token = generator.token_previous(arrow);

                if (otherwise_token != none) {
                    generator.fail_token_notes(.switch_else_multiple, else_token, &.{
                        generator.note_token(.else_prong_previous, otherwise_token),
                    });
                    return false;
                }

                otherwise_token = else_token;
                continue;
            }

            var item = generator.child_first(case);

            while (generator.input.tree.at(item).token_start < arrow) {
                if (!generator.switch_item_check(
                    frame,
                    .{ .case = case, .item = item },
                    &underscore_node,
                )) return false;

                item = generator.sibling_next(item);
            }
        }

        return true;
    }

    fn switch_item_check(
        generator: *Generator,
        frame: *const Frame,
        entry: SwitchItem,
        underscore_node: *u32,
    ) bool {
        assert(generator.kind_of(entry.case) == .switch_case);
        assert(entry.item < generator.input.tree.count());

        switch (generator.kind_of(entry.item)) {
            .switch_range => return true,
            .string_literal => {
                generator.fail_node(.switch_string, entry.item);
                return false;
            },
            else => {},
        }

        if (!generator.is_discard(entry.item)) return true;

        if (switch_is_error(frame)) {
            const arrow = generator.own_token(entry.case, .arrow);
            const token = generator.token_previous(arrow);

            generator.fail_token_notes(.switch_underscore_error, token, &.{
                generator.note_token(.consider_else, token),
            });
            return false;
        }

        if (underscore_node.* != none) {
            generator.fail_node_notes(.switch_underscore_multiple, entry.item, &.{
                generator.note_node(.underscore_prong_previous, underscore_node.*),
            });
            return false;
        }

        if (generator.own_token(entry.case, .inline_keyword) != none) {
            generator.fail_node(.switch_underscore_inline, entry.item);
            return false;
        }

        underscore_node.* = entry.item;

        return true;
    }

    fn switch_scratch(generator: *Generator, frame: *const Frame) Plan {
        const result = generator.entry_at(frame.mark_entries).result_of();
        var plan = generator.plan_same(&frame.plan, result, .body);

        plan.generate = frame.inner.generate;
        plan.depth = frame.plan.depth + 2;
        plan.enclosing = frame.mark_entries;
        plan.head = frame.mark_entries;
        plan.flags.hint = true;
        generator.divert_end(plan.generate);

        return plan;
    }

    fn switch_block(generator: *Generator, frame: *Frame) void {
        const node = generator.switch_node_of(frame);
        const label = generator.label_of(node);
        const branch = frame.plan.result.branch();
        const entry = generator.generate_entry(&frame.plan, label, branch) orelse return;

        assert(entry == frame.mark_entries);

        if (label != none) {
            generator.entry_at(entry).detail.generate.target = .switch_continue;
            generator.entry_at(entry).flags.continue_reference = frame.flags.reference;
        }

        frame.inner = frame.plan;
        frame.inner.generate = generator.generate_keep(
            generator.generate_at(frame.plan.generate),
        ) orelse return;
        frame.cursor = generator.sibling_next(generator.child_first(node));
        frame.stage = 3;

        if (frame.variant != variant_if) return;

        const shape = generator.conditional_of(frame.node);
        var plan = generator.switch_scratch(frame);

        if (!generator.payload_push(&plan, shape.payload)) return;

        frame.stage = 2;
        generator.visit(shape.then, &plan);
    }

    fn switch_case_open(generator: *Generator, frame: *Frame) void {
        const case = frame.cursor;

        if (case == none) {
            frame.stage = 7;
            return;
        }

        frame.limit = generator.own_token(case, .arrow);
        frame.extra = generator.child_first(case);
        frame.stage = 4;

        assert(frame.limit != none);
    }

    fn switch_item_next(generator: *const Generator, item: u32) u32 {
        assert(item < generator.input.tree.count());

        const parent = generator.input.tree.at(item).parent;

        if (generator.kind_of(parent) != .switch_range) return generator.sibling_next(item);

        const next = generator.sibling_next(item);

        if (next != none) return next;

        return generator.sibling_next(parent);
    }

    fn switch_item(generator: *Generator, frame: *Frame) void {
        const item = frame.extra;
        const ended = item == none or generator.input.tree.at(item).token_start > frame.limit;

        if (ended) {
            frame.stage = 5;
            return;
        }

        if (generator.kind_of(item) == .switch_range) {
            frame.extra = generator.child_first(item);
            return;
        }

        frame.extra = generator.switch_item_next(item);

        const parent = generator.input.tree.at(item).parent;

        switch (generator.kind_of(item)) {
            .enum_literal, .error_value => {
                _ = generator.identifier_valid(generator.own_token(item, .identifier));
                return;
            },
            else => if (parent == frame.cursor) {
                if (generator.is_discard(item)) return;
            },
        }

        var plan = generator.plan_same(&frame.plan, .of(.coerced), .body);

        plan.generate = frame.inner.generate;
        generator.divert_end(plan.generate);
        generator.visit(item, &plan);
    }

    fn switch_prong(generator: *Generator, frame: *Frame) void {
        const case = frame.cursor;
        const payload = generator.switch_payload_of(case);
        var plan = generator.switch_scratch(frame);

        if (frame.auxiliary != none) {
            plan.head = generator.local_push(&plan, frame.auxiliary, .capture, .local_value) orelse
                return;
        }

        frame.stage = 6;

        if (payload != none) {
            if (!generator.switch_captures(frame, &plan, payload)) return;
        }

        generator.visit(generator.switch_body(case), &plan);
    }

    fn switch_captures(generator: *Generator, frame: *const Frame, plan: *Plan, payload: u32) bool {
        assert(payload < generator.input.tokens.len);

        const identifier = generator.capture_identifier(payload);
        const by_reference = identifier != payload;
        const discard = generator.is_underscore(identifier);

        if (discard) {
            if (by_reference) {
                generator.fail_token(.pointer_discard, payload);
                return false;
            }
        } else {
            if (!generator.capture_push(plan, identifier, .capture)) return false;
        }

        if (by_reference) {
            if (switch_is_error(frame)) {
                generator.fail_token(.switch_error_capture_reference, identifier);
                return false;
            }
        }

        const comma = generator.token_next(identifier);

        if (!generator.token_is(comma, .comma)) {
            if (discard) generator.fail_token(.capture_discard, payload);

            return !discard;
        }

        const tag = generator.token_next(comma);

        if (generator.is_underscore(tag)) {
            generator.fail_token(.capture_tag_discard, tag);
            return false;
        }

        if (!generator.identifier_valid(tag)) return false;
        if (!generator.shadow_check(
            .{ .head = plan.head, .token = tag },
            .switch_tag_capture,
            plan.depth,
        )) return false;

        if (switch_is_error(frame)) {
            generator.fail_token(.capture_tag_error_union, tag);
            return false;
        }

        plan.head = generator.local_push(plan, tag, .switch_tag_capture, .local_value) orelse
            return false;

        return true;
    }

    fn switch_body(generator: *const Generator, case: u32) u32 {
        assert(generator.kind_of(case) == .switch_case);

        var child = generator.child_first(case);
        var last = none;

        while (child != none) : (child = generator.sibling_next(child)) {
            last = child;
        }

        assert(last != none);

        return last;
    }

    fn step_builtin(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage == 0) return generator.builtin_open(frame);

        const argument = frame.cursor;
        const tag: BuiltinFn.Tag = @fromBackingInt(@intCast(frame.auxiliary));

        if (tag == .as) {
            if (frame.index == 1) frame.variant = @backingInt(generator.static_reference);
        }

        if (argument == none) {
            const value = generator.builtin_value(frame, tag);

            return generator.finish_value(&value);
        }

        const plan = generator.builtin_plan(frame, tag, frame.index) orelse return;

        frame.cursor = generator.sibling_next(argument);
        frame.index += 1;
        generator.visit(argument, &plan);
    }

    fn builtin_value(generator: *const Generator, frame: *const Frame, tag: BuiltinFn.Tag) Value {
        assert(frame.procedure == .builtin);
        assert(frame.cursor == none);

        switch (tag) {
            .as => {
                var held = generator.value_held();

                if (generator.generate_at(frame.plan.generate).diverted) return held;

                held.static_reference = static_reference_coerced(.{
                    .target = @fromBackingInt(frame.variant),
                    .value = held.static_reference,
                });

                return held;
            },
            .EnumLiteral => return .{ .appended = false, .static_reference = .primitive_type },
            .compile_error, .panic => return .{ .diverges = true },
            .trap => return .{ .diverges = true, .static_reference = .unreachable_value },
            .atomic_store,
            .branch_hint,
            .breakpoint,
            .disable_instrumentation,
            .disable_intrinsics,
            .@"export",
            .memcpy,
            .memmove,
            .memset,
            .prefetch,
            .set_eval_branch_quota,
            .set_float_mode,
            .set_runtime_safety,
            => return .{ .static_reference = .void_value },
            else => return .{},
        }
    }

    fn builtin_open(generator: *Generator, frame: *Frame) void {
        const node = frame.node;
        const token = generator.own_token(node, .builtin);
        const token_span = generator.span_token(token);
        const information = BuiltinFn.list.get(generator.token_text(token)) orelse
            return generator.fail_node_detail(.builtin_invalid, node, .{ .span = token_span });
        const count = generator.child_count(node);
        const scope = generator.generate_at(frame.plan.generate);

        if (information.param_count) |expected| {
            if (expected != count) {
                return generator.fail_node_detail(.builtin_arguments, node, .{
                    .count = .{ .expected = expected, .found = count },
                });
            }
        }

        if (information.illegal_outside_function) {
            if (!scope.function_scope) {
                return generator.fail_node_detail(
                    .builtin_outside_function,
                    node,
                    .{ .span = token_span },
                );
            }
        }

        frame.auxiliary = @backingInt(information.tag);
        frame.cursor = generator.child_first(node);
        frame.stage = 1;
        generator.builtin_check(frame, information.tag, count);
    }

    fn builtin_check(generator: *Generator, frame: *Frame, tag: BuiltinFn.Tag, count: u32) void {
        assert(@backingInt(tag) < BuiltinFn.list.values().len);
        assert(count == generator.child_count(frame.node));

        const scope = generator.generate_at(frame.plan.generate);
        const typed = frame.plan.result.has_type();

        switch (tag) {
            .frame_address => generator.allocate(&frame.plan.result, .frame_address),
            .branch_hint => if (!frame.plan.flags.hint) {
                return generator.fail_node(.branch_hint_position, frame.node);
            },
            .TypeOf => if (count == 0) {
                return generator.fail_node(.builtin_arguments_one_min, frame.node);
            },
            .min, .max => if (count < 2) {
                return generator.fail_node_detail(.builtin_arguments_two_min, frame.node, .{
                    .count = .{ .expected = 2, .found = count },
                });
            },
            .in_comptime => if (scope.comptime_scope) {
                return generator.fail_node(.in_comptime_redundant, frame.node);
            },
            .c_va_start => if (!scope.variadic) {
                return generator.fail_node(.c_variadic_start, frame.node);
            },
            .bit_cast,
            .int_from_float,
            .float_from_int,
            .ptr_from_int,
            .enum_from_int,
            .float_cast,
            .int_cast,
            .truncate,
            .error_cast,
            .from_backing_int,
            .splat,
            .field_parent_ptr,
            => if (!typed) {
                return generator.fail_result_type(frame, cast_builtin(tag).?);
            },
            .import => return generator.builtin_import(frame),
            .ptr_cast,
            .align_cast,
            .addrspace_cast,
            .const_cast,
            .volatile_cast,
            => return generator.builtin_cast(frame),
            else => {},
        }

        if (tag != .TypeOf) return;

        var held_scope = scope;

        held_scope.comptime_scope = false;

        if (count == 1) held_scope.typeof_scope = true;

        frame.inner = generator.plan_same(&frame.plan, .of(.none), .expression);
        frame.inner.generate = generator.generate_keep(held_scope) orelse return;
        frame.inner.depth = frame.plan.depth + 1;
    }

    fn builtin_import(generator: *Generator, frame: *Frame) void {
        const operand = generator.child_first(frame.node);

        assert(operand != none);

        if (generator.kind_of(operand) != .string_literal) {
            return generator.fail_node(.import_operand, operand);
        }

        const token = generator.own_token_first(operand);
        const literal = generator.string_scan(token) orelse return;

        if (literal.has_null) return generator.fail_token(.import_path_null, token);
        if (literal.length == 0) return generator.fail_token(.import_path_empty, token);

        frame.cursor = none;
    }

    fn builtin_cast(generator: *Generator, frame: *Frame) void {
        var node = frame.node;
        var flags: u8 = 0;
        var depth: u32 = 0;

        while (depth < generator.input.tree.count()) : (depth += 1) {
            const kind = generator.kind_of(node);

            if (kind == .grouped_expression) {
                node = generator.child_first(node);
                continue;
            }

            if (kind != .builtin_call) break;

            const count = generator.child_count(node);

            if (count == 0) break;
            if (count > 2) break;

            const token = generator.own_token(node, .builtin);
            const information = BuiltinFn.list.get(generator.token_text(token)) orelse break;

            if ((information.param_count orelse 0) != count) break;

            if (count == 2) {
                if (information.tag != .field_parent_ptr) break;
                if (flags & cast_pointer != 0) break;

                return generator.builtin_parent(frame, node);
            }

            const bit = cast_bit(information.tag);

            if (bit == 0) break;

            if (flags & bit != 0) {
                return generator.fail_node_detail(.builtin_redundant, node, .{
                    .span = generator.span_token(token),
                });
            }

            flags |= bit;
            node = generator.child_first(node);
        }

        assert(flags != 0);

        const result_free = flags & ~(cast_constant | cast_volatile) == 0;

        if (!result_free) {
            if (!frame.plan.result.has_type()) {
                return generator.fail_result_type(frame, cast_flags_builtin(flags));
            }
        }

        frame.auxiliary = @backingInt(BuiltinFn.Tag.ptr_cast);
        frame.cursor = node;

        assert(generator.sibling_next(node) == none);
    }

    fn builtin_parent(generator: *Generator, frame: *Frame, node: u32) void {
        assert(generator.child_count(node) == 2);

        if (!frame.plan.result.has_type()) {
            return generator.fail_result_type(frame, .align_cast);
        }

        frame.auxiliary = @backingInt(BuiltinFn.Tag.field_parent_ptr);
        frame.cursor = generator.child_first(node);
    }

    fn fail_result_type(generator: *Generator, frame: *const Frame, builtin: CastBuiltin) void {
        assert(frame.node < generator.input.tree.count());

        const detail: Detail = .{ .builtin = builtin };

        if (frame.plan.result.location == .destructure) {
            const destructure = frame.plan.result.owner;

            assert(destructure < generator.input.tree.count());

            return generator.fail_node_detail_notes(.result_type_unknown, frame.node, detail, &.{
                generator.note_node(.destructure_no_result_type, destructure),
                generator.note_node(.use_as_result_type, frame.node),
            });
        }

        generator.fail_node_detail_notes(.result_type_unknown, frame.node, detail, &.{
            generator.note_node(.use_as_result_type, frame.node),
        });
    }

    fn builtin_plan(
        generator: *Generator,
        frame: *const Frame,
        tag: BuiltinFn.Tag,
        index: u32,
    ) ?Plan {
        assert(index == frame.index);
        assert(index < generator.input.tree.count());
        assert(index < builtin_parameter_bounds.get(tag));

        if (builtin_prepares(tag, index)) generator.divert_end(frame.plan.generate);
        if (builtin_traces(tag)) generator.divert_end_debug(frame.plan.generate);

        var plan = generator.plan_same(&frame.plan, .of(.none), .expression);

        switch (builtin_argument(tag, index)) {
            .comptime_none => plan.mode = .comptime_expression,
            .comptime_typed => {
                plan.mode = .comptime_expression;
                plan.result = .of(.typed);
            },
            .float => if (frame.plan.result.has_type()) {
                generator.divert_end(frame.plan.generate);
                plan.result = .of(.typed);
            },
            .none => {},
            .object => plan.result = frame.plan.result.object(),
            .reachable_none => plan.reachable = frame.node,
            .reachable_typed => {
                plan.reachable = frame.node;
                plan.result = .of(.typed);
            },
            .typed => plan.result = .of(.typed),
        }

        if (tag != .TypeOf) return plan;

        var held = frame.inner;

        held.reachable = plan.reachable;

        return held;
    }

    fn initializer_close(generator: *Generator, frame: *const Frame) void {
        const typed = generator.initializer_type(frame.node) != none;
        const array = generator.kind_of(frame.node) == .array_init;
        const discards = frame.plan.result.location == .discard and (array or !typed);
        const consumed = discards or frame.plan.result.location == .destructure and !typed;

        if (!consumed) return generator.finish(false);

        generator.finish_value(&.{
            .appended = false,
            .settled = true,
            .static_reference = .void_value,
        });
    }

    fn initializer_type(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        return switch (generator.kind_of(node)) {
            .struct_init, .array_init => generator.child_first(node),
            .struct_init_dot, .array_init_dot => none,
            else => unreachable,
        };
    }

    fn initializer_first(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const type_node = generator.initializer_type(node);

        if (type_node == none) return generator.child_first(node);

        return generator.sibling_next(type_node);
    }

    fn initializer_name(generator: *const Generator, value: u32) u32 {
        assert(value < generator.input.tree.count());

        const equal = generator.token_previous(generator.node_token_first(value));
        const name = generator.token_previous(equal);

        assert(generator.token_is(equal, .equal));
        assert(generator.token_is(name, .identifier));

        return name;
    }

    fn step_initializer(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => generator.initializer_open(frame),
            1 => {
                const sentinel = frame.auxiliary;

                frame.stage = 2;

                if (sentinel == none) return;

                const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

                generator.visit(sentinel, &plan);
            },
            else => generator.initializer_value(frame),
        }
    }

    fn initializer_open(generator: *Generator, frame: *Frame) void {
        const node = frame.node;
        const kind = generator.kind_of(node);
        const type_node = generator.initializer_type(node);
        const structure = kind == .struct_init or kind == .struct_init_dot;

        frame.cursor = generator.initializer_first(node);
        frame.inner = generator.plan_same(&frame.plan, .of(.typed), .expression);
        frame.stage = 1;

        if (type_node == none) return generator.initializer_untyped(frame, structure);

        const type_plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);
        const named = structure and frame.cursor != none;

        if (generator.kind_of(type_node) == .array_type) {
            const shape = generator.array_shape_of(type_node);

            if (named) return generator.fail_node(.struct_init_array, type_node);
            if (!generator.is_discard(shape.length)) return generator.visit(type_node, &type_plan);

            frame.auxiliary = shape.sentinel;
            return generator.visit(shape.element, &type_plan);
        }

        if (named) {
            if (!generator.initializer_names(frame)) return;
        }

        generator.visit(type_node, &type_plan);
    }

    fn initializer_untyped(generator: *Generator, frame: *Frame, structure: bool) void {
        const result = frame.plan.result;

        frame.stage = 2;
        generator.allocate(&result, .initializer);

        if (structure) {
            if (frame.cursor == none) {
                if (result.location == .destructure) {
                    return generator.fail_node_notes(.destructure_empty, frame.node, &.{
                        generator.note_node(.result_destructured_here, result.owner),
                    });
                }

                const coerced = result.has_type();

                if (coerced) return generator.finish(false);

                return generator.finish_value(&.{
                    .appended = false,
                    .static_reference = .empty_tuple,
                });
            }

            if (!generator.initializer_names(frame)) return;
        }

        switch (result.location) {
            .inferred_pointer, .none, .reference, .reference_constant => {
                frame.inner.result = .of(.none);
            },
            .discard => frame.inner.result = .of(.discard),
            .coerced, .reference_typed, .typed => {},
            .pointer => {},
            .destructure => {
                if (structure) {
                    return generator.fail_node_notes(.destructure_struct, frame.node, &.{
                        generator.note_node(.result_destructured_here, result.owner),
                    });
                }

                const count = generator.destructure_count(result.owner);
                const found = generator.child_count(frame.node);

                if (found != count) {
                    return generator.fail_node_detail_notes(.destructure_count, frame.node, .{
                        .count = .{ .expected = count, .found = found },
                    }, &.{
                        generator.note_node(.result_destructured_here, result.owner),
                    });
                }

                frame.variant = variant_destructure;
            },
        }
    }

    fn initializer_names(generator: *Generator, frame: *const Frame) bool {
        const base = generator.scratch.bindings.count();
        var value = frame.cursor;
        var duplicate = false;

        while (value != none) : (value = generator.sibling_next(value)) {
            const name = generator.initializer_name(value);

            if (!generator.identifier_valid(name)) return false;

            const bound = generator.bind(.init_field, .{
                .owner = none,
                .token = name,
            }) orelse return false;

            if (bound.existing) {
                generator.scratch.slots[bound.slot].duplicate = true;
                duplicate = true;
            }
        }

        if (!duplicate) {
            generator.unbind_to(base);
            return true;
        }

        value = frame.cursor;

        while (value != none) : (value = generator.sibling_next(value)) {
            const name = generator.initializer_name(value);
            const slot = generator.slot_of(.init_field, name);

            if (slot.duplicate) {
                if (slot.token == name) {
                    generator.report_initializer_duplicate(frame, .{
                        .name = name,
                        .value = value,
                    });
                }
            }
        }

        generator.abort();

        return false;
    }

    fn report_initializer_duplicate(
        generator: *Generator,
        frame: *const Frame,
        first: DuplicateField,
    ) void {
        assert(first.value < generator.input.tree.count());
        assert(first.name < generator.input.tokens.len);

        if (generator.completion != .complete) return;
        if (generator.errors.full()) return generator.halt(.errors_full);

        const note_start = generator.notes.count();
        var pushed: u16 = 0;
        var other = generator.sibling_next(first.value);

        while (other != none) : (other = generator.sibling_next(other)) {
            const name = generator.initializer_name(other);

            if (!generator.names_equal(.{ .first = first.name, .second = name })) continue;
            if (pushed == std.math.maxInt(u16)) break;
            if (!generator.note_push(generator.note_token(.duplicate_name, name))) break;

            pushed += 1;
        }

        if (pushed < std.math.maxInt(u16)) {
            const declared = generator.note_node(
                .{ .container_declared_here = .@"struct" },
                frame.node,
            );

            if (generator.note_push(declared)) pushed += 1;
        }

        const span = generator.span_token(first.name);

        generator.report_entry_ranged(
            .struct_field_duplicate,
            .{ .main = span.offset, .span = span },
            .none,
            note_start,
            pushed,
        );
    }

    fn initializer_value(generator: *Generator, frame: *Frame) void {
        const value = frame.cursor;

        if (value == none) return generator.initializer_close(frame);

        var plan = frame.inner;

        if (plan.result.has_type()) generator.divert_end(plan.generate);

        if (frame.variant == variant_destructure) {
            const destructure = frame.plan.result.owner;

            plan.result = .of(generator.destructure_location(.{
                .index = frame.index,
                .node = destructure,
            }));
        }

        frame.cursor = generator.sibling_next(value);
        frame.index += 1;
        generator.visit(value, &plan);
    }

    fn step_container(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => generator.container_open(frame),
            1 => {
                const argument = frame.auxiliary;

                frame.stage = 2;

                if (argument == none) return;

                generator.visit(argument, &frame.inner);
            },
            2 => generator.container_member(frame),
            3 => generator.container_alignment(frame),
            4 => generator.container_value(frame),
            5 => generator.container_field_close(frame),
            6 => generator.tuple_member(frame),
            7 => generator.tuple_value(frame),
            else => unreachable,
        }
    }

    fn container_open(generator: *Generator, frame: *Frame) void {
        const shape = generator.container_shape(frame.node);

        frame.variant = @backingInt(shape.kind);
        frame.auxiliary = shape.argument;
        frame.cursor = generator.container_members(frame.node, shape);

        switch (shape.kind) {
            .@"enum" => {
                if (shape.layout_token != none) {
                    return generator.fail_token(.enum_layout, shape.layout_token);
                }

                _ = generator.container_namespace(frame, shape.kind);
            },
            .@"opaque" => {
                if (!generator.container_namespace(frame, shape.kind)) return;
                if (shape.layout_token == none) return;

                generator.fail_token(.opaque_layout, shape.layout_token);
            },
            .@"struct" => generator.container_struct(frame, shape),
            .@"union" => generator.container_union(frame, shape),
        }
    }

    fn container_struct(generator: *Generator, frame: *Frame, shape: ContainerShape) void {
        assert(shape.kind == .@"struct");

        var member = frame.cursor;

        while (member != none) : (member = generator.sibling_next(member)) {
            if (generator.kind_of(member) != .container_field) continue;
            if (!generator.field_of(member, false).tuple_like) continue;

            if (generator.kind_of(frame.node) == .root) {
                return generator.fail_node(.file_tuple, member);
            }

            return generator.tuple_open(frame, shape);
        }

        if (frame.cursor == none) {
            if (shape.argument == none) return generator.finish(false);
        }

        if (!generator.container_namespace(frame, .@"struct")) return;
        if (shape.argument == none) return;
        if (shape.layout == .@"packed") return;

        generator.fail_node(.backing_integer_non_packed, shape.argument);
    }

    fn container_union(generator: *Generator, frame: *Frame, shape: ContainerShape) void {
        assert(shape.kind == .@"union");

        if (shape.argument != none) {
            const failure: CompileErrorKind = .{ .union_enum_tag_layout = .@"extern" };

            if (shape.layout == .@"extern") return generator.fail_node(failure, shape.argument);
        }

        if (shape.enum_token != none) {
            if (shape.layout) |layout| {
                return generator.fail_token(.{ .union_enum_tag_layout = layout }, shape.enum_token);
            }
        }

        _ = generator.container_namespace(frame, .@"union");
    }

    fn container_namespace(generator: *Generator, frame: *Frame, kind: ContainerKind) bool {
        const parent = generator.generate_at(frame.plan.generate);
        const inherited: Gen = .{
            .comptime_scope = true,
            .variadic = parent.variadic,
            .within_function = parent.within_function,
        };
        const scope = generator.generate_keep(inherited) orelse return false;
        const namespace_id = generator.namespace_next;

        assert(namespace_id < none);

        generator.namespace_next += 1;

        const entry = generator.entry_push(&.{
            .data = frame.node,
            .depth = frame.plan.depth + 1,
            .detail = .{ .namespace = .{ .captures = 0, .id = namespace_id } },
            .flags = .{ .maybe_generic = parent.within_function },
            .namespaces = generator.namespaces_of(frame.plan.enclosing) + 1,
            .parent = frame.plan.enclosing,
            .tag = .namespace,
        }) orelse return false;

        assert(entry == frame.mark_entries);

        frame.inner = .{
            .depth = frame.plan.depth + 2,
            .enclosing = entry,
            .generate = scope,
            .head = entry,
            .reachable = none,
            .result = .of(.typed),
            .flags = .{},
            .mode = .comptime_expression,
        };
        frame.stage = 1;

        if (!generator.container_scan(frame, kind)) return false;

        var member = frame.cursor;

        while (member != none) : (member = generator.sibling_next(member)) {
            const name = generator.member_name(member, false);

            if (name.space != .member) continue;
            if (name.field) continue;
            if (name.token == none) continue;

            _ = generator.bind(.binding, .{
                .owner = entry,
                .token = name.token,
            }) orelse return false;
        }

        return true;
    }

    fn container_scan(generator: *Generator, frame: *Frame, kind: ContainerKind) bool {
        const base = generator.scratch.bindings.count();
        const convert = kind == .@"enum" or kind == .@"union";
        var member = frame.cursor;
        var scan: Scan = .{
            .duplicate = false,
            .fields = 0,
            .invalid = false,
            .underscore = false,
        };

        while (member != none) : (member = generator.sibling_next(member)) {
            if (!generator.container_scan_member(frame, member, convert, &scan)) return false;
        }

        if (scan.duplicate) {
            generator.container_duplicates(frame, kind);
            generator.abort();
            return false;
        }

        generator.unbind_to(base);

        if (scan.invalid) {
            generator.abort();
            return false;
        }

        frame.extra = scan.fields - @intFromBool(scan.underscore);

        return true;
    }

    fn container_scan_member(
        generator: *Generator,
        frame: *const Frame,
        member: u32,
        convert: bool,
        scan: *Scan,
    ) bool {
        assert(member < generator.input.tree.count());

        if (generator.kind_of(member) == .container_field) {
            const field = generator.field_of(member, convert);

            scan.fields += 1;

            if (std.mem.eql(u8, generator.token_text(field.main), "_")) scan.underscore = true;
        }

        const name = generator.member_name(member, convert);

        if (name.missing) {
            generator.report_node(.function_name_missing, member);
            scan.invalid = true;
            return true;
        }

        if (name.token == none) return true;

        if (name.space == .test_name) {
            const literal = generator.string_scan(name.token) orelse return false;

            if (literal.has_null) return true;
        } else {
            if (!generator.identifier_valid(name.token)) return false;
        }

        const bound = generator.bind(name.space, .{ .owner = none, .token = name.token }) orelse
            return false;

        if (bound.existing) {
            generator.scratch.slots[bound.slot].duplicate = true;
            scan.duplicate = true;
            return true;
        }

        if (name.space != .member) return true;
        if (name.field) return true;

        const token = name.token;
        const text = generator.token_text(token);

        if (text[0] != '@') {
            if (is_primitive(text)) {
                const note = generator.note_token(.consider_quoted_identifier, token);

                generator.report_token_notes(.primitive_shadow, token, &.{note});
                scan.invalid = true;
                return true;
            }
        }

        if (generator.declaration_shadow(.{ .head = frame.plan.head, .token = token })) |shadowed| {
            const category = shadowed.flags.category;
            const note = generator.note_token(.declaration_previous, shadowed.data);

            generator.report_token_notes(.{ .declaration_shadows = category }, token, &.{note});
            scan.invalid = true;
        }

        return true;
    }

    fn container_duplicates(generator: *Generator, frame: *const Frame, kind: ContainerKind) void {
        const convert = kind == .@"enum" or kind == .@"union";
        const spaces = [_]Space{ .member, .test_name, .decltest };

        for (spaces) |space| {
            var member = frame.cursor;

            while (member != none) : (member = generator.sibling_next(member)) {
                const name = generator.member_name(member, convert);

                if (name.space != space) continue;
                if (name.token == none) continue;

                if (space == .test_name) {
                    if (is_null_test_string(generator.token_text(name.token))) continue;
                }

                const slot = generator.slot_of(space, name.token);

                if (!slot.duplicate) continue;
                if (slot.token != name.token) continue;

                generator.report_container_duplicate(frame, kind, space, .{
                    .member = member,
                    .token = name.token,
                });
            }
        }
    }

    fn report_container_duplicate(
        generator: *Generator,
        frame: *const Frame,
        kind: ContainerKind,
        space: Space,
        first: DuplicateMember,
    ) void {
        assert(first.member < generator.input.tree.count());
        assert(first.token < generator.input.tokens.len);

        if (generator.completion != .complete) return;
        if (generator.errors.full()) return generator.halt(.errors_full);

        const convert = kind == .@"enum" or kind == .@"union";
        const note_kind: NoteKind = switch (space) {
            .member => .duplicate_name,
            .test_name => .duplicate_test,
            .decltest => .duplicate_decltest,
            else => unreachable,
        };
        const failure: CompileErrorKind = switch (space) {
            .member => .{ .member_duplicate = kind },
            .test_name => .test_name_duplicate,
            .decltest => .decltest_duplicate,
            else => unreachable,
        };
        const note_start = generator.notes.count();
        var pushed: u16 = 0;
        var other = generator.sibling_next(first.member);

        while (other != none) : (other = generator.sibling_next(other)) {
            const name = generator.member_name(other, convert);

            if (name.space != space) continue;
            if (name.token == none) continue;

            if (space == .test_name) {
                if (is_null_test_string(generator.token_text(name.token))) continue;
            }

            if (!generator.names_equal(.{ .first = first.token, .second = name.token })) continue;
            if (pushed == std.math.maxInt(u16)) break;
            if (!generator.note_push(generator.note_token(note_kind, name.token))) break;

            pushed += 1;
        }

        if (pushed < std.math.maxInt(u16)) {
            const declared = generator.note_node(.{ .container_declared_here = kind }, frame.node);

            if (generator.note_push(declared)) pushed += 1;
        }

        const span = generator.span_token(first.token);

        generator.report_entry_ranged(
            failure,
            .{ .main = span.offset, .span = span },
            .none,
            note_start,
            pushed,
        );
    }

    fn member_name(generator: *const Generator, member: u32, convert: bool) MemberName {
        assert(member < generator.input.tree.count());

        var name: MemberName = .{
            .field = false,
            .missing = false,
            .space = .member,
            .token = none,
        };

        switch (generator.kind_of(member)) {
            .container_field => {
                const field = generator.field_of(member, convert);

                name.field = true;

                if (!field.tuple_like) name.token = field.main;
            },
            .var_decl => name.token = generator.declaration_of(member).name,
            .fn_decl, .fn_proto => {
                name.token = generator.function_shape(generator.function_proto(member)).name;
                name.missing = name.token == none;
            },
            .test_decl => {
                const token = generator.own_token_after(member, .test_keyword);

                if (token == none) return name;

                switch (generator.token_kind(token)) {
                    .text => name.space = .test_name,
                    .identifier => name.space = .decltest,
                    else => return name,
                }

                name.token = token;
            },
            else => {},
        }

        return name;
    }

    fn container_member(generator: *Generator, frame: *Frame) void {
        const member = frame.cursor;

        if (member == none) return generator.finish(false);

        if (generator.kind_of(member) == .container_field) {
            return generator.container_field(frame, member);
        }

        var plan = frame.inner;

        plan.depth -= 1;
        plan.result = .of(.none);
        plan.mode = .expression;
        frame.cursor = generator.sibling_next(member);
        generator.member_enter(member, &plan);
    }

    fn member_enter(generator: *Generator, member: u32, plan: *const Plan) void {
        assert(member < generator.input.tree.count());
        assert(plan.generate < generator.scratch.gens.count());

        const procedure: Procedure = switch (generator.kind_of(member)) {
            .fn_decl, .fn_proto => .function_declaration,
            .var_decl => .global_variable,
            .test_decl => .test_declaration,
            .@"comptime" => .comptime_declaration,
            else => return,
        };
        const count = generator.scratch.frames.count();

        generator.enter(procedure, member, plan);

        if (generator.scratch.frames.count() == count + 1) generator.top().flags.boundary = true;
    }

    fn container_field(generator: *Generator, frame: *Frame, member: u32) void {
        assert(generator.kind_of(member) == .container_field);

        const kind: ContainerKind = @fromBackingInt(@intCast(frame.variant));
        const field = generator.field_of(member, kind == .@"enum" or kind == .@"union");

        switch (kind) {
            .@"enum" => return generator.enum_field(frame, member, &field),
            .@"opaque" => return generator.fail_node(.opaque_field, member),
            .@"struct" => {},
            .@"union" => {
                if (field.tuple_like) {
                    return generator.fail_token(.union_field_name_missing, field.main);
                }

                if (field.comptime_token != none) {
                    return generator.fail_token(.union_field_comptime, field.comptime_token);
                }
            },
        }

        if (!generator.identifier_valid(field.main)) return;

        frame.stage = 3;

        if (field.annotation != none) return generator.visit(field.annotation, &frame.inner);
        if (kind != .@"union") return;
        if (generator.container_shape(frame.node).tagged()) return;

        generator.fail_node(.union_field_type_missing, member);
    }

    fn enum_field(generator: *Generator, frame: *Frame, member: u32, field: *const Field) void {
        assert(generator.kind_of(member) == .container_field);
        assert(field.main < generator.input.tokens.len);

        const tagged = frame.auxiliary != none;

        if (field.tuple_like) return generator.fail_token(.enum_field_name_missing, field.main);

        if (field.comptime_token != none) {
            return generator.fail_token(.enum_field_comptime, field.comptime_token);
        }

        if (field.annotation != none) {
            return generator.fail_node_notes(.enum_field_type, field.annotation, &.{
                generator.note_node(.consider_tagged_union, frame.node),
            });
        }

        if (field.alignment != none) {
            return generator.fail_node(.enum_field_align, field.alignment);
        }

        if (std.mem.eql(u8, generator.token_text(field.main), "_")) {
            if (field.value != none) return generator.fail_node(.enum_mark_value, field.value);
            if (frame.index != frame.extra) return generator.fail_node(.enum_mark_last, member);

            if (!tagged) {
                return generator.fail_node_notes(.enum_tag_type_missing, frame.node, &.{
                    generator.note_node(.marked_non_exhaustive, member),
                });
            }

            frame.cursor = generator.sibling_next(member);
            return;
        }

        frame.index += 1;

        if (!generator.identifier_valid(field.main)) return;

        frame.stage = 4;

        if (field.value == none) return;
        if (tagged) return;

        generator.fail_node_notes(.enum_value_tag_type_missing, frame.node, &.{
            generator.note_node(.tag_value_specified, field.value),
        });
    }

    fn container_alignment(generator: *Generator, frame: *Frame) void {
        const kind: ContainerKind = @fromBackingInt(@intCast(frame.variant));
        const field = generator.field_of(frame.cursor, kind == .@"union");
        var plan = frame.inner;

        frame.stage = 4;

        if (field.alignment == none) return;

        if (generator.container_shape(frame.node).layout == .@"packed") {
            const failure: CompileErrorKind = if (kind == .@"union")
                .packed_union_field_align
            else
                .packed_struct_field_align;

            return generator.fail_node(failure, field.alignment);
        }

        plan.mode = .expression;
        generator.visit(field.alignment, &plan);
    }

    fn container_value(generator: *Generator, frame: *Frame) void {
        const kind: ContainerKind = @fromBackingInt(@intCast(frame.variant));
        const field = generator.field_of(frame.cursor, kind != .@"struct");
        var plan = frame.inner;

        frame.stage = 5;

        if (field.value == none) return;

        if (kind == .@"union") {
            const shape = generator.container_shape(frame.node);
            const note = generator.note_node(.tag_value_specified, field.value);

            if (!shape.explicit()) {
                return generator.fail_node_notes(.union_tag_type_missing, frame.node, &.{note});
            }

            if (shape.enum_token == none) {
                return generator.fail_node_notes(
                    .union_tag_inferred_required,
                    frame.node,
                    &.{note},
                );
            }
        }

        plan.mode = .expression;
        generator.visit(field.value, &plan);
    }

    fn container_field_close(generator: *Generator, frame: *Frame) void {
        const kind: ContainerKind = @fromBackingInt(@intCast(frame.variant));
        const field = generator.field_of(frame.cursor, kind != .@"struct");

        frame.cursor = generator.sibling_next(frame.cursor);
        frame.stage = 2;

        if (kind != .@"struct") return;
        if (field.comptime_token == none) return;

        if (generator.container_shape(frame.node).layout) |layout| {
            const failure: CompileErrorKind = .{ .struct_field_comptime_layout = layout };

            return generator.fail_token(failure, field.comptime_token);
        }

        if (field.value != none) return;

        generator.fail_token(.comptime_field_default_missing, field.comptime_token);
    }

    fn tuple_open(generator: *Generator, frame: *Frame, shape: ContainerShape) void {
        assert(shape.kind == .@"struct");

        if (shape.layout) |layout| {
            return generator.fail_node(.{ .tuple_layout = layout }, frame.node);
        }

        if (shape.argument != none) {
            return generator.fail_node(.tuple_backing_integer, shape.argument);
        }

        var scope = generator.generate_at(frame.plan.generate);

        scope.function_scope = false;
        frame.inner = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);
        frame.inner.generate = generator.generate_keep(scope) orelse return;
        frame.stage = 6;
    }

    fn tuple_member(generator: *Generator, frame: *Frame) void {
        const member = frame.cursor;

        if (member == none) {
            if (frame.index > std.math.maxInt(u16)) {
                return generator.fail_node(.tuple_field_count, frame.node);
            }

            return generator.finish(false);
        }

        frame.index += 1;

        if (generator.kind_of(member) != .container_field) {
            const shape = generator.container_shape(frame.node);
            var candidate = generator.container_members(frame.node, shape);

            while (candidate != none) : (candidate = generator.sibling_next(candidate)) {
                if (generator.kind_of(candidate) == .container_field) break;
            }

            assert(candidate != none);

            return generator.fail_node_notes(.tuple_declaration, member, &.{
                generator.note_node(.tuple_field_here, candidate),
            });
        }

        const field = generator.field_of(member, false);
        const forced = field.comptime_token != none;

        if (!field.tuple_like) return generator.fail_token(.tuple_field_named, field.main);
        if (field.alignment != none) return generator.fail_token(.tuple_field_align, field.main);

        if (field.value == none) {
            if (forced) {
                return generator.fail_token(.comptime_field_default_missing, field.comptime_token);
            }
        } else {
            if (!forced) return generator.fail_token(.tuple_field_default, field.main);
        }

        frame.stage = 7;
        generator.visit(field.annotation, &frame.inner);
    }

    fn tuple_value(generator: *Generator, frame: *Frame) void {
        const field = generator.field_of(frame.cursor, false);

        frame.cursor = generator.sibling_next(frame.cursor);
        frame.stage = 6;

        if (field.value == none) return;

        generator.visit(field.value, &frame.inner);
    }

    fn function_proto(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        return switch (generator.kind_of(node)) {
            .fn_decl => generator.child_first(node),
            .fn_proto => node,
            else => unreachable,
        };
    }

    fn function_body(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        if (generator.kind_of(node) != .fn_decl) return none;

        const body = generator.sibling_next(generator.child_first(node));

        assert(body != none);

        return body;
    }

    fn library_check(generator: *Generator, token: u32) bool {
        if (token == none) return true;

        const literal = generator.string_scan(token) orelse return false;

        if (literal.has_null) {
            generator.fail_token(.library_name_null, token);
            return false;
        }

        if (literal.length == 0) {
            generator.fail_token(.library_name_empty, token);
            return false;
        }

        return true;
    }

    fn step_function_declaration(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => generator.function_open(frame),
            1, 2, 3 => generator.function_attribute(frame),
            4 => {
                const proto = generator.function_proto(frame.node);
                const shape = generator.function_shape(proto);

                if (shape.extern_token != none) return generator.finish(false);

                frame.cursor = generator.child_first(proto);
                frame.extra = shape.parameters + 1;
                frame.index = 0;
                frame.stage = 5;
            },
            5 => generator.function_parameter(frame),
            6 => {
                const name = frame.auxiliary;

                frame.stage = if (frame.flags.closed) 7 else 5;

                if (name == none) return;

                frame.inner.head = generator.local_push(
                    &frame.inner,
                    name,
                    .function_parameter,
                    .local_value,
                ) orelse return;
            },
            7 => generator.function_convention(frame),
            8 => generator.function_return(frame),
            9 => generator.function_body_visit(frame),
            else => {
                generator.locals_check(frame.mark_entries);
                generator.finish(false);
            },
        }
    }

    fn function_open(generator: *Generator, frame: *Frame) void {
        const proto = generator.function_proto(frame.node);
        const shape = generator.function_shape(proto);
        const body = generator.function_body(frame.node);
        const parent = generator.generate_at(frame.plan.generate);

        if (!generator.library_check(shape.library)) return;

        if (shape.calling_convention != none) {
            if (shape.inline_token != none) {
                return generator.fail_node(.callconv_inline, shape.calling_convention);
            }
        }

        if (body == none) {
            if (shape.extern_token == none) {
                return generator.fail_token(.function_body_missing, shape.fn_token);
            }

            if (shape.bang != none) {
                return generator.fail_token(.function_prototype_inferred_error, shape.bang);
            }
        }

        const scope: Gen = .{
            .comptime_scope = true,
            .variadic = parent.variadic,
            .within_function = true,
        };
        var plan = frame.plan;

        plan.depth = frame.plan.depth + 1;
        plan.generate = generator.generate_keep(scope) orelse return;
        plan.result = .of(.typed);
        plan.mode = .expression;
        frame.inner = plan;
        frame.stage = 1;

        if (shape.extern_token == none) return;

        plan.result = .of(.none);
        generator.enter_variant(.function_type, proto, &plan, variant_extern);
    }

    fn function_attribute(generator: *Generator, frame: *Frame) void {
        const shape = generator.function_shape(generator.function_proto(frame.node));
        const node = switch (frame.stage) {
            1 => shape.alignment,
            2 => shape.address_space,
            3 => shape.section,
            else => unreachable,
        };

        frame.stage += 1;

        if (node == none) return;

        generator.visit(node, &frame.inner);
    }

    fn function_parameter(generator: *Generator, frame: *Frame) void {
        const proto = generator.function_proto(frame.node);
        const parameter = generator.parameter_read(.{
            .child = frame.cursor,
            .proto = proto,
            .token = frame.extra,
        });
        const index = frame.index;

        frame.cursor = parameter.child;
        frame.extra = parameter.token;
        frame.flags.closed = parameter.closed;
        frame.auxiliary = none;
        frame.stage = 6;

        if (parameter.is_empty()) return;

        frame.index += 1;

        if (!generator.noalias_check(&parameter, index)) return;

        if (parameter.variadic_token != none) {
            frame.flags.variadic = true;
            frame.stage = 7;
            return;
        }

        if (parameter.name == none) return generator.parameter_unnamed(&parameter);

        if (!generator.is_underscore(parameter.name)) {
            const name = parameter.name;
            const inner = frame.inner;

            if (!generator.identifier_valid(name)) return;
            if (!generator.shadow_check(
                .{ .head = inner.head, .token = name },
                .function_parameter,
                inner.depth,
            )) return;

            frame.auxiliary = name;
        }

        if (parameter.type_node == none) return;

        var plan = frame.inner;

        plan.mode = .body;
        generator.visit(parameter.type_node, &plan);
    }

    fn noalias_check(generator: *Generator, parameter: *const Parameter, index: u32) bool {
        assert(index < generator.input.tree.count());
        assert(parameter.noalias_token == none or parameter.noalias_token < parameter.token);

        if (parameter.noalias_token == none) return true;
        if (index < 32) return true;

        generator.fail_token(.noalias_overflow, parameter.noalias_token);

        return false;
    }

    fn parameter_unnamed(generator: *Generator, parameter: *const Parameter) void {
        assert(parameter.name == none);

        const type_node = parameter.type_node;

        if (parameter.anytype_token != none) {
            return generator.fail_token(.parameter_name_missing, parameter.anytype_token);
        }

        assert(type_node != none);

        if (generator.kind_of(type_node) == .identifier_node) {
            const text = generator.token_text(generator.own_token(type_node, .identifier));

            if (!is_primitive(text)) {
                return generator.fail_node_notes(.parameter_name_or_type_missing, type_node, &.{
                    generator.note_node(.parameter_name_annotate, type_node),
                    generator.note_node(.parameter_type_name, type_node),
                });
            }
        }

        generator.fail_node(.parameter_name_missing, type_node);
    }

    fn parameters_hide(generator: *Generator, frame: *const Frame, hidden: bool) void {
        var index = frame.mark_entries;

        while (index < generator.scratch.entries.count()) : (index += 1) {
            const entry = generator.entry_at(index);

            assert(entry.tag == .local_value);

            entry.flags.hidden = hidden;
        }
    }

    fn function_convention(generator: *Generator, frame: *Frame) void {
        const shape = generator.function_shape(generator.function_proto(frame.node));
        var plan = frame.inner;

        frame.stage = 8;

        if (shape.calling_convention == none) return;

        generator.parameters_hide(frame, true);
        plan.head = frame.plan.head;
        generator.visit(shape.calling_convention, &plan);
    }

    fn function_return(generator: *Generator, frame: *Frame) void {
        const shape = generator.function_shape(generator.function_proto(frame.node));
        var plan = frame.inner;

        assert(shape.return_type != none);

        generator.parameters_hide(frame, false);
        frame.stage = 9;
        plan.mode = .body;
        generator.visit(shape.return_type, &plan);
    }

    fn function_body_visit(generator: *Generator, frame: *Frame) void {
        const body = generator.function_body(frame.node);
        const scope: Gen = .{
            .function_scope = true,
            .variadic = frame.flags.variadic,
            .within_function = true,
        };
        var plan = generator.plan_generate(&frame.inner, scope, .of(.none), .body) orelse return;

        plan.depth = frame.inner.depth + 1;
        plan.flags.hint = true;
        frame.stage = 10;
        generator.visit(body, &plan);
    }

    fn step_function_type(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => generator.function_type_open(frame),
            1 => generator.function_type_parameter(frame),
            2, 3 => {
                const shape = generator.function_shape(frame.node);
                const node = if (frame.stage == 2) shape.calling_convention else shape.return_type;

                frame.stage += 1;

                if (node == none) return;

                generator.visit(node, &frame.inner);
            },
            else => generator.finish(false),
        }
    }

    fn function_type_open(generator: *Generator, frame: *Frame) void {
        const shape = generator.function_shape(frame.node);
        const scope = generator.generate_at(frame.plan.generate);

        if (frame.variant != variant_extern) {
            if (shape.name != none) return generator.fail_token(.function_type_named, shape.name);

            if (shape.alignment != none) {
                return generator.fail_node(.function_type_align, shape.alignment);
            }

            if (shape.address_space != none) {
                return generator.fail_node(.function_type_addrspace, shape.address_space);
            }

            if (shape.section != none) {
                return generator.fail_node(.function_type_linksection, shape.section);
            }

            if (shape.bang != none) {
                return generator.fail_token(.function_type_inferred_error, shape.bang);
            }
        }

        frame.inner = generator.plan_same(&frame.plan, .of(.coerced), .comptime_expression);
        frame.inner.generate = generator.generate_keep(scope) orelse return;
        frame.inner.depth = frame.plan.depth + 1;
        frame.cursor = generator.child_first(frame.node);
        frame.extra = shape.parameters + 1;
        frame.index = 0;
        frame.stage = 1;
    }

    fn function_type_parameter(generator: *Generator, frame: *Frame) void {
        const parameter = generator.parameter_read(.{
            .child = frame.cursor,
            .proto = frame.node,
            .token = frame.extra,
        });
        const index = frame.index;

        frame.cursor = parameter.child;
        frame.extra = parameter.token;

        if (parameter.closed) frame.stage = 2;
        if (parameter.is_empty()) return;

        frame.index += 1;

        if (!generator.noalias_check(&parameter, index)) return;

        if (parameter.variadic_token != none) {
            frame.stage = 2;
            return;
        }

        const name = parameter.name;
        const named = name != none and !generator.is_underscore(name);

        if (named) {
            if (!generator.identifier_valid(name)) return;
        }

        if (parameter.type_node == none) return;

        var scope = generator.generate_at(frame.inner.generate);

        scope.comptime_scope = true;

        var plan = generator.plan_generate(
            &frame.inner,
            scope,
            .of(.coerced),
            .body,
        ) orelse return;

        plan.depth = frame.plan.depth + 1;
        generator.visit(parameter.type_node, &plan);
    }

    fn step_global_variable(generator: *Generator) void {
        const frame = generator.top();
        const declaration = generator.declaration_of(frame.node);

        if (frame.stage == 0) return generator.global_variable_open(frame, &declaration);

        const node = switch (frame.stage) {
            1 => declaration.annotation,
            2 => declaration.alignment,
            3 => declaration.address_space,
            4 => declaration.section,
            5 => declaration.initializer,
            else => return generator.finish(false),
        };
        var plan = frame.inner;

        if (frame.stage == 5) {
            if (declaration.annotation == none) plan.result = .of(.none);
        }

        frame.stage += 1;

        if (node == none) return;

        generator.visit(node, &plan);
    }

    fn global_variable_open(
        generator: *Generator,
        frame: *Frame,
        declaration: *const Declaration,
    ) void {
        assert(declaration.name < generator.input.tokens.len);

        const parent = generator.generate_at(frame.plan.generate);
        const external = declaration.extern_token != none;

        if (declaration.constant) {
            const token = declaration.threadlocal_token;

            if (token != none) return generator.fail_token(.threadlocal_constant, token);
        }

        if (!generator.library_check(declaration.library)) return;

        if (external) {
            if (declaration.initializer != none) {
                return generator.fail_node(.extern_initializer, declaration.initializer);
            }

            if (declaration.annotation == none) {
                return generator.fail_node(.variable_type_infer, frame.node);
            }
        } else {
            if (declaration.initializer == none) {
                return generator.fail_node(.variable_uninitialized, frame.node);
            }
        }

        frame.inner = generator.plan_same(&frame.plan, .of(.typed), .expression);
        frame.inner.generate = generator.generate_keep(.{
            .comptime_scope = true,
            .variadic = parent.variadic,
            .within_function = parent.within_function,
        }) orelse return;
        frame.inner.depth = frame.plan.depth + 1;
        frame.stage = 1;
    }

    fn step_test_declaration(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish(false);

        const name = generator.own_token_after(frame.node, .test_keyword);

        if (generator.token_is(name, .text)) {
            if (!generator.test_name_check(name)) return;
        }

        if (generator.token_is(name, .identifier)) {
            if (!generator.test_reference(frame, name)) return;
        }

        const parent = generator.generate_at(frame.plan.generate);
        const scope: Gen = .{
            .function_scope = true,
            .variadic = parent.variadic,
            .within_function = true,
        };
        var plan = generator.plan_generate(&frame.plan, scope, .of(.none), .body) orelse return;

        plan.depth = frame.plan.depth + 2;
        frame.stage = 1;
        generator.visit(generator.child_first(frame.node), &plan);
    }

    fn test_name_check(generator: *Generator, name: u32) bool {
        assert(generator.token_is(name, .text));

        const literal = generator.string_scan(name) orelse return false;

        if (literal.has_null) {
            generator.fail_token(.test_name_null, name);
            return false;
        }

        if (literal.length == 0) {
            generator.fail_token(.test_name_empty, name);
            return false;
        }

        return true;
    }

    fn test_reference(generator: *Generator, frame: *const Frame, name: u32) bool {
        assert(generator.token_is(name, .identifier));

        const text = generator.token_text(name);

        if (std.mem.eql(u8, text, "_")) {
            generator.fail_token(.identifier_underscore, name);
            return false;
        }

        if (is_primitive(text)) {
            generator.fail_token(.test_primitive, name);
            return false;
        }

        if (!generator.identifier_valid(name)) return false;

        const resolution = generator.resolve(.{
            .enclosing = frame.plan.enclosing,
            .head = frame.plan.head,
            .token = name,
        });

        switch (resolution.kind) {
            .ambiguous => {
                const first = generator.declaration_node_of(.{
                    .binding = resolution.binding,
                    .namespace = resolution.entry,
                });
                const second = generator.declaration_node_of(.{
                    .binding = resolution.other_binding,
                    .namespace = resolution.other_entry,
                });

                generator.fail_token_notes(.reference_ambiguous, name, &.{
                    generator.note_node(.declared_here, first),
                    generator.note_node(.also_declared_here, second),
                });
            },
            .declaration => return true,
            .local => {
                const entry = generator.entry_at(resolution.entry);
                const category = entry.flags.category;

                entry.flags.used = true;
                entry.detail.local.used = name;

                generator.fail_token_notes(.{ .test_local = category }, name, &.{
                    generator.note_token(.{ .local_declared_here = category }, entry.data),
                });
            },
            .undeclared => generator.fail_token(.identifier_undeclared, name),
        }

        return false;
    }

    fn step_comptime_declaration(generator: *Generator) void {
        const frame = generator.top();

        if (frame.stage != 0) return generator.finish(false);

        const parent = generator.generate_at(frame.plan.generate);
        const scope: Gen = .{
            .comptime_scope = true,
            .variadic = parent.variadic,
            .within_function = parent.within_function,
        };
        var plan = generator.plan_generate(&frame.plan, scope, .of(.none), .body) orelse return;

        plan.depth = frame.plan.depth + 1;
        frame.stage = 1;
        generator.visit(generator.child_first(frame.node), &plan);
    }

    fn step_pointer_type(generator: *Generator) void {
        const frame = generator.top();
        const shape = generator.pointer_shape_of(frame.node);
        const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

        if (frame.stage == 0) {
            if (shape.c_pointer) {
                const token = shape.allowzero_token;

                if (token != none) return generator.fail_token(.c_pointer_allowzero, token);
            }

            if (shape.duplicate_token != none) {
                return generator.fail_token(.pointer_qualifier_extra, shape.duplicate_token);
            }
        }

        const node = switch (frame.stage) {
            0 => shape.child,
            1 => shape.sentinel,
            2 => shape.address_space,
            3 => shape.alignment,
            4 => shape.bit_start,
            5 => shape.bit_end,
            else => return generator.finish(false),
        };

        frame.stage += 1;

        if (node == none) return;

        generator.visit(node, &plan);
    }

    fn step_array_type(generator: *Generator) void {
        const frame = generator.top();
        const shape = generator.array_shape_of(frame.node);
        var plan = generator.plan_same(&frame.plan, .of(.coerced), .comptime_expression);

        if (frame.stage == 0) {
            if (generator.is_discard(shape.length)) {
                return generator.fail_node(.array_size_infer, shape.length);
            }
        }

        const node = switch (frame.stage) {
            0 => shape.length,
            1 => shape.element,
            2 => shape.sentinel,
            else => return generator.finish(false),
        };

        if (frame.stage != 1) plan.reachable = frame.node;

        frame.stage += 1;

        if (node == none) return;

        generator.visit(node, &plan);
    }

    fn step_assembly(generator: *Generator) void {
        const frame = generator.top();

        switch (frame.stage) {
            0 => generator.assembly_template(frame),
            1 => generator.assembly_check(frame),
            2 => generator.assembly_output(frame),
            3 => generator.assembly_input(frame),
            else => generator.finish(false),
        }
    }

    fn assembly_template(generator: *Generator, frame: *Frame) void {
        const template = generator.child_first(frame.node);

        assert(template != none);

        frame.cursor = generator.sibling_next(template);
        frame.stage = 1;

        switch (generator.kind_of(template)) {
            .string_literal => {
                _ = generator.string_scan(generator.own_token_first(template)) orelse return;
            },
            .multiline_string_literal => {},
            else => {
                const plan = generator.plan_same(&frame.plan, .of(.none), .comptime_expression);

                generator.visit(template, &plan);
            },
        }
    }

    fn assembly_check(generator: *Generator, frame: *Frame) void {
        const node = frame.node;
        const volatile_token = generator.own_token(node, .volatile_keyword);
        const outputs = generator.assembly_count(frame.cursor, .asm_output);
        const function_scope = generator.generate_at(frame.plan.generate).function_scope;

        frame.stage = 2;

        if (function_scope) {
            const volatile_missing = outputs.count == 0 and volatile_token == none;

            if (volatile_missing) return generator.fail_node(.assembly_volatile_missing, node);
        } else {
            const operands = frame.cursor != none;

            if (volatile_token != none) {
                return generator.fail_token(.assembly_global_volatile, volatile_token);
            }

            if (operands) return generator.fail_node(.assembly_global_operands, node);
        }

        if (outputs.overflow != none) {
            return generator.fail_node(.assembly_outputs_overflow, outputs.overflow);
        }
    }

    fn assembly_count(generator: *const Generator, first: u32, kind: Kind) Count {
        assert(first == none or first < generator.input.tree.count());
        assert(kind == .asm_output or kind == .asm_input);

        const limit: u32 = if (kind == .asm_output) 15 else 31;
        var count: Count = .{ .count = 0, .overflow = none };
        var node = first;

        for (0..generator.input.tree.count()) |_| {
            if (node == none) break;
            if (generator.kind_of(node) != kind) break;

            if (count.count >= limit) {
                if (count.count <= limit + 1) count.overflow = node;
            }

            count.count += 1;
            node = generator.sibling_next(node);
        }

        return count;
    }

    fn assembly_output(generator: *Generator, frame: *Frame) void {
        const output = frame.cursor;
        const ended = output == none or generator.kind_of(output) != .asm_output;

        if (ended) {
            const inputs = generator.assembly_count(output, .asm_input);

            frame.stage = 3;

            if (inputs.overflow == none) return;

            return generator.fail_node(.assembly_inputs_overflow, inputs.overflow);
        }

        frame.cursor = generator.sibling_next(output);

        if (!generator.assembly_operand_names(output)) return;

        const value = generator.child_first(output);

        if (value != none) {
            if (frame.index > 0) {
                return generator.fail_node(.assembly_output_value_multiple, output);
            }

            const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

            frame.index += 1;

            return generator.visit(value, &plan);
        }

        const name = generator.own_token_after(output, .paren_open);
        const plan = generator.plan_same(&frame.plan, .of(.reference), .expression);

        assert(generator.token_is(name, .identifier));

        if (!generator.identifier_valid(name)) return;

        _ = generator.reference(.{ .node = frame.node, .token = name }, &plan);
    }

    fn assembly_operand_names(generator: *Generator, operand: u32) bool {
        assert(operand < generator.input.tree.count());

        const symbolic = generator.own_token(operand, .identifier);
        const constraint = generator.own_token(operand, .text);

        assert(symbolic != none);
        assert(constraint != none);

        if (!generator.identifier_valid(symbolic)) return false;

        _ = generator.string_scan(constraint) orelse return false;

        return true;
    }

    fn assembly_input(generator: *Generator, frame: *Frame) void {
        const input = frame.cursor;

        if (input == none) return generator.finish(false);

        frame.cursor = generator.sibling_next(input);

        if (generator.kind_of(input) != .asm_input) {
            const plan = generator.plan_same(&frame.plan, .of(.typed), .comptime_expression);

            frame.stage = 4;

            return generator.visit(input, &plan);
        }

        if (!generator.assembly_operand_names(input)) return;

        const plan = generator.plan_same(&frame.plan, .of(.none), .expression);

        generator.visit(generator.child_first(input), &plan);
    }

    fn node_token_first(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const held = generator.input.tree.at(node);

        assert(held.token_start < held.token_end);
        assert(held.token_end <= generator.input.raw.len);

        var token = held.token_start;

        for (0..held.token_end - held.token_start) |_| {
            if (!is_trivia(generator.input.raw[token])) return token;

            token += 1;
        }

        unreachable;
    }

    fn node_token_last(generator: *const Generator, node: u32) u32 {
        assert(node < generator.input.tree.count());

        const held = generator.input.tree.at(node);

        assert(held.token_start < held.token_end);
        assert(held.token_end <= generator.input.raw.len);

        var token = held.token_end;

        for (0..held.token_end - held.token_start) |_| {
            token -= 1;

            if (!is_trivia(generator.input.raw[token])) {
                assert(token >= held.token_start);

                return token;
            }
        }

        unreachable;
    }

    fn number_detail(
        generator: *const Generator,
        token: u32,
        failure: std.zig.number_literal.Error,
    ) Detail {
        assert(token < generator.input.tokens.len);

        return switch (failure) {
            .leading_zero => .{ .span = generator.span_token(token) },
            .invalid_digit => |held| .{ .number_base = number_base_of(held.base) },
            else => .none,
        };
    }

    fn slot_of(generator: *const Generator, space: Space, token: u32) Slot {
        assert(token < generator.input.tokens.len);

        const hash = generator.name_hash(space, token);
        const slot = generator.scratch.slots[
            generator.slot_find(space, .{ .hash = hash, .token = token })
        ];

        assert(slot.top != none);

        return slot;
    }

    fn declaration_shadow(generator: *Generator, target: TokenHead) ?Entry {
        assert(target.token < generator.input.tokens.len);
        assert(target.head == none or target.head < generator.scratch.entries.count());

        var binding = generator.lookup(.binding, target.token);

        for (0..generator.scratch.bindings.count()) |_| {
            if (binding == none) break;

            const current = binding;

            binding = generator.binding_previous(current);

            if (!generator.visible(.{ .binding = current, .head = target.head })) continue;

            const owner = generator.entry_at(generator.binding_owner(current)).*;

            if (owner.tag != .namespace) return owner;
        }

        return null;
    }

    fn declaration_of(generator: *const Generator, node: u32) Declaration {
        assert(generator.kind_of(node) == .var_decl);

        var declaration: Declaration = .{
            .address_space = none,
            .alignment = none,
            .annotation = none,
            .comptime_token = none,
            .constant = false,
            .extern_token = none,
            .initializer = none,
            .library = none,
            .mutability = none,
            .name = none,
            .section = none,
            .threadlocal_token = none,
        };
        var items = generator.items_of(node);
        var slot: Kind = .equal;

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .node => |child| switch (slot) {
                    .colon => declaration.annotation = child,
                    .align_keyword => declaration.alignment = child,
                    .addrspace_keyword => declaration.address_space = child,
                    .linksection_keyword => declaration.section = child,
                    else => declaration.initializer = child,
                },
                .token => |token| generator.declaration_token(&declaration, &slot, token),
            }
        }

        assert(declaration.mutability != none);
        assert(declaration.name != none);

        return declaration;
    }

    fn declaration_token(
        generator: *const Generator,
        declaration: *Declaration,
        slot: *Kind,
        token: u32,
    ) void {
        assert(token < generator.input.tokens.len);

        const kind = generator.token_kind(token);

        switch (kind) {
            .colon,
            .align_keyword,
            .addrspace_keyword,
            .linksection_keyword,
            .equal,
            => slot.* = kind,
            .comptime_keyword => declaration.comptime_token = token,
            .extern_keyword => declaration.extern_token = token,
            .threadlocal_keyword => declaration.threadlocal_token = token,
            .const_keyword, .var_keyword => {
                declaration.mutability = token;
                declaration.constant = kind == .const_keyword;
            },
            .identifier => if (declaration.mutability != none) {
                if (declaration.name == none) declaration.name = token;
            },
            .text => if (declaration.mutability == none) {
                if (declaration.extern_token != none) declaration.library = token;
            },
            else => {},
        }
    }

    fn field_of(generator: *const Generator, node: u32, convert: bool) Field {
        assert(generator.kind_of(node) == .container_field);

        var field: Field = .{
            .alignment = none,
            .annotation = none,
            .comptime_token = none,
            .main = none,
            .tuple_like = true,
            .value = none,
        };
        var items = generator.items_of(node);
        var slot: Kind = .colon;

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .node => |child| switch (slot) {
                    .align_keyword => field.alignment = child,
                    .equal => field.value = child,
                    else => field.annotation = child,
                },
                .token => |token| switch (generator.token_kind(token)) {
                    .comptime_keyword => field.comptime_token = token,
                    .align_keyword, .equal => slot = generator.token_kind(token),
                    .identifier => {
                        field.main = token;
                        field.tuple_like = false;
                    },
                    else => {},
                },
            }
        }

        if (!field.tuple_like) return field;

        assert(field.annotation != none);

        field.main = generator.node_token_first(field.annotation);

        if (convert) {
            if (generator.kind_of(field.annotation) == .identifier_node) {
                field.annotation = none;
                field.tuple_like = false;
            }
        }

        return field;
    }

    fn function_shape(generator: *const Generator, proto: u32) FunctionShape {
        assert(generator.kind_of(proto) == .fn_proto);

        var shape: FunctionShape = .{
            .address_space = none,
            .alignment = none,
            .bang = none,
            .calling_convention = none,
            .extern_token = none,
            .fn_token = none,
            .inline_token = none,
            .library = none,
            .name = none,
            .parameters = none,
            .return_type = none,
            .section = none,
        };
        var items = generator.items_of(proto);
        var slot: Kind = .fn_keyword;

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .node => |child| {
                    switch (slot) {
                        .paren_open => continue,
                        .align_keyword => shape.alignment = child,
                        .addrspace_keyword => shape.address_space = child,
                        .linksection_keyword => shape.section = child,
                        .callconv_keyword => shape.calling_convention = child,
                        else => shape.return_type = child,
                    }

                    slot = .fn_keyword;
                },
                .token => |token| generator.function_token(&shape, &slot, token),
            }
        }

        assert(shape.fn_token != none);
        assert(shape.parameters != none);

        return shape;
    }

    fn function_token(
        generator: *const Generator,
        shape: *FunctionShape,
        slot: *Kind,
        token: u32,
    ) void {
        assert(token < generator.input.tokens.len);

        const kind = generator.token_kind(token);

        if (slot.* == .paren_open) {
            if (kind == .paren_close) slot.* = .fn_keyword;

            return;
        }

        switch (kind) {
            .extern_keyword => shape.extern_token = token,
            .inline_keyword => shape.inline_token = token,
            .fn_keyword => shape.fn_token = token,
            .bang => shape.bang = token,
            .text => if (shape.fn_token == none) {
                shape.library = token;
            },
            .identifier => if (shape.parameters == none) {
                shape.name = token;
            },
            .paren_open => if (shape.parameters == none) {
                shape.parameters = token;
                slot.* = .paren_open;
            },
            .align_keyword,
            .addrspace_keyword,
            .linksection_keyword,
            .callconv_keyword,
            => slot.* = kind,
            else => {},
        }
    }

    fn parameter_read(generator: *const Generator, cursor: ParameterCursor) Parameter {
        assert(generator.kind_of(cursor.proto) == .fn_proto);
        assert(cursor.child == none or cursor.child < generator.input.tree.count());
        assert(cursor.token < generator.input.tokens.len);

        var parameter: Parameter = .{
            .anytype_token = none,
            .child = cursor.child,
            .closed = false,
            .noalias_token = none,
            .name = none,
            .token = cursor.token,
            .type_node = none,
            .variadic_token = none,
        };
        var items: Items = .{
            .child = cursor.child,
            .raw = generator.input.raw,
            .token = cursor.token,
            .token_end = generator.input.tree.at(cursor.proto).token_end,
            .tree = generator.input.tree,
        };

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            const held = switch (item) {
                .node => |node| {
                    parameter.type_node = node;
                    continue;
                },
                .token => |held| held,
            };

            switch (generator.token_kind(held)) {
                .comma => break,
                .paren_close => {
                    parameter.closed = true;
                    break;
                },
                .noalias_keyword => parameter.noalias_token = held,
                .anytype_keyword => parameter.anytype_token = held,
                .dot_dot_dot => parameter.variadic_token = held,
                .identifier => parameter.name = held,
                else => {},
            }
        }

        parameter.child = items.child;
        parameter.token = items.token;

        assert(parameter.token >= cursor.token);

        return parameter;
    }

    fn container_shape(generator: *const Generator, node: u32) ContainerShape {
        assert(node < generator.input.tree.count());

        var shape: ContainerShape = .{
            .argument = none,
            .enum_token = none,
            .kind = .@"struct",
            .layout = null,
            .layout_token = none,
        };

        if (generator.kind_of(node) == .root) return shape;

        var items = generator.items_of(node);
        var keyword = false;

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            const token = switch (item) {
                .node => |child| {
                    shape.argument = child;
                    continue;
                },
                .token => |held| held,
            };

            switch (generator.token_kind(token)) {
                .brace_open => break,
                .extern_keyword, .packed_keyword => |kind| {
                    shape.layout = if (kind == .extern_keyword) .@"extern" else .@"packed";
                    shape.layout_token = token;
                },
                .enum_keyword => if (keyword) {
                    shape.enum_token = token;
                } else {
                    shape.kind = .@"enum";
                    keyword = true;
                },
                .opaque_keyword => {
                    shape.kind = .@"opaque";
                    keyword = true;
                },
                .struct_keyword => keyword = true,
                .union_keyword => {
                    shape.kind = .@"union";
                    keyword = true;
                },
                else => {},
            }
        }

        assert(keyword);

        return shape;
    }

    fn container_members(generator: *const Generator, node: u32, shape: ContainerShape) u32 {
        assert(node < generator.input.tree.count());
        assert(shape.argument == none or shape.argument < generator.input.tree.count());

        if (shape.argument == none) return generator.child_first(node);

        return generator.sibling_next(shape.argument);
    }

    fn pointer_shape_of(generator: *const Generator, node: u32) PointerShape {
        assert(generator.kind_of(node) == .ptr_type);

        var shape: PointerShape = .{
            .address_space = none,
            .alignment = none,
            .allowzero_token = none,
            .bit_end = none,
            .bit_start = none,
            .c_pointer = generator.pointer_is_c(node),
            .child = none,
            .const_token = none,
            .duplicate_token = none,
            .sentinel = none,
            .volatile_token = none,
        };
        var items = generator.items_of(node);
        var slot: PointerSlot = .child;

        for (0..items.count_max()) |_| {
            const item = items.next() orelse break;

            switch (item) {
                .node => |child| switch (slot) {
                    .address_space => shape.address_space = child,
                    .alignment => shape.alignment = child,
                    .bit_end => shape.bit_end = child,
                    .bit_start => shape.bit_start = child,
                    .child => shape.child = child,
                    .sentinel => shape.sentinel = child,
                },
                .token => |token| generator.pointer_token(&shape, &slot, token),
            }
        }

        assert(shape.child != none);

        return shape;
    }

    fn pointer_token(
        generator: *const Generator,
        shape: *PointerShape,
        slot: *PointerSlot,
        token: u32,
    ) void {
        assert(token < generator.input.tokens.len);

        switch (generator.token_kind(token)) {
            .colon => slot.* = switch (slot.*) {
                .alignment => .bit_start,
                .bit_start => .bit_end,
                else => .sentinel,
            },
            .align_keyword => slot.* = .alignment,
            .addrspace_keyword => slot.* = .address_space,
            .bracket_close, .paren_close => slot.* = .child,
            .allowzero_keyword => {
                if (shape.allowzero_token != none) shape.duplicate_token = token;

                shape.allowzero_token = token;
            },
            .const_keyword => {
                if (shape.const_token != none) shape.duplicate_token = token;

                shape.const_token = token;
            },
            .volatile_keyword => {
                if (shape.volatile_token != none) shape.duplicate_token = token;

                shape.volatile_token = token;
            },
            else => {},
        }
    }

    fn pointer_is_c(generator: *const Generator, node: u32) bool {
        assert(node < generator.input.tree.count());

        const first = generator.own_token_first(node);

        if (!generator.token_is(first, .bracket_open)) return false;

        const star = generator.token_next(first);

        if (!generator.token_is(star, .star)) return false;

        return generator.token_is(generator.token_next(star), .identifier);
    }

    fn array_shape_of(generator: *const Generator, node: u32) ArrayShape {
        assert(generator.kind_of(node) == .array_type);

        const length = generator.child_first(node);
        const second = generator.sibling_next(length);

        assert(second != none);

        if (generator.own_token(node, .colon) == none) {
            return .{ .element = second, .length = length, .sentinel = none };
        }

        const element = generator.sibling_next(second);

        assert(element != none);

        return .{ .element = element, .length = length, .sentinel = second };
    }

    fn zon_run(generator: *Generator) void {
        assert(generator.scratch.frames.empty());
        assert(generator.input.tree.kind_at(0) == .root);

        const root_expression = generator.child_first(0);
        if (root_expression == none) return;

        generator.zon_push(root_expression);

        for (0..generator.step_count_max) |_| {
            if (generator.scratch.frames.empty()) break;
            if (generator.completion != .complete) break;

            generator.step_count += 1;
            generator.zon_step();
        }

        assert(generator.completion != .complete or generator.scratch.frames.empty());
    }

    fn zon_push(generator: *Generator, node: u32) void {
        assert(node < generator.input.tree.count());

        if (generator.completion != .complete) return;
        if (generator.scratch.frames.full()) return generator.halt(.frames_full);

        generator.scratch.frames.push(.{
            .auxiliary = none,
            .cursor = none,
            .extra = none,
            .gens_base = 0,
            .index = 0,
            .inner = zon_plan,
            .limit = none,
            .mark_bindings = generator.scratch.bindings.count(),
            .mark_entries = generator.scratch.entries.count(),
            .mark_gens = 0,
            .node = node,
            .plan = zon_plan,
            .flags = .{},
            .procedure = .children,
            .stage = 0,
            .variant = 0,
        });
    }

    fn zon_pop(generator: *Generator) void {
        const frame = generator.scratch.frames.pop().?;

        assert(generator.scratch.bindings.count() >= frame.mark_bindings);
        assert(generator.scratch.entries.count() >= frame.mark_entries);

        generator.unbind_to(frame.mark_bindings);
        generator.scratch.entries.truncate(frame.mark_entries);
    }

    fn zon_entry_push(generator: *Generator) ?u32 {
        if (generator.completion != .complete) return null;

        if (generator.scratch.entries.full()) {
            generator.halt(.entries_full);
            return null;
        }

        const index = generator.scratch.entries.count();

        generator.scratch.entries.push(.{
            .data = 0,
            .depth = 0,
            .detail = .{ .namespace = .{ .captures = 0, .id = 0 } },
            .flags = .{},
            .namespaces = 0,
            .parent = none,
            .tag = .namespace,
        });

        assert(index < generator.scratch.entries.count());

        return index;
    }

    fn zon_step(generator: *Generator) void {
        const frame = generator.top();

        assert(frame.node < generator.input.tree.count());

        switch (frame.stage) {
            0 => generator.zon_visit(frame),
            1 => generator.zon_array_next(frame),
            2 => generator.zon_struct_next(frame),
            else => unreachable,
        }
    }

    fn zon_visit(generator: *Generator, frame: *Frame) void {
        const node = frame.node;
        const kind = generator.kind_of(node);

        assert(kind.is_node());

        if (zon_disallowed(kind)) |disallowed| {
            generator.zon_report_disallowed(node, disallowed);
            return generator.zon_pop();
        }

        switch (kind) {
            .array_init, .struct_init => generator.zon_typed_init(node),
            .block => generator.zon_block(node),
            .grouped_expression => generator.zon_group(frame),
            .negation => {
                generator.zon_negation(node);
                generator.zon_pop();
            },
            .number_literal => {
                generator.zon_number(node, false);
                generator.zon_pop();
            },
            .char_literal => {
                generator.zon_character(node);
                generator.zon_pop();
            },
            .string_literal => {
                generator.zon_string(node);
                generator.zon_pop();
            },
            .multiline_string_literal => generator.zon_pop(),
            .identifier_node => {
                generator.zon_identifier(node);
                generator.zon_pop();
            },
            .enum_literal => generator.zon_enum_literal(node),
            .array_init_dot => {
                frame.cursor = generator.child_first(node);
                frame.stage = 1;
            },
            .struct_init_dot => generator.zon_struct_open(frame),
            else => unreachable,
        }
    }

    fn zon_report_disallowed(generator: *Generator, node: u32, disallowed: ZonDisallowed) void {
        assert(node < generator.input.tree.count());

        if (disallowed.token_first) {
            const token = generator.own_token_first(node);

            assert(token != none);

            generator.report_token(disallowed.kind, token);
        } else {
            generator.report_node(disallowed.kind, node);
        }
    }

    fn zon_typed_init(generator: *Generator, node: u32) void {
        assert(node < generator.input.tree.count());

        const type_node = generator.initializer_type(node);

        assert(type_node != none);

        generator.report_node_notes(.zon_type, type_node, &.{
            generator.note_node(.zon_replace_type_with_dot, type_node),
        });
        generator.zon_pop();
    }

    fn zon_block(generator: *Generator, node: u32) void {
        assert(generator.kind_of(node) == .block);

        if (generator.child_first(node) == none) {
            generator.report_node_notes(.zon_void, node, &.{
                generator.note_node(.zon_void_enum_literal, node),
            });
        } else {
            generator.report_node(.zon_block, node);
        }

        generator.zon_pop();
    }

    fn zon_group(generator: *Generator, frame: *Frame) void {
        const node = frame.node;

        assert(generator.kind_of(node) == .grouped_expression);

        const opener = generator.own_token_first(node);
        const child = generator.child_first(node);

        assert(opener != none);
        assert(child != none);

        generator.report_token_notes(.zon_grouping, opener, &.{
            generator.note_token(.zon_parentheses_redundant, opener),
        });
        frame.node = child;
    }

    fn zon_enum_literal(generator: *Generator, node: u32) void {
        assert(generator.kind_of(node) == .enum_literal);

        const token = generator.own_token(node, .identifier);

        assert(token != none);

        _ = generator.zon_identifier_valid(token);
        generator.zon_pop();
    }

    fn zon_struct_open(generator: *Generator, frame: *Frame) void {
        assert(generator.kind_of(frame.node) == .struct_init_dot);

        const first = generator.child_first(frame.node);
        if (first == none) return generator.zon_pop();

        const entry = generator.zon_entry_push() orelse return;

        frame.auxiliary = entry;
        frame.cursor = first;
        frame.stage = 2;
    }

    fn zon_array_next(generator: *Generator, frame: *Frame) void {
        assert(generator.kind_of(frame.node) == .array_init_dot);

        const element = frame.cursor;
        if (element == none) return generator.zon_pop();

        frame.cursor = generator.sibling_next(element);
        generator.zon_push(element);
    }

    fn zon_struct_next(generator: *Generator, frame: *Frame) void {
        assert(generator.kind_of(frame.node) == .struct_init_dot);
        assert(frame.auxiliary < generator.scratch.entries.count());

        const value = frame.cursor;
        if (value == none) return generator.zon_pop();

        frame.cursor = generator.sibling_next(value);

        const name = generator.initializer_name(value);

        if (generator.zon_identifier_valid(name)) {
            generator.zon_field_record(frame, name);
        }

        if (generator.completion != .complete) return;

        generator.zon_push(value);
    }

    fn zon_field_record(generator: *Generator, frame: *Frame, name: u32) void {
        assert(name < generator.input.tokens.len);

        const owner = frame.auxiliary;
        const existing = generator.lookup(.init_field, name);

        const duplicate = if (existing == none)
            false
        else
            generator.binding_owner(existing) == owner;

        if (duplicate) {
            if (frame.variant == 0) {
                const earlier = generator.scratch.bindings.const_slice()[existing].token;

                frame.variant = 1;
                generator.report_token_notes(.struct_field_duplicate, earlier, &.{
                    generator.note_token(.duplicate_name, name),
                });
            }
        } else {
            _ = generator.bind(.init_field, .{ .owner = owner, .token = name });
        }
    }

    fn zon_negation(generator: *Generator, node: u32) void {
        assert(generator.kind_of(node) == .negation);

        const child = generator.child_first(node);

        assert(child != none);

        switch (generator.kind_of(child)) {
            .number_literal => return generator.zon_number(child, true),
            .identifier_node => {
                const token = generator.own_token(child, .identifier);

                assert(token != none);

                if (std.mem.eql(u8, generator.token_text(token), "inf")) return;
            },
            else => {},
        }

        generator.report_token(.zon_negation, generator.own_token_first(node));
    }

    fn zon_number(generator: *Generator, node: u32, negative: bool) void {
        assert(generator.kind_of(node) == .number_literal);

        const token = generator.own_token_first(node);

        assert(token != none);

        switch (std.zig.parseNumberLiteral(generator.token_text(token))) {
            .int => |value| if (negative) {
                if (value == 0) {
                    generator.report_token_notes(.number_negative_zero, token, &.{
                        generator.note_token(.use_integer_zero, token),
                        generator.note_token(.use_float_signed_zero, token),
                    });
                }
            },
            .big_int, .float => {},
            .failure => |failure| if (number_kind(failure) != null) {
                generator.report_number_failure(token, failure, false);
            },
        }
    }

    fn zon_character(generator: *Generator, node: u32) void {
        assert(generator.kind_of(node) == .char_literal);

        const token = generator.own_token_first(node);

        assert(token != none);

        switch (char_literal_parse(generator.token_text(token))) {
            .success => {},
            .failure => |failure| {
                const span = generator.span_offset(token, failure.offset());

                generator.report(literal_kind(failure), span);
            },
        }
    }

    fn zon_string(generator: *Generator, node: u32) void {
        assert(generator.kind_of(node) == .string_literal);

        const token = generator.own_token_first(node);

        assert(token != none);

        const text = generator.token_text(token);

        assert(text.len > 0);
        if (text[0] != '"') return;

        const scanned = literal_scan(text);

        if (scanned.failure) |failure| {
            generator.report(failure.kind, generator.span_offset(token, failure.index));
        }
    }

    fn zon_identifier(generator: *Generator, node: u32) void {
        assert(generator.kind_of(node) == .identifier_node);

        const token = generator.own_token(node, .identifier);

        assert(token != none);

        if (zon_is_keyword_value(generator.token_text(token))) return;

        generator.report_node_notes(.zon_identifier, node, &.{
            generator.note_node(.zon_allowed_identifiers, node),
            generator.note_node(.zon_enum_literal_hint, node),
        });
    }

    fn zon_identifier_valid(generator: *Generator, token: u32) bool {
        assert(token < generator.input.tokens.len);

        const text = generator.token_text(token);

        assert(text.len > 0);
        if (text[0] != '@') return true;

        const scanned = literal_scan(text[1..]);

        if (scanned.failure) |failure| {
            generator.report(failure.kind, generator.span_offset(token, 1 + failure.index));
            return false;
        }

        if (scanned.has_null) {
            generator.report_token(.identifier_null, token);
            return false;
        }

        if (scanned.length == 0) {
            generator.report_token(.identifier_empty, token);
            return false;
        }

        return true;
    }
};

pub const error_count_max_default: u32 = 1 << 10;
pub const note_count_max_default: u32 = error_count_max_default * 4;
const binding_count_limit: u32 = 1 << 30;
const frame_count_max: u32 = frame_depth_max * 2 + 64;
const generate_count_max: u32 = frame_count_max * 4;
const namespace_capture_count_max: u32 = 65_536;
const none: u32 = std.math.maxInt(u32);

const slot_empty: Slot = .{
    .duplicate = false,
    .hash = 0,
    .space = .binding,
    .token = none,
    .top = none,
};

const step_count_per_item: u64 = 24;

const zon_plan: Plan = .{
    .depth = 0,
    .enclosing = none,
    .generate = 0,
    .head = none,
    .reachable = none,
    .result = .{ .location = .none, .owner = none, .purpose = .none },
    .flags = .{},
    .mode = .expression,
};

const variant_catch: u8 = 1;
const variant_comptime: u8 = 2;
const variant_destructure: u8 = 3;
const variant_extern: u8 = 4;
const variant_if: u8 = 5;
const variant_peer: u8 = 6;
const variant_statement: u8 = 7;

comptime {
    assert(@sizeOf(Entry) <= 32);
    assert(@sizeOf(Binding) <= 16);
    assert(@sizeOf(Capture) <= 16);
    assert(frame_count_max > frame_depth_max);
    assert(generate_count_max > frame_count_max);
}

pub fn capacity_of(binding_count_max: u32) Capacity {
    assert(binding_count_max > 0);
    assert(binding_count_max <= binding_count_limit / 2);

    const capacity: Capacity = .{
        .binding_count_max = binding_count_max * 2,
        .entry_count_max = binding_count_max + frame_count_max,
    };

    assert(capacity.binding_count_max > binding_count_max);
    assert(capacity.entry_count_max > frame_count_max);

    return capacity;
}

pub fn generate(
    input: *const Input,
    scratch: *Scratch,
    errors: *ArrayType(CompileError),
    notes: *ArrayType(Note),
) Completion {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));
    assert(scratch.bindings.empty());
    assert(scratch.captures.empty());
    assert(scratch.frames.empty());

    errors.clear();
    notes.clear();
    scratch.notes_truncated = false;

    if (input.tree.count() == 0) return .complete;

    const item_count: u64 = @as(u64, input.tree.count()) + input.tokens.len + 1;

    var generator: Generator = .{
        .capture_root = none,
        .completion = .complete,
        .errors = errors,
        .input = input,
        .instruction = none,
        .instruction_next = 0,
        .namespace_next = 0,
        .noreturn = false,
        .notes = notes,
        .scratch = scratch,
        .static_reference = .none,
        .step_count = 0,
        .step_count_max = item_count * step_count_per_item,
    };

    generator.start();
    generator.run();
    generator.release();

    assert(scratch.bindings.empty());
    assert(scratch.captures.empty());
    assert(scratch.frames.empty());

    return generator.completion;
}

pub fn generate_zon(
    input: *const Input,
    scratch: *Scratch,
    errors: *ArrayType(CompileError),
    notes: *ArrayType(Note),
) Completion {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));
    assert(scratch.bindings.empty());
    assert(scratch.captures.empty());
    assert(scratch.frames.empty());

    errors.clear();
    notes.clear();
    scratch.notes_truncated = false;

    if (input.tree.count() == 0) return .complete;

    const item_count: u64 = @as(u64, input.tree.count()) + input.tokens.len + 1;

    var generator: Generator = .{
        .capture_root = none,
        .completion = .complete,
        .errors = errors,
        .input = input,
        .instruction = none,
        .instruction_next = 0,
        .namespace_next = 0,
        .noreturn = false,
        .notes = notes,
        .scratch = scratch,
        .static_reference = .none,
        .step_count = 0,
        .step_count_max = item_count * step_count_per_item,
    };

    generator.zon_run();
    generator.release();

    assert(scratch.bindings.empty());
    assert(scratch.captures.empty());
    assert(scratch.frames.empty());

    return generator.completion;
}

fn capture_slot_start(key: CaptureKey, mask: u32) u32 {
    assert(key.namespace < none);
    assert(key.data < none);
    assert(mask > 0);
    assert(((mask + 1) & mask) == 0);

    var hash: u32 = 0x811c9dc5 ^ @as(u32, @backingInt(key.kind));

    hash = (hash ^ key.namespace) *% 0x01000193;
    hash = (hash ^ (key.namespace >> 16)) *% 0x01000193;
    hash = (hash ^ key.data) *% 0x01000193;
    hash = (hash ^ (key.data >> 16)) *% 0x01000193;

    const slot = hash & mask;

    assert(slot <= mask);

    return slot;
}

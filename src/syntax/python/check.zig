const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Binding = @import("semantic.zig").Semantic.Binding;
const CaptureTable = @import("pattern_table.zig").CaptureTable;
const KeyTable = @import("pattern_table.zig").KeyTable;
const Kind = @import("kind.zig").Kind;
const NameQuery = @import("outer.zig").NameQuery;
const NameUse = @import("name_uses.zig").NameUse;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Reference = @import("semantic.zig").Semantic.Reference;
const Semantic = @import("semantic.zig").Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const Unwind = @import("unwind.zig").Unwind;
const View = @import("ast.zig").View;
const VisitPair = @import("semantic_support.zig").VisitPair;
const check_kind = @import("check_kind.zig");
const check_order = @import("check_order.zig");
const check_support = @import("check_support.zig");
const declared_in = @import("outer.zig").declared_in;
const enclosing_class_of = @import("outer.zig").enclosing_class_of;
const identifier = @import("identifier.zig");
const is_annotation_target = @import("semantic_support.zig").is_annotation_target;
const is_augmented_target = @import("semantic_support.zig").is_augmented_target;
const is_class_cell = @import("outer.zig").is_class_cell;
const is_debug_folded = @import("semantic_support.zig").is_debug_folded;
const is_visited_before = @import("semantic_support.zig").is_visited_before;
const is_walrus_lifted = @import("name_uses.zig").is_walrus_lifted;
const is_write = @import("name_uses.zig").is_write;
const limits = @import("limits.zig");
const literal = @import("literal.zig");
const owner_of = @import("name_uses.zig").owner_of;
const pattern_key = @import("pattern_key.zig");
const recovery = @import("recovery.zig");
const reference_from = @import("semantic.zig").reference_from;
const reference_of = @import("semantic.zig").reference_of;
const scope_depth_max = @import("semantic.zig").scope_depth_max;
const spelled_for = @import("semantic.zig").spelled_for;
const spelling_of = @import("semantic.zig").spelling_of;
const statement_owner = @import("semantic_support.zig").statement_owner;
const use_of = @import("name_uses.zig").use_of;
const walk = @import("../tree.zig").walk;
const walk_from = @import("../tree.zig").walk_from;
const warning = @import("warning.zig");
const Comprehension = check_kind.Comprehension;
const FoldBinaryNumeric = check_order.FoldBinaryNumeric;
const Folded = check_order.Folded;
const FoldedKind = check_support.FoldedKind;
const FrameKind = check_support.FrameKind;
const KeyText = pattern_key.KeyText;
const Keys = pattern_key.Keys;
const NameSet = check_support.NameSet;
const ParameterPass = check_support.ParameterPass;
const PercentFormat = @import("percent_format.zig").PercentFormat;
const Tree = TreeType(Kind);
const WarningSink = warning.WarningSink;
const TypeParameterBound = check_kind.TypeParameterBound;
const TypeScope = check_kind.TypeScope;
const binds_first_child = check_support.binds_first_child;
const column_offset_unbumped = check_support.column_offset_unbumped;
const constant_int_value = check_order.constant_int_value;
const f_string_conversion_spaced = check_support.f_string_conversion_spaced;
const f_string_expression_forbidden = check_support.f_string_expression_forbidden;
const f_string_newline_unescaped_at = check_support.f_string_newline_unescaped_at;
const fold_binary_op = check_order.fold_binary_op;
const fold_unary_op = check_order.fold_unary_op;
const frame_kind_of = check_support.frame_kind_of;
const future_feature_known = check_support.future_feature_known;
const holds_targets = check_support.holds_targets;
const integer_exceeds = pattern_key.integer_exceeds;
const integer_of = pattern_key.integer_of;
const integer_zero = pattern_key.integer_zero;
const is_pattern = check_support.is_pattern;
const mangled_equal = check_support.mangled_equal;
const name_table_length = check_support.name_table_length;
const opens_comprehension = check_support.opens_comprehension;
const opens_frame = check_support.opens_frame;
const parameter_pass_of = check_support.parameter_pass_of;
const sequence_bytes_max = check_order.sequence_bytes_max;
const sequence_index_resolve = check_order.sequence_index_resolve;
const span_slice_seen = check_support.span_slice_seen;
const surrogate_escape_present = check_support.surrogate_escape_present;
const walrus_comprehension = check_support.walrus_comprehension;
pub const CheckKind = check_kind.CheckKind;
pub const CheckWarning = warning.CheckWarning;
pub const Feature = check_kind.Feature;
pub const ScopeUse = check_kind.ScopeUse;
pub const WarningCategory = warning.WarningCategory;
pub const WarningCompletion = warning.WarningCompletion;
pub const WarningKind = warning.WarningKind;

pub const CheckError = struct {
    anchor: u32 = anchor_none,
    kind: CheckKind,
    span: Span,
};

pub const Completion = enum {
    complete,
    errors_full,
    frames_full,
    scratch_full,
};

pub const CheckOutcome = struct {
    completion: Completion,
    warnings: WarningCompletion,
};

pub const Input = struct {
    raw: []const Kind,
    semantic: *const Semantic,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,
};

const Checker = struct {
    annotation_root: u32,
    annotation_root_uncompiled: bool,
    completion: Completion,
    declared_end: u32,
    depth: u32,
    error_last: ?u32,
    errors: *ArrayType(CheckError),
    f_string_depth: u32,
    f_string_frames: [f_string_depth_max]FStringFrame,
    frames: [scope_depth_max]Frame,
    future_allowed: bool,
    future_annotations: bool,
    future_closed_offset: u32,
    is_suspending: ?bool,
    raw: []const Kind,
    scratch: *ArrayType(Span),
    semantic: *const Semantic,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    unframed: Unframed,
    version: PythonVersion,
    walked: u32,
    warnings: ?*WarningSink,

    fn run(checker: *Checker) void {
        assert(checker.depth == 0);
        assert(checker.tree.count() > 0);

        if (checker.warnings != null) checker.warnings_tokens();

        checker.frames[0] = .{ .kind = .module, .node = 0 };
        checker.depth = 1;
        var steps = walk(Tree, checker.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| checker.enter(node),
                .leave => |node| checker.leave(node),
            }
        }

        assert(steps.node == null);
        assert(checker.depth == 1);
        assert(checker.frames[0].kind == .module);

        checker.comprehension_closures();
        checker.annotation_scope_lookups();

        if (check_order.check_nesting(&.{
            .errors = checker.errors,
            .future_annotations = checker.future_annotations,
            .raw = checker.raw,
            .source = checker.source,
            .tokens = checker.tokens,
            .tree = checker.tree,
            .version = checker.version,
        })) checker.overrun(.errors_full);

        if (checker.tree.diagnostic_slice().len == 0) {
            if (limits.exceeds_compile_recursion(checker.tree, checker.version)) {
                checker.report(.recursion_depth_exceeded, .{ .offset = 0, .length = 0 });
            }
        }

        check_order.order_errors(&.{
            .errors = checker.errors,
            .raw = checker.raw,
            .source = checker.source,
            .tokens = checker.tokens,
            .tree = checker.tree,
            .version = checker.version,
        });
    }

    fn run_warnings(checker: *Checker) void {
        assert(checker.depth == 0);
        assert(checker.warnings != null);

        checker.warnings_tokens();

        if (checker.tree.count() == 0) return;

        checker.frames[0] = .{ .kind = .module, .node = 0 };
        checker.depth = 1;
        var steps = walk(Tree, checker.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const node = switch (step) {
                .enter => |entered| entered,
                .leave => |left| {
                    checker.annotation_leave(left);
                    continue;
                },
            };

            const kind = checker.kind_of(node);

            checker.annotation_enter(node);
            checker.future_track_annotations(node, kind);
            checker.warnings_node(node, kind);
        }

        assert(steps.node == null);
    }

    fn enter(checker: *Checker, node: u32) void {
        assert(node < none);

        const kind = checker.kind_of(node);

        assert(checker.depth >= 1);
        assert(checker.depth <= scope_depth_max);

        checker.annotation_enter(node);
        checker.frame_open(node, kind);
        checker.f_string_frame_open(node, kind);
        checker.future_track(node, kind);
        checker.docstring(node, kind);
        checker.flow(node, kind);
        checker.declarations(node, kind);
        checker.targets(node, kind);
        checker.clauses(node, kind);
        checker.patterns(node, kind);
        checker.parameters(node, kind);
        checker.walrus(node, kind);
        checker.debug_bindings(node, kind);
        checker.headers(node, kind);
        checker.placements(node, kind);
        checker.class_annotation_scope(node, kind);
        checker.integers(node, kind);
        checker.gate(node, kind);
        if (checker.warnings != null) checker.warnings_node(node, kind);
    }

    fn leave(checker: *Checker, node: u32) void {
        assert(checker.depth >= 1);
        assert(node < checker.tree.count());

        if (checker.depth > 1) {
            if (checker.frames[checker.depth - 1].node == node) checker.depth -= 1;
        }

        const check_comprehension = checker.version.at_least(.py39) and
            opens_comprehension(checker.kind_of(node));

        if (check_comprehension) checker.gate_comprehension(node);

        checker.f_string_frame_leave(node);
        checker.annotation_leave(node);
    }

    fn annotation_enter(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        checker.walked = node;

        if (checker.annotation_root != none) return;

        checker.annotation_root_uncompiled = checker.annotation_edge_uncompiled(node) orelse return;
        checker.annotation_root = node;
    }

    fn annotation_leave(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        checker.walked = checker.tree.parent_of(node) orelse none;

        if (checker.annotation_root == node) checker.annotation_root = none;
    }

    fn annotation_edge_uncompiled(checker: *const Checker, child: u32) ?bool {
        assert(child < checker.tree.count());
        assert(checker.depth >= 1);

        const parent = checker.tree.parent_of(child) orelse return null;

        switch (checker.kind_of(parent)) {
            .ann_assign => {
                if (checker.child_index(.{ .node = parent, .ordinal = 1 }) != child) return null;

                return checker.ann_assign_annotation_uncompiled(parent);
            },
            .arg => return if (checker.future_annotations) true else null,
            .async_function_def, .function_def => switch (checker.kind_of(child)) {
                .arguments, .block, .decorator, .type_params => return null,
                else => return if (checker.future_annotations) true else null,
            },
            else => return null,
        }
    }

    fn f_string_frame_open(checker: *Checker, node: u32, kind: Kind) void {
        assert(node < checker.tree.count());
        assert(checker.f_string_depth <= f_string_depth_max);

        if (kind != .joined_str) return;
        if (checker.version.at_least(.py312)) return;
        if (checker.is_format_specification(node)) return;
        if (checker.f_string_depth >= f_string_depth_max) return;

        checker.f_string_frames[checker.f_string_depth] = .{
            .delim_token = none,
            .node = node,
            .position = checker.tree.at(node).token_start,
        };

        checker.f_string_depth += 1;
    }

    fn f_string_frame_leave(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());
        assert(checker.f_string_depth <= f_string_depth_max);

        if (checker.f_string_depth == 0) return;

        const top = &checker.f_string_frames[checker.f_string_depth - 1];

        if (top.node == node) {
            checker.f_string_depth -= 1;

            return;
        }

        if (checker.kind_of(node) != .formatted_value) return;
        if (checker.tree.parent_of(node) != top.node) return;

        top.position = @max(top.position, checker.tree.at(node).token_end);
    }

    fn frame_open(checker: *Checker, node: u32, kind: Kind) void {
        assert(node < none);
        assert(kind.is_node());

        const owner = checker.frame_owner(node, kind) orelse return;
        const owned = checker.kind_of(owner);

        if (checker.depth >= scope_depth_max) {
            checker.overrun(.frames_full);

            return;
        }

        checker.frames[checker.depth] = .{ .kind = frame_kind_of(owned), .node = node };

        checker.depth += 1;

        assert(checker.depth > 1);
        assert(checker.depth <= scope_depth_max);
    }

    fn frame_owner(checker: *const Checker, node: u32, kind: Kind) ?u32 {
        assert(checker.kind_of(node) == kind);

        if (opens_comprehension(kind)) return node;

        const parent = checker.tree.parent_of(node) orelse return null;

        assert(parent < node);

        const owned = switch (checker.kind_of(parent)) {
            .async_function_def, .class_def, .function_def => kind == .block,
            .lambda => checker.tree.sibling_next_of(node) == null,
            else => false,
        };

        if (owned) assert(opens_frame(checker.kind_of(parent)));

        return if (owned) parent else null;
    }

    fn frame_scope(checker: *const Checker, frame: *const Frame) u32 {
        assert(frame.node < checker.tree.count());

        return switch (frame.kind) {
            .class, .function => checker.tree.parent_of(frame.node).?,
            .comprehension, .module => frame.node,
        };
    }

    fn answers_of(checker: *Checker, scope: u32) *Answers {
        assert(checker.depth >= 1);
        assert(scope < checker.tree.count());

        for (0..checker.depth) |behind| {
            const frame = &checker.frames[checker.depth - 1 - behind];
            if (checker.frame_scope(frame) == scope) return &frame.answers;
            if (frame.kind != .comprehension) break;
        }

        if (checker.unframed.scope != scope) checker.unframed = .{ .scope = scope };

        return &checker.unframed.answers;
    }

    fn scope_of(checker: *const Checker, node: u32) Scope {
        assert(node < checker.tree.count());

        var child = checker.tree.rise_of(node).top;
        var below = node;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse break;
            const found = checker.scope_step(.{ .below = below, .child = child, .parent = parent });

            if (found) |kind| return .{ .kind = kind, .node = parent, .origin = child };

            below = child;
            child = checker.tree.rise_of(parent).top;
        }

        assert(checker.kind_of(0) == .module);

        return .{ .kind = .module, .node = 0, .origin = node };
    }

    fn annotation_scoped(checker: *const Checker) bool {
        assert(checker.tree.count() > 0);
        assert(checker.depth >= 1);

        if (checker.version.at_least(.py314)) return true;
        return checker.future_annotations and checker.version.at_least(.py310);
    }

    fn scope_step(checker: *const Checker, step: ScopeStep) ?ScopeKind {
        assert(step.parent < step.child);
        assert(step.child <= step.below);

        const held = checker.view(step.parent);
        const child_kind = checker.kind_of(step.child);

        return switch (held.kind()) {
            .module => .module,
            .async_function_def, .function_def => switch (child_kind) {
                .block => .function,
                .arguments => if (checker.kind_of(step.below) == .arg)
                    if (held.child_first_of(.type_params) == null) null else .generic
                else
                    null,
                .decorator, .type_params => null,
                else => if (checker.annotation_scoped())
                    .annotation
                else if (held.child_first_of(.type_params) == null)
                    null
                else
                    .generic,
            },
            .lambda => if (checker.is_child_last(step.child)) .lambda else null,
            .class_def => switch (child_kind) {
                .block => .class,
                .decorator, .type_params => null,
                else => if (held.child_first_of(.type_params) == null) null else .generic,
            },
            .arg => if (checker.annotation_scoped()) .annotation else null,
            .ann_assign => if (checker.child_index(.{ .node = step.parent, .ordinal = 1 }) ==
                step.child)
                if (checker.annotation_scoped()) .annotation else null
            else
                null,
            .param_spec, .type_var, .type_var_tuple => .type_variable,
            .type_alias => if (checker.is_child_last(step.child)) .type_alias else null,
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                if (checker.iterable_outermost(step)) return null;

                return .comprehension;
            },
            else => null,
        };
    }

    fn scope_next(checker: *const Checker, cursor: ScopeCursor) ?u32 {
        assert(cursor.node < checker.tree.count());
        assert(cursor.scope <= cursor.node);

        if (!checker.is_body_nested(cursor)) {
            if (checker.tree.child_first_of(cursor.node)) |child| return child;
        }

        var node = cursor.node;

        for (0..checker.tree.count()) |_| {
            if (node == cursor.scope) return null;
            if (checker.tree.sibling_next_of(node)) |sibling| return sibling;

            node = checker.tree.parent_of(node).?;
        }

        return null;
    }

    fn is_body_nested(checker: *const Checker, cursor: ScopeCursor) bool {
        assert(cursor.node < checker.tree.count());
        assert(cursor.scope <= cursor.node);

        const kind = checker.kind_of(cursor.node);
        if (cursor.node == cursor.scope) return false;
        if (opens_comprehension(kind)) return false;

        const owner = checker.frame_owner(cursor.node, kind) orelse return false;

        assert(owner >= cursor.scope);

        return owner != cursor.scope;
    }

    fn iterable_outermost(checker: *const Checker, step: ScopeStep) bool {
        assert(opens_comprehension(checker.kind_of(step.parent)));
        assert(step.child > step.parent);

        const clause = checker.view(step.parent).child_first_of(.comprehension) orelse return false;
        if (clause.index() != step.child) return false;

        return checker.child_index(.{ .node = step.child, .ordinal = 1 }) == step.below and
            step.below != step.child;
    }

    fn child_index(checker: *const Checker, query: ChildQuery) u32 {
        assert(query.node < checker.tree.count());
        assert(query.ordinal < checker.tree.count());

        const held = checker.view(query.node).child_at(query.ordinal) orelse return none;

        assert(held.index() > query.node);

        return held.index();
    }

    fn is_child_last(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.tree.parent_of(node) != null);

        return checker.tree.sibling_next_of(node) == null;
    }

    fn is_async(checker: *const Checker, scope: Scope) bool {
        assert(scope.node < checker.tree.count());

        if (scope.kind != .function) return false;

        return checker.kind_of(scope.node) == .async_function_def;
    }

    fn is_coroutine(checker: *Checker, scope: Scope) bool {
        assert(scope.node < checker.tree.count());
        assert(scope.kind != .comprehension);

        if (checker.is_async(scope)) return true;
        if (!checker.suspends()) return false;

        const answers = checker.answers_of(scope.node);
        if (answers.suspends.known()) |is_suspending| return is_suspending;

        var cursor: ScopeCursor = .{ .node = scope.node, .scope = scope.node };
        var found = false;

        for (0..checker.tree.count()) |_| {
            cursor.node = checker.scope_next(cursor) orelse break;

            const inner: Scope = switch (checker.kind_of(cursor.node)) {
                .await => checker.scope_of(cursor.node),
                .comprehension => checker.clause_scope_async(cursor.node) orelse continue,
                else => continue,
            };

            found = checker.coroutine_reaches(inner, scope.node);
            if (found) break;
        }

        answers.suspends = .of(found);

        return found;
    }

    fn clause_scope_async(checker: *const Checker, clause: u32) ?Scope {
        assert(checker.kind_of(clause) == .comprehension);

        if (checker.view(clause).token_first(.async_keyword) == null) return null;

        const parent = checker.tree.parent_of(clause) orelse return null;
        if (!opens_comprehension(checker.kind_of(parent))) return null;

        return .{ .kind = .comprehension, .node = parent, .origin = clause };
    }

    fn coroutine_reaches(checker: *const Checker, inner: Scope, node: u32) bool {
        assert(inner.node < checker.tree.count());
        assert(node < checker.tree.count());

        var held = inner;

        for (0..checker.tree.count()) |_| {
            if (held.node == node) return true;
            if (held.kind != .comprehension) return false;
            if (!checker.version.at_least(.py311)) return false;
            if (checker.kind_of(held.node) == .generator_exp) return false;

            held = checker.scope_of(held.node);
        }

        return false;
    }

    fn type_scope_of(checker: *const Checker, scope: Scope) ?TypeScope {
        assert(scope.node < checker.tree.count());

        const found: TypeScope = switch (scope.kind) {
            .annotation => .annotation,
            .generic => .generic,
            .type_alias => .type_alias,
            .type_variable => checker.type_variable_scope(scope),
            .class, .comprehension, .function, .lambda, .module => return null,
        };

        assert(scope.kind != .module);

        return found;
    }

    fn type_variable_scope(checker: *const Checker, scope: Scope) TypeScope {
        assert(scope.kind == .type_variable);

        const held = checker.view(scope.node);

        switch (held.kind()) {
            .param_spec => return .parameter_specification_default,
            .type_var_tuple => return .type_variable_tuple_default,
            .type_var => {},
            else => unreachable,
        }

        const bounded = held.token_first(.colon) != null;
        const bound = held.child_first() orelse return .type_variable_default;

        if (!bounded) return .type_variable_default;
        if (bound.index() != scope.origin) return .type_variable_default;
        if (bound.kind() == .tuple) return .type_variable_constraint;

        return .type_variable_bound;
    }

    fn flow(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);

        switch (kind) {
            .@"return" => checker.flow_return(node),
            .yield, .yield_from => checker.flow_yield(node, kind),
            .await => checker.flow_await(node),
            .async_for, .async_with => checker.flow_asynchronous(node),
            .@"break", .@"continue" => checker.flow_loop(node, kind),
            else => {},
        }
    }

    fn flow_return(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .@"return");

        const scope = checker.scope_of(node);

        if (scope.kind != .function) {
            checker.report(.return_outside_function, checker.span_of(node));

            return;
        }

        if (checker.exit_crosses_except_star(.{ .node = node, .stop = scope.node })) {
            checker.report(.except_star_exit, checker.except_star_return_span(node));
        }

        if (checker.view(node).child_first() == null) return;
        if (!checker.generator(scope.node)) return;
        if (!checker.is_coroutine(scope)) return;

        checker.report(.return_value_in_async_generator, checker.span_of(node));
    }

    fn except_star_return_span(checker: *const Checker, node: u32) Span {
        assert(checker.kind_of(node) == .@"return");
        assert(node < checker.tree.count());

        const statement = checker.span_of(node);
        const first = checker.view(node).child_first() orelse return statement;
        const value = first.unwrap_parenthesized();
        const span = value.span();

        if (span.offset > statement.offset) {
            const between = checker.source[statement.offset..span.offset];
            if (std.mem.findScalar(u8, between, '\n') != null) return statement;
        }

        if (checker.version.at_least(.py314)) {
            return if (value.kind() == .constant) span else statement;
        }

        return if (checker.constant_folded_kind(value.index()) == null) statement else span;
    }

    fn flow_yield(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(kind == .yield or kind == .yield_from);

        const scope = checker.scope_of(node);

        if (checker.type_scope_of(scope)) |type_scope| {
            const use: ScopeUse = .{ .expression = .yield_expression, .scope = type_scope };

            return checker.report(.{ .expression_in_type_scope = use }, checker.span_of(node));
        }

        switch (scope.kind) {
            .comprehension => {
                const comprehension = Comprehension.of(checker.kind_of(scope.node));
                const span = if (checker.version.at_least(.py310))
                    checker.span_of(node)
                else
                    checker.span_of(scope.node);

                const anchor = if (checker.version.at_least(.py310)) node else scope.node;

                checker.report_from(.{ .yield_in_comprehension = comprehension }, span, anchor);
            },
            .class, .module => {
                if (checker.annotation_uncompiled(node)) return;

                checker.report(.yield_outside_function, checker.span_of(node));
            },
            .function => {
                if (kind != .yield_from) return;
                if (!checker.is_async(scope)) return;
                if (checker.annotation_uncompiled(node)) return;

                checker.report(.yield_from_in_async, checker.span_of(node));
            },
            .lambda => {},
            .annotation, .generic, .type_alias, .type_variable => unreachable,
        }
    }

    fn flow_await(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .await);

        const scope = checker.scope_of(node);
        const span = checker.span_of(node);

        if (checker.type_scope_of(scope)) |type_scope| {
            const use: ScopeUse = .{ .expression = .await_expression, .scope = type_scope };

            return checker.report(.{ .expression_in_type_scope = use }, span);
        }

        if (!checker.version.at_least(.py314)) {
            if (checker.annotation_uncompiled(node)) return;
        }

        const result = checker.comprehension_home(scope) orelse return;
        const home = result.home;
        const comprehended = scope.kind == .comprehension;

        if (comprehended) {
            if (checker.is_comprehension_allowed(home)) return;
        }

        const outside: CheckKind = if (comprehended)
            .async_comprehension_outside_async
        else
            .await_outside_async;
        const outside_span = if (comprehended)
            checker.async_comprehension_span(result.comprehension)
        else
            span;
        const anchor = if (comprehended) result.comprehension else node;

        switch (home.kind) {
            .function => if (!checker.is_async(home)) {
                checker.report_from(outside, outside_span, anchor);
            },
            .annotation,
            .comprehension,
            .generic,
            .lambda,
            .type_alias,
            .type_variable,
            => checker.report_from(outside, outside_span, anchor),
            .class, .module => {
                if (comprehended) {
                    checker.report_from(outside, outside_span, anchor);
                    checker.report_from(.await_outside_function, span, anchor);
                } else {
                    checker.report(.await_outside_function, span);
                    checker.report(outside, outside_span);
                }
            },
        }
    }

    fn is_comprehension_allowed(checker: *Checker, home: Scope) bool {
        assert(home.node < checker.tree.count());
        assert(checker.version.at_least(.py38));

        if (checker.is_async(home)) return true;
        if (checker.version.at_least(.py311)) return false;
        if (home.kind == .comprehension) return false;

        return checker.is_coroutine(home);
    }

    fn async_comprehension_span(checker: *const Checker, comprehension: u32) Span {
        assert(comprehension < checker.tree.count());
        assert(opens_comprehension(checker.kind_of(comprehension)));

        if (!checker.version.at_least(.py310)) return Span.empty;
        return checker.span_of(comprehension);
    }

    fn suspends(checker: *Checker) bool {
        assert(checker.tree.count() > 0);
        assert(checker.raw.len == checker.tokens.len);

        if (checker.is_suspending) |is_suspending| return is_suspending;

        const keywords = [_]Kind{ .async_keyword, .await_keyword };
        const is_found = std.mem.findAny(Kind, checker.raw, &keywords) != null;

        checker.is_suspending = is_found;

        return is_found;
    }

    fn comprehension_home(checker: *Checker, scope: Scope) ?ComprehensionHome {
        assert(scope.node < checker.tree.count());

        var held = scope;
        var outermost: u32 = none;

        for (0..checker.tree.count()) |step| {
            if (held.kind != .comprehension) {
                return .{ .comprehension = outermost, .home = held };
            }

            if (step > 0) {
                if (!checker.version.at_least(.py311)) {
                    if (!checker.comprehension_is_async(held.node)) {
                        return .{ .comprehension = outermost, .home = held };
                    }
                }
            }

            if (checker.kind_of(held.node) == .generator_exp) return null;

            outermost = held.node;
            held = checker.scope_of(held.node);
        }

        return null;
    }

    fn comprehension_is_async(checker: *Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(opens_comprehension(checker.kind_of(node)));

        const answers = checker.answers_of(node);
        if (answers.suspends.known()) |is_suspending| return is_suspending;

        var clauses_found = checker.view(node).children_of(.comprehension);
        var cursor: ScopeCursor = .{ .node = node, .scope = node };
        var found = false;

        for (0..checker.tree.count()) |_| {
            const clause = clauses_found.next() orelse break;

            found = clause.token_first(.async_keyword) != null;
            if (found) break;
        }

        for (0..checker.tree.count()) |_| {
            if (found) break;

            cursor.node = checker.scope_next(cursor) orelse break;
            if (checker.kind_of(cursor.node) != .await) continue;

            found = checker.scope_of(cursor.node).node == node;
        }

        answers.suspends = .of(found);

        return found;
    }

    fn flow_asynchronous(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .async_for or kind == .async_with);

        if (checker.is_async(checker.scope_of(node))) return;

        checker.report(.await_outside_async, checker.span_of(node));
    }

    fn flow_loop(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(kind == .@"break" or kind == .@"continue");

        var child = checker.tree.rise_of(node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse break;

            switch (checker.kind_of(parent)) {
                .async_for, .@"for", .@"while" => {
                    if (checker.kind_of(child) == .block) return;
                },
                .except_handler => if (checker.handler_starred_body(.{
                    .child = child,
                    .node = parent,
                })) {
                    return checker.report(.except_star_exit, checker.span_of(node));
                },
                .async_function_def, .class_def, .function_def, .lambda => break,
                else => {},
            }

            child = checker.tree.rise_of(parent).top;
        }

        const reported: CheckKind = if (kind == .@"break")
            .break_outside_loop
        else
            .continue_outside_loop;

        const unwind: Unwind = .{
            .source = checker.source,
            .tokens = checker.tokens,
            .tree = checker.tree,
            .version = checker.version,
        };

        checker.report_from(reported, unwind.jump_span(node), node);
    }

    fn exit_crosses_except_star(
        checker: *const Checker,
        bounds: struct { node: u32, stop: u32 },
    ) bool {
        assert(bounds.stop < bounds.node);
        assert(checker.kind_of(bounds.stop).is_boundary());

        var child = checker.tree.rise_of(bounds.node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return false;
            if (parent == bounds.stop) return false;
            if (checker.handler_starred_body(.{ .child = child, .node = parent })) return true;

            child = checker.tree.rise_of(parent).top;
        }

        return false;
    }

    fn handler_starred_body(
        checker: *const Checker,
        options: struct { child: u32, node: u32 },
    ) bool {
        assert(options.node < options.child);

        if (checker.kind_of(options.node) != .except_handler) return false;
        if (checker.kind_of(options.child) != .block) return false;

        const parent = checker.tree.parent_of(options.node) orelse return false;

        return checker.kind_of(parent) == .try_star;
    }

    fn generator(checker: *Checker, node: u32) bool {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .function_def or kind == .async_function_def);

        const answers = checker.answers_of(node);
        if (answers.yields.known()) |yields| return yields;

        var cursor: ScopeCursor = .{ .node = node, .scope = node };
        var found = false;

        for (0..checker.tree.count()) |_| {
            cursor.node = checker.scope_next(cursor) orelse break;

            switch (checker.kind_of(cursor.node)) {
                .yield, .yield_from => {},
                else => continue,
            }

            found = checker.scope_of(cursor.node).node == node;
            if (found) break;
        }

        answers.yields = .of(found);

        return found;
    }

    fn declarations(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(checker.depth >= 1);

        if (kind == .ann_assign) return checker.annotated_store(node);
        if (kind == .global) return checker.global_uses(node);
        if (kind != .nonlocal) return;

        checker.nonlocal_bindings(node);
    }

    fn declaration_next(checker: *Checker, node: u32) ?Binding {
        const bindings = checker.semantic.binding_slice();
        const start = checker.declared_end;

        assert(node < checker.tree.count());
        assert(start <= bindings.len);

        for (bindings[start..], start..) |held, index| {
            const declares = held.kind == .global or held.kind == .nonlocal;
            if (!declares) continue;
            if (held.node < node) continue;

            const found = held.node == node;

            checker.declared_end = @intCast(index + @intFromBool(found));

            return if (found) held else null;
        }

        checker.declared_end = @intCast(bindings.len);

        return null;
    }

    fn global_uses(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .global);

        for (0..checker.semantic.count() + 1) |_| {
            const held = checker.declaration_next(node) orelse return;
            if (checker.is_saturated(.global_after_use)) continue;

            const declaration: Declaration = .{
                .name = checker.spelling_text(&held),
                .node = node,
                .scope = held.scope,
            };

            const use = checker.use_at(&declaration);

            if (use.flags.is_parameter) {
                checker.report(.parameter_global, checker.span_of(node));
            }

            if (checker.implicit_type_parameters(&declaration)) {
                checker.report(.global_after_use, checker.span_of(node));
            }

            checker.conditional_annotations_report(&declaration, .global_after_use);

            if (checker.is_read_before(use, node)) checker.global_references(&declaration);

            if (checker.is_written_before(use, &declaration)) {
                checker.written_report(&declaration, .global_use, .global_after_use);
                checker.written_report(&declaration, .annotated, .annotated_global);
            }
        }

        unreachable;
    }

    fn use_at(checker: *const Checker, declaration: *const Declaration) *const NameUse {
        assert(declaration.scope < checker.semantic.scope_count());
        assert(declaration.name.len > 0);

        return use_of(checker.semantic, declaration.scope, &.{
            .name = declaration.name,
            .source = checker.source,
        }).?;
    }

    fn is_read_before(checker: *const Checker, use: *const NameUse, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        if (checker.is_first_before(.{ .first = use.read_first, .second = node })) return true;
        if (checker.annotation_scoped()) return false;
        return checker.is_first_before(.{ .first = use.annotation_first, .second = node });
    }

    fn is_written_before(
        checker: *const Checker,
        use: *const NameUse,
        declaration: *const Declaration,
    ) bool {
        assert(declaration.node < checker.tree.count());
        assert(declaration.scope < checker.semantic.scope_count());

        if (declaration.scope > 0) {
            if (use.flags.is_annotated) return true;
        }

        return checker.is_first_before(.{ .first = use.write_first, .second = declaration.node });
    }

    fn is_first_before(checker: *const Checker, pair: VisitPair) bool {
        assert(pair.second < checker.tree.count());

        if (pair.first == none) return false;
        return checker.precedes(pair);
    }

    fn global_references(checker: *Checker, declaration: *const Declaration) void {
        assert(declaration.scope < checker.semantic.scope_count());
        assert(declaration.name.len > 0);

        const name_hash = identifier.hash(declaration.name);
        const references = checker.references_before(declaration);

        const tracks_class = checker.semantic.scope_at(declaration.scope).kind == .function and
            identifier.equal(declaration.name, "__class__");

        assert(references.len <= checker.semantic.reference_count());

        for (references, 0..) |*reference, index| {
            if (reference.scope != declaration.scope) continue;

            if (reference.name_hash != name_hash) {
                if (!tracks_class) continue;
            }

            const text = checker.spelling_text(reference);
            const is_named = identifier.equal(text, declaration.name);

            if (!is_named) {
                if (!tracks_class) continue;
            }

            if (!checker.precedes(.{ .first = reference.node, .second = declaration.node })) {
                continue;
            }

            if (reference.extension.flags.annotation) {
                if (checker.annotation_scoped()) continue;
                if (checker.kind_of(reference.node) == .constant) continue;
            }

            if (index > 0) {
                if (references[index - 1].name.offset == reference.name.offset) continue;
            }

            if (is_named) {
                if (checker.debug_folded(reference)) continue;
            } else {
                if (!checker.implicit_class_read(reference, text, tracks_class)) continue;
            }

            checker.report(.global_after_use, checker.span_of(declaration.node));

            if (checker.is_saturated(.global_after_use)) return;
        }
    }

    fn debug_folded(checker: *const Checker, reference: *const Reference) bool {
        assert(reference.node < checker.tree.count());
        assert(reference.name.end() <= checker.source.len);

        if (!identifier.equal(checker.spelling_text(reference), "__debug__")) return false;

        const is_postponed = checker.future_annotations and reference.extension.flags.annotation;

        return is_debug_folded(checker.tree, checker.version, .{
            .is_load = reference.context == .load,
            .is_postponed = is_postponed,
            .node = reference.node,
        });
    }

    fn implicit_class_read(
        checker: *const Checker,
        reference: *const Reference,
        text: []const u8,
        tracks_class: bool,
    ) bool {
        assert(reference.node < checker.tree.count());
        assert(text.len > 0);

        if (!tracks_class) return false;
        if (reference.context != .load) return false;
        if (!identifier.equal(text, "super")) return false;
        return !is_augmented_target(checker.tree, reference.node);
    }

    fn implicit_type_parameters(checker: *const Checker, declaration: *const Declaration) bool {
        assert(declaration.scope < checker.semantic.scope_count());
        assert(declaration.name.len > 0);

        if (!checker.version.at_least(.py312)) return false;

        const scope = checker.semantic.scope_at(declaration.scope);
        if (scope.kind != .class) return false;
        if (!identifier.equal(declaration.name, "__type_params__")) return false;
        return checker.semantic.scope_at(scope.parent).kind == .type;
    }

    fn conditional_annotations_report(
        checker: *Checker,
        declaration: *const Declaration,
        kind: CheckKind,
    ) void {
        assert(declaration.scope < checker.semantic.scope_count());
        assert(kind == .global_after_use or kind == .nonlocal_after_use);

        if (!checker.version.at_least(.py314)) return;
        if (!identifier.equal(declaration.name, "__conditional_annotations__")) return;

        const scope = checker.semantic.scope_at(declaration.scope);

        const first = switch (scope.kind) {
            .class => scope.extension.annotation_conditional_first,
            .module => scope.extension.annotation_first,
            else => none,
        };

        if (first < declaration.node) checker.report(kind, checker.span_of(declaration.node));
    }

    fn references_before(
        checker: *const Checker,
        declaration: *const Declaration,
    ) []const Reference {
        const semantic = checker.semantic;
        const owner = semantic.scope_at(declaration.scope).node;

        assert(owner <= declaration.node);

        const first = reference_from(semantic, owner);
        const enclosing = if (checker.version.at_least(.py313))
            null
        else
            checker.except_try_outermost(.{ .node = declaration.node, .owner = owner });

        const limit = if (enclosing) |held| checker.subtree_end(held) else declaration.node;
        const last = reference_from(semantic, limit);

        assert(first <= last);

        return semantic.reference_slice()[first..last];
    }

    fn except_try_outermost(checker: *const Checker, query: NodeOwner) ?u32 {
        assert(query.owner <= query.node);
        assert(query.node < checker.tree.count());

        var child = query.node;
        var found: ?u32 = null;

        for (0..checker.tree.count()) |_| {
            if (child == query.owner) break;

            const parent = checker.tree.parent_of(child) orelse break;

            if (checker.kind_of(child) == .except_handler) {
                switch (checker.kind_of(parent)) {
                    .@"try", .try_star => found = parent,
                    else => {},
                }
            }

            child = parent;
        }

        return found;
    }

    fn subtree_end(checker: *const Checker, node: u32) u32 {
        assert(node < checker.tree.count());

        var held = node;

        for (0..checker.tree.count()) |_| {
            if (checker.tree.sibling_next_of(held)) |next| {
                assert(next > node);

                return next;
            }

            held = checker.tree.parent_of(held) orelse return checker.tree.count();
        }

        unreachable;
    }

    fn precedes(checker: *const Checker, pair: VisitPair) bool {
        assert(pair.first < checker.tree.count());
        assert(pair.second < checker.tree.count());

        return is_visited_before(checker.tree, checker.version, pair);
    }

    fn written_report(
        checker: *Checker,
        declaration: *const Declaration,
        written: Written,
        kind: CheckKind,
    ) void {
        assert(kind.message().len > 0);
        assert(declaration.name.len > 0);

        if (checker.is_saturated(kind)) return;

        const name_hash = identifier.hash(declaration.name);

        for (checker.semantic.binding_slice()) |*held| {
            if (held.name_hash != name_hash) continue;
            if (!identifier.equal(checker.spelling_text(held), declaration.name)) continue;
            if (!checker.written_matches(declaration, written, held)) continue;

            const span = checker.written_span(declaration, written, held.node);

            switch (written) {
                .annotated, .global_use, .nonlocal_write => checker.report(kind, span),
                .global => {
                    const mention = checker.use_at(declaration).mention_first;

                    checker.report_from(kind, span, mention);
                },
            }

            if (checker.is_saturated(kind)) return;
        }
    }

    fn written_span(
        checker: *const Checker,
        declaration: *const Declaration,
        written: Written,
        held_node: u32,
    ) Span {
        assert(declaration.node < checker.tree.count());
        assert(held_node < checker.tree.count());

        return switch (written) {
            .annotated => if (checker.precedes(.{ .first = held_node, .second = declaration.node }))
                checker.span_of(declaration.node)
            else
                checker.span_of(checker.tree.parent_of(held_node) orelse held_node),
            .global => checker.span_of(
                if (checker.precedes(.{ .first = held_node, .second = declaration.node }))
                    held_node
                else
                    declaration.node,
            ),
            .global_use, .nonlocal_write => checker.span_of(declaration.node),
        };
    }

    fn written_matches(
        checker: *const Checker,
        declaration: *const Declaration,
        written: Written,
        held: *const Binding,
    ) bool {
        assert(held.scope < checker.semantic.scope_count());

        const matches = switch (written) {
            .annotated => checker.annotated_binding(declaration, held),
            .global => held.kind == .global,
            .global_use => checker.global_use_binding(declaration, held),
            .nonlocal_write => checker.nonlocal_write_binding(declaration, held),
        };

        if (!matches) return false;
        return checker.written_in(held, declaration.scope);
    }

    fn written_in(checker: *const Checker, binding: *const Binding, scope: u32) bool {
        assert(scope < checker.semantic.scope_count());

        if (!binding.extension.flags.redirected) return binding.scope == scope;
        return statement_owner(checker.tree, binding.node) == checker.semantic.scope_at(scope).node;
    }

    fn annotated_binding(
        checker: *const Checker,
        declaration: *const Declaration,
        held: *const Binding,
    ) bool {
        assert(declaration.name.len > 0);

        if (declaration.scope == 0) {
            if (!checker.precedes(.{ .first = held.node, .second = declaration.node })) {
                return false;
            }
        }

        return is_annotation_target(checker.tree, held.node);
    }

    fn global_use_binding(
        checker: *const Checker,
        declaration: *const Declaration,
        held: *const Binding,
    ) bool {
        assert(held.scope < checker.semantic.scope_count());

        if (!checker.precedes(.{ .first = held.node, .second = declaration.node })) return false;
        if (!is_write(held.kind)) return false;

        if (declaration.scope == 0) {
            if (is_annotation_target(checker.tree, held.node)) return false;
            if (is_walrus_lifted(checker.view(held.node))) return false;
        }

        return reference_of(checker.semantic, held.node) == null;
    }

    fn nonlocal_write_binding(
        checker: *const Checker,
        declaration: *const Declaration,
        held: *const Binding,
    ) bool {
        assert(declaration.scope < checker.semantic.scope_count());
        assert(held.scope < checker.semantic.scope_count());

        if (!checker.precedes(.{ .first = held.node, .second = declaration.node })) return false;
        if (!is_write(held.kind)) return false;

        if (declaration.scope == 0) {
            if (is_walrus_lifted(checker.view(held.node))) return false;
        }

        return !is_annotation_target(checker.tree, held.node);
    }

    fn spelling_text(checker: *const Checker, item: anytype) []const u8 {
        assert(item.name.end() <= checker.source.len);

        return spelling_of(checker.semantic, checker.source, item);
    }

    fn annotated_store(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .ann_assign);

        if (checker.declared_end == 0) return;

        const named = checker.tree.child_first_of(node) orelse return;
        if (!is_annotation_target(checker.tree, named)) return;
        if (checker.is_saturated(.annotated_global)) return;

        const semantic = checker.semantic;
        const index = reference_of(semantic, named) orelse return;
        const reference = semantic.reference_at(index);
        if (reference.context != .store) return;

        const declaration: Declaration = .{
            .name = checker.spelling_text(&reference),
            .node = node,
            .scope = reference.scope,
        };

        const use = checker.use_at(&declaration);

        if (checker.is_first_before(.{ .first = use.global_first, .second = node })) {
            checker.report(.annotated_global, checker.span_of(node));
        } else if (checker.is_first_before(.{ .first = use.nonlocal_first, .second = node })) {
            checker.report(.annotated_nonlocal, checker.span_of(node));
        } else {
            checker.annotated_store_early(use);
        }
    }

    fn annotated_store_early(checker: *Checker, use: *const NameUse) void {
        const is_global = if (use.global_first == none)
            false
        else if (use.nonlocal_first == none)
            true
        else
            checker.precedes(.{ .first = use.global_first, .second = use.nonlocal_first });

        const node = if (is_global) use.global_first else use.nonlocal_first;
        const reported: CheckKind = if (is_global) .annotated_global else .annotated_nonlocal;

        assert(node != none);
        assert(!checker.version.at_least(.py313));

        checker.report(reported, checker.span_of(node));
    }

    fn nonlocal_bindings(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .nonlocal);
        assert(checker.depth >= 1);

        const at_module = checker.frames[checker.depth - 1].kind == .module;
        const before = checker.errors.count();
        var mention_first: u32 = none;

        for (0..checker.semantic.count() + 1) |_| {
            const held = checker.declaration_next(node) orelse {
                if (!at_module) return;

                if (mention_first != none) {
                    checker.report_from(.nonlocal_at_module, checker.span_of(node), mention_first);
                } else if (checker.errors.count() == before) {
                    checker.report(.nonlocal_at_module, checker.span_of(node));
                } else {}

                return;
            };

            if (checker.is_saturated(.nonlocal_after_use)) continue;

            const declaration: Declaration = .{
                .name = checker.spelling_text(&held),
                .node = node,
                .scope = held.scope,
            };

            const count = checker.errors.count();
            const mention = checker.use_at(&declaration).mention_first;

            checker.nonlocal_uses(&declaration);

            if (at_module) {
                const mentions: VisitPair = .{ .first = mention_first, .second = mention };

                if (checker.errors.count() > count) continue;
                if (checker.is_first_before(mentions)) continue;

                mention_first = mention;

                continue;
            }

            const span = checker.span_of(node);

            switch (checker.nonlocal_found(held.scope, declaration.name)) {
                .bound => {},
                .type_parameter => checker.report_from(.nonlocal_type_parameter, span, mention),
                .unbound => checker.report_from(.nonlocal_without_binding, span, mention),
            }
        }

        unreachable;
    }

    fn nonlocal_uses(checker: *Checker, declaration: *const Declaration) void {
        assert(checker.kind_of(declaration.node) == .nonlocal);
        assert(declaration.scope < checker.semantic.scope_count());

        const use = checker.use_at(declaration);

        if (use.flags.is_parameter) {
            checker.report(.parameter_nonlocal, checker.span_of(declaration.node));
        }

        if (checker.implicit_type_parameters(declaration)) {
            checker.report(.nonlocal_after_assign, checker.span_of(declaration.node));
        }

        checker.conditional_annotations_report(declaration, .nonlocal_after_use);

        if (use.global_first != none) {
            checker.written_report(declaration, .global, .nonlocal_and_global);
        } else if (use.flags.is_global_elsewhere) {
            checker.report_from(
                .nonlocal_and_global,
                checker.span_of(declaration.node),
                use.mention_first,
            );
        } else {}

        if (checker.is_read_before(use, declaration.node)) checker.nonlocal_reads(declaration);

        if (checker.is_written_before(use, declaration)) {
            checker.written_report(declaration, .nonlocal_write, .nonlocal_after_assign);
            checker.written_report(declaration, .annotated, .annotated_nonlocal);
        }
    }

    fn nonlocal_reads(checker: *Checker, declaration: *const Declaration) void {
        assert(declaration.scope < checker.semantic.scope_count());
        assert(declaration.name.len > 0);

        const name_hash = identifier.hash(declaration.name);
        const references = checker.references_before(declaration);

        const tracks_class = checker.semantic.scope_at(declaration.scope).kind == .function and
            identifier.equal(declaration.name, "__class__");

        assert(references.len <= checker.semantic.reference_count());

        for (references) |*reference| {
            if (reference.scope != declaration.scope) continue;

            if (reference.name_hash != name_hash) {
                if (!tracks_class) continue;
            }

            if (!checker.precedes(.{ .first = reference.node, .second = declaration.node })) {
                continue;
            }

            if (reference.extension.flags.annotation) {
                if (checker.annotation_scoped()) continue;
                if (checker.kind_of(reference.node) == .constant) continue;
            }

            const text = checker.spelling_text(reference);

            if (identifier.equal(text, declaration.name)) {
                if (checker.debug_folded(reference)) continue;
            } else {
                if (!checker.implicit_class_read(reference, text, tracks_class)) continue;
            }

            const kind: CheckKind = switch (reference.context) {
                .delete, .store => .nonlocal_after_assign,
                .load => if (is_augmented_target(checker.tree, reference.node))
                    continue
                else
                    .nonlocal_after_use,
            };

            checker.report(kind, checker.span_of(declaration.node));

            if (checker.is_saturated(kind)) return;
        }
    }

    fn nonlocal_found(checker: *const Checker, scope: u32, name: []const u8) Found {
        assert(name.len <= std.math.maxInt(u32));

        const scopes = checker.semantic.scope_slice();

        assert(scope < scopes.len);
        assert(scopes[0].kind == .module);

        var held = scopes[scope].parent;
        var hidden = false;

        for (0..scope_depth_max) |_| {
            if (held == none) return .unbound;

            const outer = scopes[held];

            switch (outer.kind) {
                .class => {
                    if (is_class_cell(name, checker.version)) return .bound;

                    hidden = hidden or checker.local_of(held, name) == .local;
                },
                .comprehension, .function, .lambda => switch (checker.local_of(held, name)) {
                    .declared => {},
                    .global => return .unbound,
                    .local => return .bound,
                },
                .module => return .unbound,
                .type => if (checker.local_of(held, name) == .local) {
                    return if (hidden) .bound else .type_parameter;
                },
                .type_alias => {},
            }

            held = outer.parent;
        }

        return .unbound;
    }

    fn local_of(checker: *const Checker, scope: u32, name: []const u8) Local {
        assert(scope < checker.semantic.scope_count());
        assert(name.len > 0);

        const query: NameQuery = .{ .name = name, .source = checker.source };

        const newest = checker.semantic.binding_newest(scope, &.{
            .name = query.name,
            .source = query.source,
        }) orelse return .declared;

        if (checker.semantic.at(newest).extension.declared == null) return .local;

        const use = use_of(checker.semantic, scope, &query).?;
        if (use.global_first != none) return .global;
        if (use.flags.is_local) return .local;
        return if (use.flags.is_deleted) .local else .declared;
    }

    fn future_track(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);

        if (kind == .import_from) {
            if (checker.is_future_import(node)) {
                if (checker.is_lazy_import(node)) return;

                if (checker.future_allowed) {
                    checker.future_features(node);
                } else {
                    checker.report_from(.future_import_late, checker.future_late_span(node), node);
                }

                return;
            }
        }

        if (node == 0) return;

        const parent = checker.tree.parent_of(node) orelse return;
        if (parent != 0) return;

        const first = checker.tree.child_first_of(0) orelse none;

        if (first == node) {
            if (checker.is_docstring(node)) return;
        }

        if (checker.future_allowed) {
            checker.future_closed_offset = checker.span_of(node).offset;
        }

        checker.future_allowed = false;

        assert(node > 0);
    }

    fn future_late_span(checker: *const Checker, node: u32) Span {
        assert(checker.kind_of(node) == .import_from);
        assert(node < checker.tree.count());

        const span = checker.span_of(node);
        if (checker.version.at_least(.py312)) return span;

        const parent = checker.tree.parent_of(node) orelse return span;
        if (parent != 0) return span;
        if (checker.future_closed_offset == none) return span;
        if (checker.future_closed_offset > span.offset) return span;

        const between = checker.source[checker.future_closed_offset..span.offset];
        if (std.mem.findScalar(u8, between, '\n') != null) return span;

        return column_offset_unbumped(checker.source, span);
    }

    fn is_future_import(checker: *const Checker, node: u32) bool {
        assert(node < none);

        const held = checker.view(node);
        const import = held.as_import() orelse return false;

        assert(held.kind() == .import_from);

        if (import.level() != 0) {
            if (checker.version.at_least(.py313)) return false;
        }

        var positions = held.positions();
        var started = false;
        var found = false;

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            const kind = held.token_kind(position);
            if (kind == .import_keyword) break;

            if (kind == .from_keyword) {
                started = true;

                continue;
            }

            if (!started) continue;
            if (kind != .identifier) continue;
            if (found) return false;

            const text = held.token_at(position).text(checker.source);
            if (!identifier.equal(text, "__future__")) return false;

            found = true;
        }

        if (found) {
            if (checker.version.at_least(.py313)) assert(import.level() == 0);
        }

        return found;
    }

    fn is_docstring(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());

        if (checker.kind_of(node) != .expr) return false;

        const first = checker.view(node).child_first() orelse return false;
        const child = first.unwrap_parenthesized();

        assert(child.index() >= first.index());

        if (child.kind() != .constant) return false;

        var positions = child.positions();
        var found = false;

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            const kind = child.token_kind(position);
            if (kind == .comment) continue;
            if (kind != .string_plain) return false;

            found = true;
        }

        return found;
    }

    fn docstring(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        if (kind != .expr) return;
        if (!checker.version.at_least(.py313)) return;
        if (!checker.is_docstring_position(node)) return;
        if (!checker.is_docstring(node)) return;

        const first = checker.view(node).child_first() orelse return;
        const child = first.unwrap_parenthesized();

        if (checker.string_has_surrogate(child)) {
            checker.report(.docstring_surrogate, checker.span_of(node));
        }
    }

    fn is_docstring_position(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .expr);
        assert(node < checker.tree.count());

        const parent = checker.tree.parent_of(node) orelse return false;
        if (checker.tree.child_first_of(parent) != node) return false;

        const parent_kind = checker.kind_of(parent);
        if (parent_kind == .module) return true;
        if (parent_kind != .block) return false;

        const owner = checker.tree.parent_of(parent) orelse return false;

        return switch (checker.kind_of(owner)) {
            .async_function_def, .class_def, .function_def => true,
            else => false,
        };
    }

    fn string_has_surrogate(checker: *const Checker, child: View) bool {
        assert(child.kind() == .constant);
        assert(child.index() < checker.tree.count());

        var positions = child.positions();

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            if (child.token_kind(position) != .string_plain) continue;

            const text = child.token_at(position).text(checker.source);
            const shape = literal.shape_of(text, 0) orelse continue;
            if (shape.prefix.raw) continue;
            if (shape.prefix.bytes) continue;
            if (surrogate_escape_present(shape.content.text(text))) return true;
        }

        return false;
    }

    fn targets(checker: *Checker, node: u32, kind: Kind) void {
        assert(node < none);

        const held = checker.view(node);
        var children = held.children();

        assert(held.kind() == kind);

        if (kind == .delete) {
            for (0..checker.tree.count()) |_| {
                const child = children.next() orelse break;

                checker.target(child.index(), .target_delete_invalid);
            }

            return;
        }

        const has_star_error = kind == .comprehension and
            checker.tree_has_diag_found_in(checker.span_of(node), .star);

        if (has_star_error) return;

        if (binds_first_child(kind)) {
            const target_first = held.child_first() orelse return;

            checker.assign_target(target_first.index(), target_first.kind());

            return;
        }

        if (kind == .with_item) {
            _ = children.next() orelse return;

            for (0..checker.tree.count()) |_| {
                const child = children.next() orelse break;

                checker.assign_target(child.index(), child.kind());
            }

            return;
        }

        switch (kind) {
            .ann_assign => return checker.ann_assign_target(node, held),
            .aug_assign => {
                const target_first = held.child_first() orelse return;
                return checker.debug_target(target_first.index(), .augmented);
            },
            .named_expr => {
                const target_first = held.child_first() orelse return;
                return checker.debug_target(target_first.index(), .assign);
            },
            .assign => return checker.assign_targets(node, held),
            else => {},
        }
    }

    fn assign_targets(checker: *Checker, node: u32, held: View) void {
        assert(checker.kind_of(node) == .assign);
        assert(held.index() == node);

        if (checker.tree_has_diag_found_in(checker.span_of(node), .equal)) return;

        const assign = held.as_assign() orelse return;
        var found = assign.targets();

        for (0..checker.tree.count()) |_| {
            const child = found.next() orelse break;

            checker.assign_target(child.index(), child.kind());
        }

        assert(found.remaining == 0);
    }

    fn ann_assign_target(checker: *Checker, node: u32, held: View) void {
        assert(checker.kind_of(node) == .ann_assign);
        assert(held.index() == node);

        const target_first = held.child_first() orelse return;
        const valueless = checker.child_index(.{ .node = node, .ordinal = 2 }) == none;

        if (checker.version.at_least(.py314)) {
            if (valueless) {
                const grouped = checker.parenthesized_name(target_first.index());
                if (grouped) return;
            }
        }

        const statement = checker.version == .py38 or
            (valueless and !checker.version.at_least(.py314));
        const override: ?Span = if (statement) checker.span_of(node) else null;

        checker.debug_target_at(target_first.index(), .assign, override);
    }

    fn parenthesized_name(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());

        var held = checker.view(node);
        if (held.kind() != .parenthesized) return false;

        for (0..checker.tree.count()) |_| {
            if (held.kind() != .parenthesized) return held.kind() == .name_node;

            held = held.child_first() orelse return false;
        }

        return false;
    }

    fn assign_target(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node > 0);

        if (kind == .starred) {
            if (checker.annotation_uncompiled(node)) return;

            const before = checker.errors.count();

            checker.target(node, .target_assign_invalid);

            if (checker.errors.count() > before) {
                if (checker.version == .py38) {
                    for (checker.errors.slice()[before..]) |*err| err.span = checker.span_of(node);

                    return;
                }

                for (checker.errors.slice()[before..]) |err| {
                    if (err.kind != .debug_assigned) return;
                }
            }

            checker.report(.starred_target_alone, checker.span_of(node));

            return;
        }

        checker.target(node, .target_assign_invalid);
    }

    fn target(checker: *Checker, node: u32, kind: CheckKind) void {
        assert(kind == .target_assign_invalid or kind == .target_delete_invalid);
        assert(node < checker.tree.count());

        var held = node;

        for (0..checker.tree.count()) |_| {
            const holds = checker.target_holds(held, kind);
            const child = if (holds) checker.tree.child_first_of(held) else null;

            held = child orelse
                checker.target_next(.{ .node = held, .root = node }) orelse
                return;
        }

        unreachable;
    }

    fn target_holds(checker: *Checker, node: u32, kind: CheckKind) bool {
        assert(node < none);

        const form = checker.kind_of(node);

        assert(kind == .target_assign_invalid or kind == .target_delete_invalid);

        switch (form) {
            .attribute, .name_node => checker.debug_target(
                node,
                if (kind == .target_delete_invalid) .delete else .assign,
            ),
            else => {},
        }

        switch (form) {
            .attribute, .error_node, .name_node, .subscript => return false,
            .await, .unary_op => {
                if (checker.view(node).child_first() == null) return false;
            },
            .bin_op => {
                if (checker.view(node).child_at(1) == null) return false;
            },
            .call => {
                const held = checker.view(node);
                const end = held.token_end();
                if (end <= held.token_start()) return false;
                if (checker.raw[end - 1] != .paren_close) return false;
            },
            else => {},
        }

        const deleted = form == .starred and kind == .target_delete_invalid;
        const invalid = !holds_targets(form) or deleted;

        if (invalid) {
            if (checker.tree_has_any_diag_in(checker.span_of(node))) return false;

            const span_38 = checker.version == .py38 and !deleted;
            const span = if (span_38)
                checker.debug_target_span_38(node)
            else
                checker.span_of(node);

            checker.report(kind, span);

            return false;
        }

        if (kind == .target_assign_invalid) checker.starred(node);

        assert(holds_targets(form));

        return true;
    }

    fn target_next(checker: *const Checker, query: NodeRoot) ?u32 {
        assert(query.root <= query.node);
        assert(query.node < checker.tree.count());

        var held = query.node;

        for (0..checker.tree.count()) |_| {
            if (held == query.root) return null;
            if (checker.tree.sibling_next_of(held)) |next| return next;

            held = checker.tree.parent_of(held) orelse return null;
        }

        unreachable;
    }

    fn debug_target(checker: *Checker, node: u32, operation: DebugOperation) void {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        const no_override: ?Span = null;

        checker.debug_target_at(node, operation, no_override);
    }

    fn debug_target_at(
        checker: *Checker,
        node: u32,
        operation: DebugOperation,
        override: ?Span,
    ) void {
        assert(node < checker.tree.count());
        if (override) |held_span| assert(held_span.end() <= checker.source.len);

        if (checker.debug_uncompiled(node)) return;

        var held = checker.view(node);

        for (0..checker.tree.count()) |_| {
            if (held.kind() != .parenthesized) break;

            held = held.child_first() orelse return;
        }

        const kind = held.kind();

        const name: Span = switch (kind) {
            .name_node => held.span(),
            .attribute => checker.identifier_last(held) orelse return,
            else => return,
        };

        assert(name.end() <= checker.source.len);

        const text = name.text(checker.source);
        const constant_38 = checker.version == .py38 and
            kind == .attribute and
            operation != .delete and
            identifier.is_constant(text);

        if (constant_38) {
            const span = override orelse checker.debug_target_span_38(held.index());

            checker.report(.keyword_constant, span);

            return;
        }

        if (!identifier.equal(text, "__debug__")) return;
        if (!checker.debug_target_forbidden(kind, operation)) return;

        const reported: CheckKind = if (operation == .delete)
            .debug_deleted
        else
            .debug_assigned;
        const legacy_38 = checker.version == .py38 and operation != .delete;
        const span = override orelse if (legacy_38)
            checker.debug_target_span_38(held.index())
        else
            held.span();

        checker.report(reported, span);
    }

    fn debug_target_span_38(checker: *const Checker, node: u32) Span {
        assert(node < checker.tree.count());
        assert(checker.version == .py38);

        var child = node;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse break;
            const parent_kind = checker.kind_of(parent);

            if (parent_kind == .with_item) return checker.span_of(parent);
            if (!holds_targets(parent_kind)) break;

            const unparenthesized = parent_kind == .tuple and
                checker.view(parent).token_first(.paren_open) == null;

            if (unparenthesized) {
                if (checker.tree.parent_of(parent)) |grand| {
                    if (binds_first_child(checker.kind_of(grand))) break;
                }
            }

            child = parent;
        }

        return checker.span_of(child);
    }

    fn debug_target_forbidden(
        checker: *const Checker,
        kind: Kind,
        operation: DebugOperation,
    ) bool {
        assert(kind == .attribute or kind == .name_node);
        assert(checker.tree.count() > 0);

        return switch (operation) {
            .assign => true,
            .augmented => kind == .name_node or
                !checker.version.at_least(.py39) or
                checker.version.at_least(.py314),
            .delete => if (kind == .name_node)
                checker.version.at_least(.py310)
            else
                checker.version.at_least(.py314),
        };
    }

    fn debug_name_at(checker: *Checker, debug_name: *const DebugName, kind: CheckKind) void {
        assert(kind == .debug_assigned or kind == .debug_deleted);
        assert(debug_name.name.end() <= checker.source.len);
        assert(debug_name.span.end() <= checker.source.len);

        if (!identifier.equal(debug_name.name.text(checker.source), "__debug__")) return;

        if (debug_name.anchor == anchor_none) {
            checker.report(kind, debug_name.span);
        } else {
            checker.report_from(kind, debug_name.span, debug_name.anchor);
        }
    }

    fn identifier_last(checker: *const Checker, held: View) ?Span {
        assert(held.index() < checker.tree.count());

        var positions = held.positions_of(.identifier);
        var found: ?Span = null;

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;

            found = held.token_at(position).span();
        }

        if (found) |span| assert(span.end() <= checker.source.len);

        return found;
    }

    fn starred(checker: *Checker, node: u32) void {
        assert(node < none);

        const held = checker.view(node);

        assert(holds_targets(held.kind()));

        switch (held.kind()) {
            .list, .tuple => {},
            else => return,
        }

        if (checker.annotation_uncompiled(node)) return;

        var children = held.children();
        var count: u32 = 0;
        var index: u32 = 0;
        var star_first: ?u32 = null;

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;

            if (child.kind() == .starred) {
                if (star_first == null) star_first = index;

                count += 1;
            }

            index += 1;
        }

        assert(count <= index);

        if (count > 1) {
            checker.report_from(.starred_multiple, checker.span_of(node), node);

            return;
        }

        if (star_first) |first| {
            if (first > star_before_max) {
                checker.report_from(.starred_too_many, checker.span_of(node), node);
            }
        }
    }

    fn clauses(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        switch (kind) {
            .@"try", .try_star => checker.handlers(node),
            .match_case => checker.case_patterns(node),
            else => {},
        }
    }

    fn handlers(checker: *Checker, node: u32) void {
        assert(node < none);

        const held = checker.view(node);
        var found = held.children_of(.except_handler);
        const handler_final = found.last() orelse return;

        assert(handler_final.index() > node);

        for (0..checker.tree.count()) |_| {
            const handler = found.next() orelse break;
            if (handler.index() == handler_final.index()) break;

            const blocks = handler.children_of(.block).count();
            const children = handler.children().count();

            assert(blocks <= children);

            if (blocks == children) {
                const span = if (checker.version.at_least(.py310))
                    checker.span_of(handler.index())
                else
                    checker.except_preceding_span(.{
                        .handler = handler.index(),
                        .try_node = node,
                    });

                checker.report(.except_not_last, span);
            }
        }
    }

    fn except_preceding_span(checker: *const Checker, query: ExceptHandler) Span {
        assert(query.try_node < query.handler);
        assert(query.handler < checker.tree.count());

        var previous: ?View = null;
        var children = checker.view(query.try_node).children();

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;
            if (child.index() == query.handler) break;

            previous = child;
        }

        const held = previous orelse return checker.span_of(query.handler);
        const block = if (held.kind() == .block)
            held
        else
            held.children_of(.block).last() orelse return checker.span_of(query.handler);
        const statement = block.children().last() orelse return checker.span_of(query.handler);

        return statement.span();
    }

    fn case_patterns(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .match_case);

        const pattern = checker.view(node).child_first() orelse return;

        var state: PatternWalk = .{
            .alternatives = undefined,
            .captures = null,
            .depth = 0,
            .free = 0,
            .pattern_last = pattern.index(),
        };

        var steps = walk_from(Tree, checker.tree, pattern.index());

        checker.scratch.clear();
        checker.captures_open(&state, pattern);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const proceeding = switch (step) {
                .enter => |held| checker.pattern_enter(&state, held),
                .leave => |held| checker.pattern_leave(&state, held),
            };

            if (!proceeding) return;
        }

        assert(steps.node == null);
        assert(state.depth == 0);
    }

    fn pattern_enter(checker: *Checker, state: *PatternWalk, node: u32) bool {
        assert(node < checker.tree.count());
        assert(state.depth <= alternative_depth_max);

        const kind = checker.kind_of(node);

        if (is_pattern(kind)) state.pattern_last = node;

        switch (kind) {
            .match_as => checker.pattern_irrefutable(node),
            .match_class => checker.pattern_attributes(state, node),
            .match_mapping => checker.pattern_keys(state, node),
            .match_sequence => checker.pattern_stars(node),
            .match_or => {
                if (state.depth == alternative_depth_max) {
                    checker.overrun(.frames_full);

                    return false;
                }

                const count = checker.scratch.count();

                state.alternatives[state.depth] = .{
                    .base = count,
                    .control_end = none,
                    .differs = false,
                    .node = node,
                    .start = count,
                };

                state.depth += 1;
            },
            else => {},
        }

        return true;
    }

    fn pattern_leave(checker: *Checker, state: *PatternWalk, node: u32) bool {
        assert(node < checker.tree.count());
        assert(state.depth <= alternative_depth_max);

        const kind = checker.kind_of(node);

        if (kind == .match_or) checker.alternative_close(state, node);

        switch (kind) {
            .match_as, .match_mapping, .match_star => {
                if (!checker.pattern_store(state, node)) return false;
            },
            else => {},
        }

        if (state.depth == 0) return true;

        const top = &state.alternatives[state.depth - 1];

        if (checker.tree.parent_of(node) == top.node) {
            checker.alternative_done(state, top);
        }

        return true;
    }

    fn captures_open(checker: *Checker, state: *PatternWalk, pattern: View) void {
        assert(checker.scratch.empty());
        assert(state.captures == null);

        const kinds = checker.raw[pattern.token_start()..pattern.token_end()];
        const count: u32 = @intCast(std.mem.countScalar(Kind, kinds, .identifier));

        state.free = count;

        if (count <= name_set_small_max) return;

        const slots = checker.table_slots(.{
            .count = @divFloor(count, 2) + 1,
            .free = count,
        }) orelse return;

        if (slots.len < count) return;

        state.captures = .init(slots);
        state.free = count + @as(u32, @intCast(slots.len));
    }

    fn captures_truncate(checker: *Checker, state: *PatternWalk, count: u32) void {
        assert(count <= checker.scratch.count());

        if (state.captures) |*captures| {
            var index = checker.scratch.count();

            for (count..checker.scratch.count()) |_| {
                index -= 1;

                const text = checker.scratch.get(index).text(checker.source);

                captures.pop(.{ .digest = identifier.hash(text), .index = index });
            }

            assert(index == count);
        }

        checker.scratch.truncate(count);
    }

    fn table_slots(checker: *Checker, options: struct { count: u32, free: u32 }) ?[]Span {
        assert(options.count > 0);

        const capacity = checker.scratch.capacity();
        if (options.free >= capacity) return null;

        const length = name_table_length(.{
            .capacity = capacity - options.free,
            .item_count = options.count,
        }) orelse return null;

        return checker.scratch.buffer[options.free..][0..length];
    }

    fn pattern_store(checker: *Checker, state: *PatternWalk, node: u32) bool {
        assert(node < checker.tree.count());
        assert(state.depth <= alternative_depth_max);

        const name = checker.identifier_last(checker.view(node)) orelse return true;
        if (std.mem.eql(u8, name.text(checker.source), "_")) return true;

        const start = if (state.depth == 0) 0 else state.alternatives[state.depth - 1].start;
        const range: IndexRange = .{ .end = checker.scratch.count(), .start = start };

        if (checker.stored(state, range, name)) {
            const at_node = checker.kind_of(node) == .match_star or
                checker.version.at_least(.py312);
            const span = if (at_node)
                checker.span_of(node)
            else
                checker.span_of(checker.pattern_compiled_last(state.pattern_last));

            checker.report_from(.pattern_name_repeated, span, node);

            return true;
        }

        if (checker.scratch.full()) {
            checker.overrun(.scratch_full);

            return false;
        }

        if (state.captures) |*captures| {
            captures.push(.{
                .digest = identifier.hash(name.text(checker.source)),
                .index = checker.scratch.count(),
            });
        }

        checker.scratch.push(name);

        return true;
    }

    fn stored(
        checker: *const Checker,
        state: *const PatternWalk,
        range: IndexRange,
        name: Span,
    ) bool {
        assert(range.start <= range.end);
        assert(range.end <= checker.scratch.count());
        assert(name.end() <= checker.source.len);

        const text = name.text(checker.source);
        const names = checker.scratch.const_slice();

        const captures = state.captures orelse {
            for (names[range.start..range.end]) |held| {
                if (identifier.equal(held.text(checker.source), text)) return true;
            }

            return false;
        };

        var found = captures.first(identifier.hash(text));

        for (0..names.len) |_| {
            const index = found orelse return false;
            if (index < range.start) return false;

            if (index < range.end) {
                if (identifier.equal(names[index].text(checker.source), text)) return true;
            }

            found = captures.next(index);
        }

        return false;
    }

    fn alternative_done(checker: *Checker, state: *PatternWalk, top: *Alternative) void {
        const count = checker.scratch.count();

        assert(top.base <= count);
        assert(state.pattern_last < checker.tree.count());

        if (top.control_end == none) {
            top.control_end = count;
            top.start = count;

            return;
        }

        assert(top.control_end <= count);

        const same = checker.alternative_same(state, .{
            .base = top.base,
            .control_end = top.control_end,
            .end = count,
        });

        if (!same) {
            if (!top.differs) {
                const target_node = if (checker.version.at_least(.py312))
                    top.node
                else
                    checker.pattern_compiled_last(state.pattern_last);

                checker.report_from(
                    .pattern_alternatives_differ,
                    checker.span_of(target_node),
                    state.pattern_last,
                );
            }

            top.differs = true;
        }

        checker.captures_truncate(state, top.control_end);
    }

    fn alternative_same(
        checker: *const Checker,
        state: *const PatternWalk,
        range: AlternativeRange,
    ) bool {
        assert(range.base <= range.control_end);
        assert(range.control_end <= range.end);

        if (range.end - range.control_end != range.control_end - range.base) return false;

        const control: IndexRange = .{ .end = range.control_end, .start = range.base };

        for (checker.scratch.const_slice()[range.control_end..range.end]) |name| {
            if (!checker.stored(state, control, name)) return false;
        }

        return true;
    }

    fn alternative_close(checker: *Checker, state: *PatternWalk, node: u32) void {
        assert(state.depth > 0);
        assert(state.alternatives[state.depth - 1].node == node);

        state.depth -= 1;

        const closed = state.alternatives[state.depth];
        const outer_start = if (state.depth == 0) 0 else state.alternatives[state.depth - 1].start;

        if (closed.control_end == none) return checker.captures_truncate(state, closed.base);

        assert(outer_start <= closed.base);

        const outer_range: IndexRange = .{ .end = closed.base, .start = outer_start };

        for (checker.scratch.const_slice()[closed.base..closed.control_end]) |name| {
            if (!checker.stored(state, outer_range, name)) continue;

            const target_node = if (checker.version.at_least(.py312))
                node
            else
                checker.pattern_compiled_last(state.pattern_last);

            checker.report_from(.pattern_name_repeated, checker.span_of(target_node), node);

            break;
        }

        checker.captures_truncate(state, closed.control_end);
    }

    fn pattern_compiled_last(checker: *const Checker, pattern_last: u32) u32 {
        assert(is_pattern(checker.kind_of(pattern_last)));
        assert(!checker.version.at_least(.py312));

        var held = pattern_last;
        var owner: u32 = none;
        var owner_skips = false;

        for (0..pattern_last + 1) |_| {
            if (is_pattern(checker.kind_of(held))) {
                if (!checker.is_wildcard(held)) return held;

                const parent = checker.tree.parent_of(held) orelse return held;

                if (parent != owner) {
                    owner = parent;
                    owner_skips = checker.skips_wildcards(parent);
                }

                if (!owner_skips) return held;
            }

            held -= 1;
        }

        unreachable;
    }

    fn skips_wildcards(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(!checker.version.at_least(.py312));

        switch (checker.kind_of(node)) {
            .match_class => return true,
            .match_mapping => return !checker.version.at_least(.py311),
            .match_sequence => {},
            else => return false,
        }

        var children = checker.view(node).children();
        var captures = false;

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;

            if (!checker.is_wildcard(child.index())) {
                captures = true;
            } else if (child.kind() == .match_star) {
                return true;
            } else {}
        }

        return !captures;
    }

    fn is_wildcard(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());

        const held = checker.view(node);

        switch (held.kind()) {
            .match_as => if (held.child_first() != null) return false,
            .match_star => {},
            else => return false,
        }

        const name = checker.identifier_last(held) orelse return false;

        return std.mem.eql(u8, name.text(checker.source), "_");
    }

    fn pattern_irrefutable(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .match_as);

        const held = checker.view(node);
        if (held.child_first() != null) return;
        if (checker.irrefutable_allowed(node)) return;

        const name = checker.identifier_last(held);
        const text = if (name) |found| found.text(checker.source) else "_";
        const wildcard = std.mem.eql(u8, text, "_");

        const reported: CheckKind = if (wildcard)
            .irrefutable_case_not_last
        else
            .irrefutable_capture_not_last;

        checker.report(reported, checker.span_of(node));
    }

    fn irrefutable_allowed(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .match_as);

        var child = node;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return true;

            switch (checker.kind_of(parent)) {
                .match_as => {},
                .match_or => if (!checker.is_child_last(child)) return false,
                .match_case => return checker.case_allows_irrefutable(parent),
                else => return true,
            }

            child = parent;
        }

        return true;
    }

    fn case_allows_irrefutable(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .match_case);

        const held = checker.view(node);
        if (held.children().count() > 2) return true;

        var later = held.sibling_next();

        for (node..checker.tree.count()) |_| {
            const sibling = later orelse return true;
            if (sibling.kind() == .match_case) return false;

            later = sibling.sibling_next();
        }

        return true;
    }

    fn pattern_stars(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .match_sequence);
        assert(node < checker.tree.count());

        var children = checker.view(node).children();
        var index: u32 = 0;
        var star_count: u32 = 0;
        var star_unpacked = false;

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;

            if (child.kind() == .match_star) {
                star_count += 1;

                if (star_count > 1) {
                    checker.report_from(.pattern_star_multiple, checker.span_of(node), node);
                } else {
                    star_unpacked = index > star_before_max and !checker.is_wildcard(child.index());
                }
            }

            index += 1;
        }

        assert(star_count <= index);

        if (star_count > 1) return;
        if (star_unpacked) {
            checker.report_from(.pattern_star_too_many, checker.span_of(node), node);
        }
    }

    fn pattern_attributes(checker: *Checker, state: *const PatternWalk, node: u32) void {
        assert(checker.kind_of(node) == .match_class);

        const held = checker.view(node);
        const kinds = checker.raw[held.token_start()..held.token_end()];
        const count: u32 = @intCast(std.mem.countScalar(Kind, kinds, .equal));

        if (count > name_set_small_max) {
            if (checker.table_slots(.{ .count = count + 1, .free = state.free })) |slots| {
                return checker.pattern_attributes_hashed(held, slots);
            }
        }

        var positions = held.positions_of(.identifier);

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            var later = positions;

            for (position..checker.tokens.len + 1) |_| {
                const repeated = later.next() orelse break;

                if (!checker.attributes_equal(held, .{ .first = position, .second = repeated })) {
                    continue;
                }

                checker.pattern_attribute_report(held, repeated);
            }
        }
    }

    fn pattern_attributes_hashed(checker: *Checker, held: View, slots: []Span) void {
        assert(held.kind() == .match_class);
        assert(slots.len > name_set_small_max);

        const first = checker.attribute_repeated(held, slots, none);
        if (first.repeated == none) return;

        checker.pattern_attribute_report(held, first.repeated);

        _ = checker.attribute_repeated(held, slots, first.repeated);
    }

    fn attribute_repeated(
        checker: *Checker,
        held: View,
        slots: []Span,
        reported: u32,
    ) AttributePair {
        assert(held.kind() == .match_class);
        assert(slots.len > name_set_small_max);

        var found: AttributePair = .{ .first = none, .repeated = none };
        var positions = held.positions_of(.identifier);
        var table: KeyTable = .init(slots);

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            const first = checker.attribute_first(held, &table, position) orelse continue;
            const collects = reported == none;
            const earlier = collects and first < found.first;

            if (earlier) found = .{ .first = first, .repeated = position };
            if (collects) continue;
            if (position == reported) continue;

            checker.pattern_attribute_report(held, position);
        }

        return found;
    }

    fn attribute_first(
        checker: *const Checker,
        held: View,
        table: *KeyTable,
        position: u32,
    ) ?u32 {
        assert(held.kind() == .match_class);
        assert(position < checker.tokens.len);

        const text = held.token_at(position).text(checker.source);
        var probe = table.probe_of(identifier.hash(text));

        for (0..table.slots.len) |_| {
            const slot = table.held(probe) orelse {
                table.insert(probe, position);

                return null;
            };

            if (slot.length == probe.digest) {
                if (checker.attributes_equal(held, .{ .first = slot.offset, .second = position })) {
                    return slot.offset;
                }
            }

            probe.step(table);
        }

        unreachable;
    }

    fn pattern_attribute_report(checker: *Checker, held: View, position: u32) void {
        assert(held.kind() == .match_class);
        assert(position < checker.tokens.len);

        const name = held.token_at(position).span();

        const span = if (checker.errors.full())
            name
        else
            checker.match_class_value_span(held, position, name);

        checker.report_from(.pattern_attribute_repeated, span, held.index());
    }

    fn attributes_equal(
        checker: *const Checker,
        held: View,
        pair: struct { first: u32, second: u32 },
    ) bool {
        assert(pair.first < pair.second);
        assert(held.kind() == .match_class);

        return identifier.equal(
            held.token_at(pair.first).text(checker.source),
            held.token_at(pair.second).text(checker.source),
        );
    }

    fn pattern_keys(checker: *Checker, state: *const PatternWalk, node: u32) void {
        assert(checker.kind_of(node) == .match_mapping);

        const count = checker.view(node).children().count();

        if (count > name_set_small_max) {
            if (checker.table_slots(.{ .count = count + 1, .free = state.free })) |slots| {
                return checker.pattern_keys_hashed(node, slots);
            }
        }

        var keys = checker.view(node).children();

        for (0..checker.tree.count()) |_| {
            const key = keys.next() orelse break;
            if (is_pattern(key.kind())) continue;

            if (checker.key_before(node, key)) {
                checker.report_from(.pattern_key_repeated, checker.span_of(node), node);
            }
        }
    }

    fn pattern_keys_hashed(checker: *Checker, node: u32, slots: []Span) void {
        assert(checker.kind_of(node) == .match_mapping);
        assert(slots.len > name_set_small_max);

        var keys = checker.view(node).children();
        var table: KeyTable = .init(slots);

        for (0..checker.tree.count()) |_| {
            const key = keys.next() orelse break;
            if (is_pattern(key.kind())) continue;

            const digest = checker.keys_of().hash_of(key) orelse continue;
            var probe = table.probe_of(digest);

            for (0..slots.len) |_| {
                const held = table.held(probe) orelse {
                    table.insert(probe, key.index());

                    break;
                };

                if (held.length == probe.digest) {
                    if (checker.keys_of().equal(checker.view(held.offset), key)) {
                        checker.report_from(.pattern_key_repeated, checker.span_of(node), node);

                        break;
                    }
                }

                probe.step(&table);
            }
        }
    }

    fn key_before(checker: *const Checker, node: u32, key: View) bool {
        assert(key.index() > node);

        var earlier = checker.view(node).children();

        for (0..checker.tree.count()) |_| {
            const held = earlier.next() orelse break;
            if (held.index() >= key.index()) break;
            if (is_pattern(held.kind())) continue;
            if (checker.keys_of().equal(held, key)) return true;
        }

        return false;
    }

    fn patterns(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        const reported: CheckKind = switch (kind) {
            .match_mapping => .pattern_key_invalid,
            .match_value => .pattern_value_invalid,
            else => return,
        };

        var found = checker.view(node).children();

        for (0..checker.tree.count()) |_| {
            const held = found.next() orelse break;

            assert(held.index() > node);

            if (checker.literal_invalid(held)) {
                const span = if (kind == .match_mapping) checker.span_of(node) else held.span();

                checker.report(reported, span);
            }
        }
    }

    fn keys_of(checker: *const Checker) Keys {
        assert(checker.source.len <= std.math.maxInt(u32));

        return .{ .source = checker.source, .version = checker.version };
    }

    fn literal_invalid(checker: *const Checker, held: View) bool {
        assert(held.index() < checker.tree.count());

        return switch (held.kind()) {
            .bin_op => checker.keys_of().complex_overflows(held),
            .joined_str => checker.version.at_least(.py314) or
                !checker.joined_string_is_template(held),
            else => false,
        };
    }

    fn parameters(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);

        switch (kind) {
            .arguments, .lambda => {},
            else => return,
        }

        const class_name = checker.mangler_of(node);
        const argument_count = checker.view(node).children_of(.arg).count();
        if (argument_count == 0) return;

        if (argument_count <= name_set_small_max) {
            checker.parameters_small(node, class_name);

            return;
        }

        const table_length = name_table_length(.{
            .capacity = checker.scratch.capacity(),
            .item_count = argument_count,
        }) orelse {
            checker.parameters_linear(node, class_name);

            return;
        };

        checker.scratch.clear();

        var set: NameSet = .init(
            checker.scratch.buffer[0..table_length],
            checker.source,
            class_name,
            true,
        );
        for ([_]ParameterPass{ .regular, .vararg, .kwarg }) |pass| {
            var found = checker.view(node).children_of(.arg);

            for (0..checker.tree.count()) |_| {
                const child = found.next() orelse break;
                if (parameter_pass_of(checker.raw, child.token_start()) != pass) continue;

                const argument = child.as_argument() orelse continue;
                const position = argument.name_token() orelse continue;
                const name = child.token_at(position).span();

                if (set.insert(name)) {
                    checker.report(
                        .duplicate_parameter,
                        checker.parameter_duplicate_span(node, name),
                    );
                }
            }
        }

        assert(checker.scratch.empty());
    }

    fn parameters_small(checker: *Checker, node: u32, class_name: ?[]const u8) void {
        assert(node < checker.tree.count());
        if (class_name) |held| assert(held.len > 0);

        var held_names: [name_set_small_max]Span = undefined;
        var count: u32 = 0;

        for ([_]ParameterPass{ .regular, .vararg, .kwarg }) |pass| {
            var found = checker.view(node).children_of(.arg);

            for (0..name_set_small_max + 1) |_| {
                const child = found.next() orelse break;
                if (parameter_pass_of(checker.raw, child.token_start()) != pass) continue;

                const argument = child.as_argument() orelse continue;
                const position = argument.name_token() orelse continue;
                const name = child.token_at(position).span();

                if (span_slice_seen(&.{
                    .class_name = class_name,
                    .items = held_names[0..count],
                    .mangle = true,
                    .name = name,
                    .source = checker.source,
                })) {
                    checker.report(
                        .duplicate_parameter,
                        checker.parameter_duplicate_span(node, name),
                    );

                    continue;
                }

                assert(count < name_set_small_max);

                held_names[count] = name;
                count += 1;
            }
        }
    }

    fn parameters_linear(checker: *Checker, node: u32, class_name: ?[]const u8) void {
        assert(node < checker.tree.count());
        if (class_name) |held| assert(held.len > 0);

        checker.scratch.clear();

        for ([_]ParameterPass{ .regular, .vararg, .kwarg }) |pass| {
            var found = checker.view(node).children_of(.arg);

            for (0..checker.tree.count()) |_| {
                const child = found.next() orelse break;
                if (parameter_pass_of(checker.raw, child.token_start()) != pass) continue;

                const argument = child.as_argument() orelse continue;
                const position = argument.name_token() orelse continue;
                const name = child.token_at(position).span();

                if (checker.seen(name, class_name, true)) {
                    checker.report(
                        .duplicate_parameter,
                        checker.parameter_duplicate_span(node, name),
                    );

                    continue;
                }

                if (checker.scratch.full()) {
                    checker.overrun(.scratch_full);

                    return;
                }

                checker.scratch.push(name);
            }
        }

        assert(checker.scratch.count() <= checker.scratch.capacity());
    }

    fn parameter_duplicate_span(checker: *const Checker, node: u32, name: Span) Span {
        assert(node < checker.tree.count());
        assert(name.end() <= checker.source.len);

        if (checker.version.at_least(.py310)) return name;
        if (checker.kind_of(node) == .lambda) return checker.span_of(node);

        const owner = checker.tree.parent_of(node) orelse node;
        return checker.statement_head_span(owner);
    }

    fn seen(
        checker: *const Checker,
        name: Span,
        class_name: ?[]const u8,
        mangle_name: bool,
    ) bool {
        assert(name.end() <= checker.source.len);
        assert(checker.scratch.count() <= checker.scratch.capacity());
        if (class_name) |held| assert(held.len > 0);

        const text = name.text(checker.source);

        for (checker.scratch.const_slice()) |held| {
            if (mangled_equal(&.{
                .class_name = class_name,
                .left = held.text(checker.source),
                .mangle_left = true,
                .mangle_right = mangle_name,
                .right = text,
            })) {
                return true;
            }
        }

        return false;
    }

    fn mangler_of(checker: *const Checker, node: u32) ?[]const u8 {
        assert(node < checker.tree.count());
        assert(checker.tree.count() > 0);

        if (checker.kind_of(node) == .type_params) {
            if (checker.tree.parent_of(node)) |parent| {
                if (checker.kind_of(parent) == .class_def) return checker.class_spelling(parent);
            }
        }

        var child = checker.tree.rise_of(node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return null;

            if (checker.kind_of(parent) == .class_def) {
                const child_kind = checker.kind_of(child);

                if (child_kind == .block) return checker.class_spelling(parent);

                if (child_kind != .decorator) {
                    if (checker.generic(parent)) return null;
                }
            }

            child = checker.tree.rise_of(parent).top;
        }

        return null;
    }

    fn class_spelling(checker: *const Checker, node: u32) ?[]const u8 {
        assert(checker.kind_of(node) == .class_def);
        assert(node < checker.tree.count());

        const held = checker.view(node);
        const position = held.token_first(.identifier) orelse return null;
        const stripped = identifier.stripped(held.token_at(position).text(checker.source));
        if (stripped.len == 0) return null;

        return stripped;
    }

    fn walrus(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        if (kind == .comprehension) return checker.walrus_iterable(node);
        if (kind == .named_expr) {
            checker.walrus_scope(node);

            return checker.walrus_home(node);
        }
        if (!opens_comprehension(kind)) return;

        checker.walrus_rebind(node);
    }

    fn walrus_home(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .named_expr);

        const comprehension = walrus_comprehension(checker.view(node)) orelse return;

        const kind: CheckKind = switch (checker.home_of(comprehension)) {
            .class => .walrus_comprehension_in_class,
            .free => return checker.walrus_global_mangled(.{
                .comprehension = comprehension,
                .node = node,
            }),
            .generic => .walrus_comprehension_in_generic,
            .type_alias => .walrus_comprehension_in_type_alias,
            .type_bound => .walrus_comprehension_in_type_bound,
        };

        const target_first = checker.view(node).child_first();
        const base = if (target_first) |held|
            held.unwrap_parenthesized().span()
        else
            checker.span_of(node);

        const span = if (checker.version.at_least(.py310))
            base
        else
            column_offset_unbumped(checker.source, base);

        checker.report_from(kind, span, node);
    }

    fn walrus_global_mangled(checker: *Checker, query: WalrusComprehension) void {
        assert(checker.kind_of(query.node) == .named_expr);
        assert(opens_comprehension(checker.kind_of(query.comprehension)));

        if (checker.version.at_least(.py311)) return;

        const target_first = checker.view(query.node).child_first() orelse return;
        if (target_first.kind() != .name_node) return;

        const spelled = spelled_for(checker.semantic, target_first.span()) orelse return;
        var scope = checker.scope_of(query.comprehension);

        for (0..checker.tree.count()) |_| {
            if (scope.kind != .comprehension) break;

            scope = checker.scope_of(scope.node);
        }

        if (scope.kind != .function) return;

        const owner = owner_of(checker.semantic, scope.node) orelse return;

        const use = use_of(checker.semantic, owner, &.{
            .name = spelled,
            .source = checker.source,
        }) orelse return;

        if (!checker.is_first_before(.{ .first = use.global_first, .second = query.node })) return;

        checker.report(.nonlocal_without_binding, target_first.span());
    }

    fn home_of(checker: *const Checker, node: u32) Home {
        assert(opens_comprehension(checker.kind_of(node)));

        var below = node;
        var child = checker.tree.rise_of(node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return .free;
            const kind = checker.kind_of(parent);

            switch (kind) {
                .async_function_def, .function_def => {
                    if (checker.kind_of(child) == .block) return .free;

                    if (checker.annotates(.{ .below = below, .child = child })) {
                        if (checker.generic(parent)) return .generic;
                    }
                },
                .class_def => {
                    if (checker.kind_of(child) == .block) return .class;
                    if (checker.generic(parent)) return .generic;
                },
                .lambda => if (checker.tree.sibling_next_of(child) == null) return .free,
                .param_spec, .type_var, .type_var_tuple => return .type_bound,
                .type_alias => if (checker.kind_of(child) != .type_params) return .type_alias,
                else => {},
            }

            below = child;
            child = checker.tree.rise_of(parent).top;
        }

        return .free;
    }

    fn annotates(checker: *const Checker, options: struct { below: u32, child: u32 }) bool {
        assert(options.child < checker.tree.count());
        assert(options.below < checker.tree.count());

        return switch (checker.kind_of(options.child)) {
            .arguments => checker.kind_of(options.below) == .arg,
            .decorator, .type_params => false,
            else => true,
        };
    }

    fn generic(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .async_function_def or kind == .class_def or kind == .function_def);

        return checker.view(node).child_first_of(.type_params) != null;
    }

    fn walrus_iterable(checker: *Checker, node: u32) void {
        assert(node < none);

        const iterable = checker.view(node).child_at(1) orelse return;
        var steps = walk_from(Tree, checker.tree, iterable.index());

        assert(iterable.index() > node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const held = switch (step) {
                .enter => |entered| entered,
                .leave => continue,
            };

            if (checker.kind_of(held) == .named_expr) {
                const base = checker.span_of(held);
                const span = if (checker.version.at_least(.py310))
                    base
                else
                    column_offset_unbumped(checker.source, base);

                checker.report_from(.walrus_in_comprehension_iterable, span, held);
            }
        }

        assert(steps.node == null);
    }

    fn walrus_rebind(checker: *Checker, node: u32) void {
        assert(opens_comprehension(checker.kind_of(node)));

        const class_name = checker.mangler_of(node);

        checker.walrus_rebind_targets(node, class_name);
        checker.walrus_rebind_named(node, class_name);
    }

    fn walrus_rebind_targets(checker: *Checker, node: u32, class_name: ?[]const u8) void {
        assert(opens_comprehension(checker.kind_of(node)));
        if (class_name) |held| assert(held.len > 0);

        checker.scratch.clear();

        var clauses_found = checker.view(node).children_of(.comprehension);

        for (0..checker.tree.count()) |_| {
            const clause = clauses_found.next() orelse break;

            if (clause.child_first()) |target_first| {
                checker.comprehension_target_push(.{ .node = target_first.index(), .owner = node });
            }

            var parts = clause.children();
            _ = parts.next() orelse continue;
            _ = parts.next() orelse continue;

            for (0..checker.tree.count()) |_| {
                const filter = parts.next() orelse break;

                checker.walrus_check_subtree(
                    .{ .node = filter.index(), .owner = node },
                    class_name,
                );
            }
        }

        if (checker.kind_of(node) == .dict_comp) {
            const value = checker.child_index(.{ .node = node, .ordinal = 1 });
            if (value != none) {
                if (checker.kind_of(value) != .comprehension) {
                    checker.walrus_check_subtree(.{ .node = value, .owner = node }, class_name);
                }
            }

            const key = checker.child_index(.{ .node = node, .ordinal = 0 });
            if (key != none) {
                if (checker.kind_of(key) != .comprehension) {
                    checker.walrus_check_subtree(.{ .node = key, .owner = node }, class_name);
                }
            }

            return;
        }

        var children = checker.view(node).children();

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;
            if (child.kind() == .comprehension) break;

            checker.walrus_check_subtree(.{ .node = child.index(), .owner = node }, class_name);
        }
    }

    fn walrus_check_subtree(
        checker: *Checker,
        query: NodeOwner,
        class_name: ?[]const u8,
    ) void {
        assert(query.node > query.owner);
        assert(opens_comprehension(checker.kind_of(query.owner)));
        if (class_name) |held| assert(held.len > 0);

        const mangle_walrus = checker.version.at_least(.py311);
        var steps = walk_from(Tree, checker.tree, query.node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const held = switch (step) {
                .enter => |entered| entered,
                .leave => continue,
            };

            if (checker.kind_of(held) != .named_expr) continue;
            if (checker.lambda_between(.{ .node = held, .root = query.owner })) continue;

            const target_held = checker.view(held).child_first() orelse continue;
            const target_first = target_held.unwrap_parenthesized();

            if (checker.seen(target_first.span(), class_name, mangle_walrus)) {
                const base = target_first.span();
                const span = if (checker.version.at_least(.py310))
                    base
                else
                    column_offset_unbumped(checker.source, base);

                checker.report_from(
                    .walrus_rebinds_comprehension_variable,
                    span,
                    target_first.index(),
                );
            }
        }

        assert(steps.node == null);
    }

    fn walrus_rebind_named(checker: *Checker, node: u32, class_name: ?[]const u8) void {
        assert(opens_comprehension(checker.kind_of(node)));
        if (class_name) |held| assert(held.len > 0);

        checker.scratch.clear();

        var clauses_found = checker.view(node).children_of(.comprehension);

        for (0..checker.tree.count()) |_| {
            const clause = clauses_found.next() orelse break;

            if (clause.child_first()) |target_first| {
                checker.walrus_target_check(
                    .{ .node = target_first.index(), .owner = node },
                    class_name,
                );
            }

            var parts = clause.children();
            _ = parts.next() orelse continue;
            _ = parts.next() orelse continue;

            for (0..checker.tree.count()) |_| {
                const filter = parts.next() orelse break;

                checker.walrus_named_push(.{ .node = filter.index(), .owner = node });
            }
        }
    }

    fn walrus_target_check(
        checker: *Checker,
        query: NodeOwner,
        class_name: ?[]const u8,
    ) void {
        assert(query.node > query.owner);
        assert(opens_comprehension(checker.kind_of(query.owner)));
        if (class_name) |held| assert(held.len > 0);

        var steps = walk_from(Tree, checker.tree, query.node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const held = switch (step) {
                .enter => |entered| entered,
                .leave => continue,
            };

            const kind = checker.kind_of(held);

            if (kind == .named_expr) {
                if (checker.scope_of(held).node != query.owner) continue;
                if (checker.in_nested_iterable(.{ .node = held, .stop = query.node })) continue;

                const span = if (checker.version.at_least(.py310))
                    if (checker.view(held).child_first()) |first|
                        first.span()
                    else
                        checker.span_of(held)
                else
                    checker.span_of(query.owner);

                checker.report_from(.walrus_rebinds_comprehension_variable, span, held);

                continue;
            }

            if (kind != .name_node) continue;
            if (checker.is_named_target(held)) continue;
            if (checker.scope_of(held).node != query.owner) continue;

            if (checker.seen(checker.span_of(held), class_name, true)) {
                const span = if (checker.version.at_least(.py310))
                    checker.span_of(held)
                else
                    checker.span_of(query.owner);

                checker.report_from(.walrus_rebinds_comprehension_variable, span, held);
            }
        }

        assert(steps.node == null);
    }

    fn walrus_named_push(checker: *Checker, query: NodeOwner) void {
        assert(query.node > query.owner);
        assert(opens_comprehension(checker.kind_of(query.owner)));

        var steps = walk_from(Tree, checker.tree, query.node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const held = switch (step) {
                .enter => |entered| entered,
                .leave => continue,
            };

            if (checker.kind_of(held) != .named_expr) continue;
            if (checker.scope_of(held).node != query.owner) continue;

            const target_first = checker.view(held).child_first() orelse continue;

            if (checker.scratch.full()) {
                checker.overrun(.scratch_full);

                return;
            }

            checker.scratch.push(target_first.unwrap_parenthesized().span());
        }

        assert(steps.node == null);
    }

    fn in_nested_iterable(checker: *const Checker, bounds: struct { node: u32, stop: u32 }) bool {
        assert(bounds.node >= bounds.stop);
        assert(bounds.node < checker.tree.count());

        var child = bounds.node;

        for (0..checker.tree.count()) |_| {
            if (child == bounds.stop) return false;

            const parent = checker.tree.parent_of(child) orelse return false;

            if (checker.kind_of(parent) == .comprehension) {
                if (checker.child_index(.{ .node = parent, .ordinal = 1 }) == child) return true;
            }

            child = parent;
        }

        return false;
    }

    fn is_named_target(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.kind_of(node) == .name_node);

        var child = node;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return false;

            if (checker.kind_of(parent) == .named_expr) {
                return checker.child_index(.{ .node = parent, .ordinal = 0 }) == child;
            }

            if (checker.kind_of(parent) != .parenthesized) return false;

            child = parent;
        }

        unreachable;
    }

    fn lambda_between(checker: *const Checker, options: struct { node: u32, root: u32 }) bool {
        assert(options.node > options.root);
        assert(checker.kind_of(options.root).is_boundary());

        var child = checker.tree.rise_of(options.node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return false;
            if (parent == options.root) return false;

            if (checker.kind_of(parent) == .lambda) {
                if (checker.tree.sibling_next_of(child) == null) return true;
            }

            child = checker.tree.rise_of(parent).top;
        }

        return false;
    }

    fn comprehension_target_push(checker: *Checker, query: NodeOwner) void {
        assert(query.node < checker.tree.count());
        assert(opens_comprehension(checker.kind_of(query.owner)));

        var steps = walk_from(Tree, checker.tree, query.node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const held = switch (step) {
                .enter => |entered| entered,
                .leave => continue,
            };

            if (checker.kind_of(held) != .name_node) continue;

            const in_target = if (checker.version.at_least(.py312))
                checker.target_bound(.{ .node = held, .root = query.node })
            else
                checker.scope_of(held).node == query.owner;

            if (!in_target) continue;

            if (checker.scratch.full()) {
                checker.overrun(.scratch_full);

                return;
            }

            checker.scratch.push(checker.span_of(held));
        }

        assert(checker.scratch.count() <= checker.scratch.capacity());
    }

    fn target_bound(checker: *const Checker, options: struct { node: u32, root: u32 }) bool {
        assert(checker.kind_of(options.node) == .name_node);
        assert(options.node >= options.root);

        var held = options.node;

        for (0..checker.tree.count()) |_| {
            if (held == options.root) return true;

            const parent = checker.tree.parent_of(held) orelse return false;
            if (!holds_targets(checker.kind_of(parent))) return false;

            held = parent;
        }

        return false;
    }

    fn walrus_scope(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .named_expr);

        const scope = checker.scope_of(node);
        const type_scope = checker.type_scope_of(scope) orelse return;
        const use: ScopeUse = .{ .expression = .named_expression, .scope = type_scope };

        checker.report(.{ .expression_in_type_scope = use }, checker.span_of(node));
    }

    fn debug_bindings(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        if (checker.debug_uncompiled(node)) return;

        const held = checker.view(node);

        switch (kind) {
            .alias => {
                const alias = held.as_alias() orelse return;
                const asname = alias.asname_token();
                const position = asname orelse held.token_first(.identifier);

                if (asname == null) {
                    if (held.token_first(.dot) != null) {
                        if (!checker.version.at_least(.py39)) return;
                    }
                }

                if (position) |found| {
                    const name = held.token_at(found).span();
                    const span = checker.debug_alias_span(node, held, name);

                    checker.debug_name_at(&.{ .name = name, .span = span }, .debug_assigned);
                }
            },
            .arg,
            .async_function_def,
            .class_def,
            .function_def,
            .keyword,
            .param_spec,
            .type_var,
            .type_var_tuple,
            => {
                const position = held.token_first(.identifier) orelse return;
                const name = held.token_at(position).span();
                const span = checker.debug_header_span(node, kind, held, name);

                const debug_name: DebugName = .{
                    .anchor = if (kind == .arg) node else anchor_none,
                    .name = name,
                    .span = span,
                };

                checker.debug_name_at(&debug_name, .debug_assigned);
            },
            .except_handler, .match_as, .match_class, .match_mapping, .match_star => {
                checker.debug_clause_bindings(kind, held);
            },
            .type_alias => {
                const name = held.child_first() orelse return;
                if (name.kind() != .name_node) return;

                const span = if (checker.version.at_least(.py314))
                    name.span()
                else
                    checker.span_of(node);

                checker.debug_name_at(&.{ .name = name.span(), .span = span }, .debug_assigned);
            },
            else => {},
        }
    }

    fn debug_clause_bindings(checker: *Checker, kind: Kind, held: View) void {
        assert(held.index() < checker.tree.count());
        assert(held.kind() == kind);

        var positions = held.positions_of(.identifier);

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            const name = held.token_at(position).span();
            const text = name.text(checker.source);
            if (!identifier.equal(text, "__debug__")) continue;

            const span = checker.debug_clause_span(kind, held, position, name);

            checker.debug_name_at(&.{ .name = name, .span = span }, .debug_assigned);
        }
    }

    fn debug_alias_span(checker: *const Checker, node: u32, held: View, name: Span) Span {
        assert(checker.kind_of(node) == .alias);
        assert(held.index() == node);

        if (!checker.version.at_least(.py39)) return name;
        if (checker.version.at_least(.py314)) return held.span();

        return checker.span_of(checker.tree.parent_of(node) orelse node);
    }

    fn debug_header_span(
        checker: *const Checker,
        node: u32,
        kind: Kind,
        held: View,
        name: Span,
    ) Span {
        assert(checker.kind_of(node) == kind);
        assert(held.index() == node);
        assert(name.end() <= checker.source.len);

        return switch (kind) {
            .async_function_def, .function_def => if (checker.version.at_least(.py39))
                checker.statement_head_span(node)
            else
                name,
            .class_def => if (checker.version.at_least(.py39))
                checker.statement_head_span(node)
            else
                check_support.debug_class_span_38(held, name),
            .arg => if (checker.version.at_least(.py312))
                if (held.child_first()) |ann|
                    Span.between(.{ .start = name.offset, .stop = ann.span().end() })
                else
                    name
            else if (checker.version.at_least(.py39))
                checker.argument_owner_span(node)
            else
                name,
            .keyword => if (checker.version.at_least(.py312))
                held.span()
            else if (checker.version.at_least(.py39))
                checker.statement_head_span(checker.tree.parent_of(node) orelse node)
            else
                name,
            .param_spec, .type_var, .type_var_tuple => held.span(),
            else => name,
        };
    }

    fn debug_clause_span(
        checker: *const Checker,
        kind: Kind,
        held: View,
        position: u32,
        name: Span,
    ) Span {
        assert(held.index() < checker.tree.count());
        assert(position < checker.tokens.len);
        assert(name.end() <= checker.source.len);

        const node = held.index();

        assert(checker.kind_of(node) == kind);

        return switch (kind) {
            .except_handler => if (checker.version.at_least(.py39))
                checker.span_of(node)
            else
                name,
            .match_as, .match_mapping => if (checker.version.at_least(.py312))
                checker.span_of(node)
            else
                checker.span_of(checker.pattern_last_of(node)),
            .match_star => checker.span_of(node),
            .match_class => checker.match_class_value_span(held, position, name),
            else => name,
        };
    }

    fn argument_owner_span(checker: *const Checker, node: u32) Span {
        assert(checker.kind_of(node) == .arg);
        assert(node < checker.tree.count());

        const arguments = checker.tree.parent_of(node) orelse return checker.span_of(node);
        if (checker.kind_of(arguments) == .lambda) return checker.span_of(arguments);

        const owner = checker.tree.parent_of(arguments) orelse arguments;
        return checker.statement_head_span(owner);
    }

    fn statement_head_span(checker: *const Checker, node: u32) Span {
        assert(node < checker.tree.count());

        const held = checker.view(node);
        const full = held.span();

        const keyword: Kind = switch (held.kind()) {
            .async_function_def => .async_keyword,
            .class_def => .class_keyword,
            .function_def => .def_keyword,
            else => return full,
        };

        const position = held.token_first(keyword) orelse return full;
        const start = held.token_at(position).span().offset;

        assert(start <= full.end());

        return Span.between(.{ .start = start, .stop = full.end() });
    }

    fn pattern_last_of(checker: *const Checker, node: u32) u32 {
        assert(node < checker.tree.count());
        assert(is_pattern(checker.kind_of(node)));

        var last = node;
        var steps = walk_from(Tree, checker.tree, node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const held = switch (step) {
                .enter => |entered| entered,
                .leave => continue,
            };

            if (is_pattern(checker.kind_of(held))) last = held;
        }

        assert(steps.node == null);

        return last;
    }

    fn match_class_value_span(
        checker: *const Checker,
        held: View,
        position: u32,
        fallback: Span,
    ) Span {
        assert(held.kind() == .match_class);
        assert(position < checker.tokens.len);

        var children = held.children();

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;
            if (child.token_start() > position) return child.span();
        }

        return fallback;
    }

    fn headers(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        switch (kind) {
            .call, .class_def => {
                checker.keywords_constant(node);
                checker.keywords_repeated(node);
            },
            .import => checker.lazy_import(node),
            .import_from => {
                checker.import_star(node);
                checker.lazy_import(node);
            },
            .type_params => checker.type_parameters(node),
            else => {},
        }
    }

    fn keywords_constant(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .call or kind == .class_def);

        if (checker.version != .py38) return;

        var keywords = checker.view(node).children_of(.keyword);

        for (0..checker.tree.count()) |_| {
            const keyword = keywords.next() orelse break;
            const position = keyword.token_first(.identifier) orelse continue;
            const token = keyword.token_at(position);

            if (identifier.is_constant(token.text(checker.source))) {
                checker.report(.keyword_constant, token.span());
            }
        }
    }

    fn keywords_repeated(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .call or kind == .class_def);

        if (kind == .call) {
            if (checker.version.at_least(.py39)) {
                if (checker.annotation_uncompiled(node)) return;
            }
        }

        const keyword_count = checker.view(node).children_of(.keyword).count();
        if (keyword_count <= 1) return;

        if (keyword_count <= name_set_small_max) {
            checker.keywords_repeated_small(node);

            return;
        }

        const table_length = name_table_length(.{
            .capacity = checker.scratch.capacity(),
            .item_count = keyword_count,
        }) orelse {
            checker.keywords_repeated_linear(node);

            return;
        };

        checker.scratch.clear();

        const no_class: ?[]const u8 = null;

        var set: NameSet = .init(
            checker.scratch.buffer[0..table_length],
            checker.source,
            no_class,
            false,
        );
        var keywords = checker.view(node).children_of(.keyword);

        for (0..checker.tree.count()) |_| {
            const keyword = keywords.next() orelse break;
            const position = keyword.token_first(.identifier) orelse continue;
            const name = keyword.token_at(position).span();

            if (set.insert(name)) {
                checker.keyword_repeated(node, keyword);
            }
        }

        assert(checker.scratch.empty());
    }

    fn keywords_repeated_small(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        var held_names: [name_set_small_max]Span = undefined;
        var count: u32 = 0;
        var keywords = checker.view(node).children_of(.keyword);

        for (0..name_set_small_max + 1) |_| {
            const keyword = keywords.next() orelse break;
            const position = keyword.token_first(.identifier) orelse continue;
            const name = keyword.token_at(position).span();

            if (span_slice_seen(&.{
                .class_name = null,
                .items = held_names[0..count],
                .mangle = false,
                .name = name,
                .source = checker.source,
            })) {
                checker.keyword_repeated(node, keyword);

                continue;
            }

            assert(count < name_set_small_max);

            held_names[count] = name;
            count += 1;
        }
    }

    fn keywords_repeated_linear(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        var keywords = checker.view(node).children_of(.keyword);

        for (0..checker.tree.count()) |_| {
            const keyword = keywords.next() orelse break;
            const position = keyword.token_first(.identifier) orelse continue;
            const name = keyword.token_at(position).text(checker.source);

            if (checker.keyword_before(.{ .limit = keyword.index(), .node = node }, name)) {
                checker.keyword_repeated(node, keyword);
            }
        }
    }

    fn keyword_repeated(checker: *Checker, node: u32, keyword: View) void {
        assert(node < checker.tree.count());
        assert(keyword.kind() == .keyword);

        const span = checker.keyword_repeated_span(node, keyword);

        checker.report_from(.keyword_repeated, span, keyword.index());
    }

    fn keyword_repeated_span(checker: *const Checker, node: u32, keyword: View) Span {
        assert(node < checker.tree.count());
        assert(keyword.kind() == .keyword);

        const span = keyword.span();
        if (checker.version != .py39) return span;

        const call_offset = checker.span_of(node).offset;
        const call_line = recovery.line_start_of(checker.source, call_offset);
        const kw_line = recovery.line_start_of(checker.source, span.offset);
        if (call_line == kw_line) return span;

        const call_end = recovery.line_end_of(checker.source, call_line);
        const column = span.offset - kw_line;
        const mapped = @min(call_line + column, call_end);

        return .{ .offset = mapped, .length = 0 };
    }

    fn keyword_before(checker: *const Checker, query: NodeLimit, name: []const u8) bool {
        assert(query.limit > query.node);
        assert(name.len > 0);

        var keywords = checker.view(query.node).children_of(.keyword);

        for (0..checker.tree.count()) |_| {
            const keyword = keywords.next() orelse break;
            if (keyword.index() >= query.limit) break;

            const position = keyword.token_first(.identifier) orelse continue;
            const text = keyword.token_at(position).text(checker.source);

            if (identifier.equal(text, name)) return true;
        }

        return false;
    }

    fn import_star(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .import_from);

        if (checker.is_lazy_import(node)) return;

        var aliases = checker.view(node).children_of(.alias);

        for (0..checker.tree.count()) |_| {
            const alias = aliases.next() orelse break;
            const star = alias.token_first(.star) orelse continue;
            const scope = checker.scope_of(node);
            if (scope.kind == .module) return;

            const span = if (checker.version.at_least(.py310))
                alias.token_at(star).span()
            else
                checker.statement_head_span(scope.node);

            return checker.report(.import_star_not_module, span);
        }
    }

    fn is_lazy_import(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .import or kind == .import_from);

        const held = checker.view(node);
        var positions = held.positions();
        const first = positions.next() orelse return false;

        return held.token_kind(first) == .identifier;
    }

    fn lazy_import(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        const kind = checker.kind_of(node);

        assert(kind == .import or kind == .import_from);

        if (!checker.is_lazy_import(node)) return;
        if (!checker.version.at_least(.py315)) return;

        const span = checker.span_of(node);

        if (kind == .import_from) {
            if (checker.is_future_import(node)) {
                const held = checker.view(node);
                if (checker.tree_has_any_diag_in(span)) return;
                if (held.child_first() == null) return;
                if (held.token_end() > held.token_start()) {
                    if (checker.raw[held.token_end() - 1] == .comma) return;
                }

                return checker.report(.lazy_future_import, span);
            }

            var aliases = checker.view(node).children_of(.alias);

            for (0..checker.tree.count()) |_| {
                const alias = aliases.next() orelse break;
                if (alias.token_first(.star) != null) {
                    return checker.report(.lazy_import_star, span);
                }
            }
        }

        var child = node;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return;

            switch (checker.kind_of(parent)) {
                .@"try", .try_star => return checker.report(.lazy_import_in_try, span),
                .async_function_def, .function_def => {
                    return checker.report(.lazy_import_in_function, span);
                },
                .class_def => return checker.report(.lazy_import_in_class, span),
                else => {},
            }

            child = parent;
        }
    }

    fn future_features(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .import_from);

        var aliases = checker.view(node).children_of(.alias);

        for (0..checker.tree.count()) |_| {
            const alias = aliases.next() orelse break;
            const position = alias.token_first(.identifier);
            const name = if (position) |held| alias.token_at(held).text(checker.source) else "*";

            if (identifier.equal(name, "annotations")) checker.future_annotations = true;
            if (future_feature_known(name)) continue;

            const reported: CheckKind = if (identifier.equal(name, "braces"))
                .future_braces
            else
                .future_feature_undefined;
            const span = if (checker.version.at_least(.py312))
                alias.span()
            else
                checker.span_of(node);

            checker.report(reported, span);
        }
    }

    fn type_parameters(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .type_params);

        const held = checker.view(node);
        const class_name = checker.mangler_of(node);
        const count = held.children().count();
        if (count == 0) return checker.type_parameters_empty(node, held);

        checker.scratch.clear();

        var listed = held.children();
        var defaulted = false;
        var set: ?NameSet = null;

        if (count > name_set_small_max) {
            if (checker.table_slots(.{ .count = count, .free = 0 })) |slots| {
                set = .init(slots, checker.source, class_name, true);
            }
        }

        for (0..checker.tree.count()) |_| {
            const parameter = listed.next() orelse break;
            const position = parameter.token_first(.identifier) orelse continue;
            const name = parameter.token_at(position).text(checker.source);

            const is_repeated = if (set) |*names|
                names.insert(parameter.token_at(position).span())
            else
                checker.type_parameter_before(
                    .{ .limit = parameter.index(), .node = node },
                    name,
                    class_name,
                );

            if (is_repeated) {
                checker.report(.type_parameter_duplicate, parameter.span());
            }

            if (identifier.equal(name, "__classdict__")) {
                checker.report(.type_parameter_reserved, parameter.span());
            }

            checker.type_parameter_bounded(parameter);

            if (parameter.token_first(.equal) == null) {
                if (defaulted) checker.report(.type_parameter_order, parameter.span());
            } else {
                defaulted = true;
            }
        }
    }

    fn type_parameters_empty(checker: *Checker, node: u32, held: View) void {
        assert(checker.kind_of(node) == .type_params);
        assert(held.index() == node);

        if (!checker.version.at_least(.py312)) return;

        if (checker.version == .py312) {
            if (checker.tree.parent_of(node)) |parent| {
                const parent_kind = checker.kind_of(parent);
                const is_function = parent_kind == .function_def or
                    parent_kind == .async_function_def;

                if (is_function) {
                    if (held.token_first(.bracket_open)) |open| {
                        checker.report(.type_parameters_empty, held.token_at(open).span());

                        return;
                    }
                }
            }
        }

        const close = checker.type_parameters_close(held) orelse return;

        checker.report(.type_parameters_empty, held.token_at(close).span());
    }

    fn type_parameters_close(checker: *const Checker, held: View) ?u32 {
        assert(held.kind() == .type_params);

        var positions = held.positions();
        var close: ?u32 = null;
        var count: u32 = 0;

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            const kind = held.token_kind(position);
            if (kind == .comment) continue;

            count += 1;

            if (kind == .bracket_close) close = position;
        }

        if (count != 2) return null;

        return close;
    }

    fn type_parameter_before(
        checker: *const Checker,
        query: NodeLimit,
        name: []const u8,
        class_name: ?[]const u8,
    ) bool {
        assert(query.limit > query.node);
        assert(name.len > 0);
        if (class_name) |held| assert(held.len > 0);

        var listed = checker.view(query.node).children();

        for (0..checker.tree.count()) |_| {
            const parameter = listed.next() orelse break;
            if (parameter.index() >= query.limit) break;

            const position = parameter.token_first(.identifier) orelse continue;
            const text = parameter.token_at(position).text(checker.source);

            if (mangled_equal(&.{
                .class_name = class_name,
                .left = text,
                .mangle_left = true,
                .mangle_right = true,
                .right = name,
            })) {
                return true;
            }
        }

        return false;
    }

    fn type_parameter_bounded(checker: *Checker, parameter: View) void {
        assert(parameter.index() < checker.tree.count());

        const kind = parameter.kind();
        if (kind == .type_var) return;

        const colon = parameter.token_first(.colon) orelse return;
        const bound = parameter.child_first() orelse return;
        const constraints = bound.kind() == .tuple;

        const reported: TypeParameterBound = switch (kind) {
            .param_spec => if (constraints)
                .parameter_specification_constraints
            else
                .parameter_specification_bound,
            .type_var_tuple => if (constraints)
                .type_variable_tuple_constraints
            else
                .type_variable_tuple_bound,
            else => unreachable,
        };

        checker.report(.{ .type_parameter_bound = reported }, parameter.token_at(colon).span());
    }

    fn placements(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        switch (kind) {
            .comprehension => checker.comprehension_asynchronous(node),
            .starred => checker.starred_position(node),
            else => {},
        }
    }

    fn starred_position(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .starred);

        const parent = checker.tree.parent_of(node) orelse return;

        const misplaced = if (checker.version == .py38)
            !checker.starred_allowed_38(.{ .node = node, .parent = parent })
        else switch (checker.kind_of(parent)) {
            .expr, .formatted_value, .@"return", .yield => true,
            .constant => checker.parent_is(parent, .formatted_value),
            .ann_assign => checker.child_index(.{ .node = parent, .ordinal = 2 }) == node,
            .assign => checker.is_child_last(node),
            .async_for, .aug_assign, .@"for" => checker.child_index(.{
                .node = parent,
                .ordinal = 1,
            }) == node,
            else => false,
        };
        const subscript = !misplaced and checker.starred_annotation_subscript(node);

        if (!misplaced) {
            if (!subscript) return;
        }

        if (!subscript) {
            if (!checker.starred_operand_held(node)) return;
        }

        switch (checker.version) {
            .py39, .py310, .py311 => {},
            else => if (checker.annotation_uncompiled(node)) return,
        }

        checker.report(.starred_misplaced, checker.span_of(node));
    }

    fn starred_allowed_38(
        checker: *const Checker,
        options: struct { node: u32, parent: u32 },
    ) bool {
        assert(options.parent < options.node);
        assert(checker.kind_of(options.node) == .starred);

        return switch (checker.kind_of(options.parent)) {
            .class_def, .delete, .error_node, .list, .set, .tuple => true,
            .dict => checker.tree.diagnostic_slice().len > 0,
            .call => checker.child_index(.{ .node = options.parent, .ordinal = 0 }) != options.node,
            .assign => !checker.is_child_last(options.node),
            .ann_assign, .async_for, .aug_assign, .comprehension, .@"for" => {
                return checker.child_index(.{
                    .node = options.parent,
                    .ordinal = 0,
                }) == options.node;
            },
            .with_item => checker.child_index(.{
                .node = options.parent,
                .ordinal = 1,
            }) == options.node,
            .generator_exp, .list_comp, .set_comp => checker.child_index(.{
                .node = options.parent,
                .ordinal = 0,
            }) == options.node,
            .subscript => checker.child_index(.{
                .node = options.parent,
                .ordinal = 1,
            }) == options.node and
                !checker.preceded_by_paren(.{ .node = options.node, .parent = options.parent }),
            .arg => !checker.preceded_by_paren(.{ .node = options.node, .parent = options.parent }),
            else => false,
        };
    }

    fn preceded_by_paren(checker: *const Checker, options: struct { node: u32, parent: u32 }) bool {
        assert(options.parent < options.node);
        assert(options.node < checker.tree.count());

        const outer = checker.view(options.parent);
        const start = outer.token_start();
        var position = checker.view(options.node).token_start();

        while (position > start) {
            position -= 1;

            const kind = checker.raw[position];
            if (kind == .comment) continue;
            return kind == .paren_open;
        }

        return false;
    }

    fn parent_is(checker: *const Checker, node: u32, kind: Kind) bool {
        assert(node < checker.tree.count());
        assert(kind.is_node());

        const parent = checker.tree.parent_of(node) orelse return false;
        return checker.kind_of(parent) == kind;
    }

    fn debug_uncompiled(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        if (!checker.version.at_least(.py39)) return false;
        if (checker.version.at_least(.py314)) return false;
        return checker.annotation_uncompiled(node);
    }

    fn annotation_uncompiled(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        var child = node;

        for (0..checker.tree.count()) |_| {
            if (child == checker.walked) {
                if (checker.annotation_root == none) return false;

                return checker.annotation_root_uncompiled;
            }

            if (checker.annotation_edge_uncompiled(child)) |uncompiled| return uncompiled;

            child = checker.tree.parent_of(child) orelse return false;
        }

        return false;
    }

    fn ann_assign_annotation_uncompiled(checker: *const Checker, parent: u32) bool {
        assert(checker.kind_of(parent) == .ann_assign);
        assert(checker.depth >= 1);

        if (checker.scope_of(parent).kind == .function) return true;

        if (checker.future_annotations) {
            if (checker.version.at_least(.py310)) return true;

            const target_node = checker.tree.child_first_of(parent) orelse return false;

            return checker.kind_of(target_node) == .name_node;
        }

        if (checker.version.at_least(.py314)) {
            const target_node = checker.tree.child_first_of(parent) orelse return false;

            return checker.kind_of(target_node) != .name_node;
        }

        return false;
    }

    fn starred_annotation_subscript(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .starred);

        if (!checker.version.at_least(.py39)) return false;

        var child = node;
        var parent = checker.tree.parent_of(child) orelse return false;

        for (0..checker.tree.count()) |_| {
            switch (checker.kind_of(parent)) {
                .parenthesized, .tuple => {},
                else => break,
            }

            child = parent;
            parent = checker.tree.parent_of(child) orelse return false;
        }

        if (checker.kind_of(parent) != .subscript) return false;
        if (checker.child_index(.{ .node = parent, .ordinal = 1 }) != child) return false;

        var target_node = parent;

        for (0..checker.tree.count()) |_| {
            const outer = checker.tree.parent_of(target_node) orelse return false;

            if (checker.kind_of(outer) == .parenthesized) {
                target_node = outer;

                continue;
            }

            if (checker.kind_of(outer) != .ann_assign) return false;
            if (checker.child_index(.{ .node = outer, .ordinal = 0 }) != target_node) return false;

            return checker.child_index(.{ .node = outer, .ordinal = 2 }) == none;
        }

        return false;
    }

    fn starred_operand_held(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .starred);

        const operand = checker.view(node).child_first() orelse return false;

        return switch (operand.kind()) {
            .bool_op, .compare, .if_exp, .lambda, .named_expr, .yield, .yield_from => false,
            .unary_op => operand.token_first(.not_keyword) == null,
            else => true,
        };
    }

    fn comprehension_asynchronous(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .comprehension);

        const held = checker.view(node);
        if (held.token_first(.async_keyword) == null) return;

        if (!checker.version.at_least(.py314)) {
            if (checker.annotation_uncompiled(node)) return;
        }

        const parent = checker.tree.parent_of(node) orelse return;

        if (!opens_comprehension(checker.kind_of(parent))) {
            assert(checker.tree.diagnostic_slice().len > 0);

            return;
        }

        const scope: Scope = .{ .kind = .comprehension, .node = parent, .origin = node };
        const result = checker.comprehension_home(scope) orelse return;
        if (checker.is_comprehension_allowed(result.home)) return;

        checker.report_from(
            .async_comprehension_outside_async,
            checker.async_comprehension_span(result.comprehension),
            result.comprehension,
        );
    }

    fn class_annotation_scope(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        if (checker.version != .py312) return;

        const reported: CheckKind = if (kind == .lambda)
            .lambda_in_class_annotation_scope
        else if (opens_comprehension(kind))
            .comprehension_in_class_annotation_scope
        else
            return;

        const scope = checker.scope_of(node);

        switch (scope.kind) {
            .generic, .type_alias, .type_variable => {},
            else => return,
        }

        if (checker.scope_of(scope.node).kind != .class) return;

        checker.report(reported, checker.span_of(node));
    }

    fn comprehension_closures(checker: *Checker) void {
        assert(checker.depth == 1);
        assert(checker.semantic.scope_count() > 0);

        for (checker.semantic.reference_slice()) |*reference| {
            const flags = reference.extension.flags;

            if (flags.cell_missing) {
                assert(checker.version == .py312 or checker.version == .py313);

                checker.report(.class_cell_in_comprehension, reference.name);
            }

            if (flags.free_missing) {
                assert(checker.version.at_least(.py312));

                checker.report(.free_variable_in_comprehension, reference.name);
            }
        }
    }

    fn annotation_scope_lookups(checker: *Checker) void {
        const semantic = checker.semantic;
        const kind: CheckKind = .class_lookup_in_annotation_scope;
        var is_searched = false;
        var reported: u32 = none;

        assert(checker.depth == 1);
        assert(semantic.scope_count() > 0);

        for (semantic.scope_slice(), 0..) |*scope, index| {
            if (scope.extension.class_lookup == .found) continue;

            is_searched = true;

            if (checker.is_generic_class(@intCast(index))) {
                checker.report(kind, checker.span_of(scope.node));
            }
        }

        if (!is_searched) return;

        for (semantic.reference_slice()) |*reference| {
            if (reference.scope == reported) continue;
            if (!checker.is_lookup_lost(reference)) continue;

            checker.report(kind, reference.name);
            reported = reference.scope;
        }
    }

    fn is_generic_class(checker: *const Checker, index: u32) bool {
        assert(index < checker.semantic.scope_count());

        const scope = checker.semantic.scope_at(index);

        assert(scope.extension.class_lookup != .found);
        assert(checker.version == .py312 or checker.version == .py313);

        if (scope.kind != .type) return false;
        return checker.kind_of(checker.tree.parent_of(scope.node).?) == .class_def;
    }

    fn is_lookup_lost(checker: *const Checker, reference: *const Reference) bool {
        const semantic = checker.semantic;
        const scope = semantic.scope_at(reference.scope);

        assert(reference.name.end() <= checker.source.len);

        if (scope.extension.class_lookup == .found) return false;
        if (reference.extension.flags.forward) return false;
        if (checker.debug_folded(reference)) return false;

        const is_nested = if (scope.kind == .type)
            reference.extension.flags.class_first
        else
            semantic.scope_at(scope.parent).kind == .type;

        if (!is_nested) {
            if (scope.extension.class_lookup == .hidden) return false;
            if (checker.is_generic_class(reference.scope)) return false;
            if (checker.binding_beside(reference)) |held| return checker.is_captured(held);
        }

        const class = enclosing_class_of(semantic, reference.scope).?;

        const query: NameQuery = .{
            .name = spelling_of(semantic, checker.source, reference),
            .source = checker.source,
        };

        return declared_in(semantic, &query, class) != .global;
    }

    fn binding_beside(checker: *const Checker, reference: *const Reference) ?u32 {
        assert(checker.semantic.scope_at(reference.scope).extension.class_lookup != .found);

        const index = switch (reference.resolution) {
            .bound => |held| held,
            .builtin, .external, .maybe, .unresolved => return null,
        };

        assert(index < checker.semantic.count());

        if (checker.semantic.at(index).scope != reference.scope) return null;

        return index;
    }

    fn is_captured(checker: *const Checker, index: u32) bool {
        assert(index < checker.semantic.count());

        const binding = checker.semantic.at(index);
        if (binding.kind != .type_parameter) return false;

        var references = checker.semantic.references_of(index);

        assert(binding.reference_count > 0);

        for (0..binding.reference_count) |_| {
            const held = references.next().?;
            if (held.extension.flags.forward) continue;
            if (held.scope != binding.scope) return true;
        }

        return false;
    }

    fn integers(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);

        if (kind != .constant) return;

        const held = checker.view(node);
        const position = held.token_start();
        if (position >= held.token_end()) return;
        if (held.token_kind(position) != .number_integer) return;

        const token = held.token_at(position);
        const integer = integer_of(token.text(checker.source)) orelse return;
        if (!integer_exceeds(&integer)) return;

        const span: Span = if (checker.version == .py39)
            .{ .offset = recovery.line_start_of(checker.source, token.offset), .length = 0 }
        else
            token.span();

        checker.report(.integer_digits_exceeded, span);
    }

    fn gate(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        switch (kind) {
            .match => checker.unsupported(.match_statement, checker.match_unsupported_span(node)),
            .type_alias => {
                checker.unsupported(.type_alias_statement, checker.token_after_first(node));
            },
            .type_params => {
                const held = checker.view(node);
                const span = if (held.token_first(.bracket_open)) |open|
                    held.token_at(open).span()
                else
                    checker.span_of(node);

                checker.unsupported(.type_parameters, span);
            },
            .except_handler => {
                checker.gate_handler(node);
                checker.gate_except_tuple(node);
            },
            .param_spec, .type_var, .type_var_tuple => checker.gate_type_parameter(node),
            .async_with, .with => checker.gate_with(node),
            .constant, .joined_str => checker.gate_string(node),
            .decorator => checker.gate_decorator(node),
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                if (checker.version == .py38) checker.gate_comprehension(node);
            },
            .formatted_value => checker.gate_formatted_value(node),
            .import, .import_from => checker.gate_import(node),
            .starred => checker.gate_starred(node),
            .unary_op => checker.gate_unary_op(node),
            else => {},
        }
    }

    fn gate_unary_op(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .unary_op);

        const held = checker.view(node);
        const start = held.token_start();
        if (start >= held.token_end()) return;
        if (held.token_kind(start) != .plus) return;

        const parent = checker.tree.parent_of(node) orelse return;
        const holder = if (checker.kind_of(parent) == .bin_op)
            checker.tree.parent_of(parent) orelse return
        else
            parent;

        switch (checker.kind_of(holder)) {
            .match_mapping, .match_value => {},
            else => return,
        }

        checker.unsupported(.pattern_unary_plus, held.token_at(start).span());
    }

    fn gate_import(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());

        if (!checker.is_lazy_import(node)) return;

        checker.unsupported(.lazy_import, checker.token_after_first(node));
    }

    fn token_after_first(checker: *const Checker, node: u32) Span {
        assert(node < checker.tree.count());

        const held = checker.view(node);
        var position = held.token_start() + 1;
        const limit = held.token_end();

        while (position < limit) : (position += 1) {
            if (checker.raw[position] == .comment) continue;
            return checker.tokens[position].span();
        }

        return held.span();
    }

    fn skip_comments(checker: *const Checker, range: TokenRange) u32 {
        assert(range.start <= range.limit);
        assert(range.limit <= checker.raw.len);

        var position = range.start;

        while (position < range.limit) : (position += 1) {
            if (checker.raw[position] != .comment) break;
        }

        assert(position <= range.limit);

        return position;
    }

    fn match_unsupported_span(checker: *const Checker, node: u32) Span {
        assert(checker.kind_of(node) == .match);
        assert(node < checker.tree.count());

        const held = checker.view(node);
        const limit = held.token_end();
        var position = checker.skip_comments(.{
            .limit = limit,
            .start = held.token_start() + 1,
        });

        if (position >= limit) return held.span();

        const first = checker.raw[position];
        const grouped = first == .paren_open or first == .bracket_open;
        if (!grouped) return checker.tokens[position].span();

        var depth: u32 = 0;

        while (position < limit) : (position += 1) {
            switch (checker.raw[position]) {
                .brace_open, .bracket_open, .paren_open => depth += 1,
                .brace_close, .bracket_close, .paren_close => depth -|= 1,
                .colon => if (depth == 0) return checker.tokens[position].span(),
                .newline => break,
                else => {},
            }
        }

        return held.span();
    }

    fn gate_comprehension(checker: *Checker, node: u32) void {
        assert(node < checker.tree.count());
        assert(opens_comprehension(checker.kind_of(node)));

        if (checker.version.at_least(.py39)) {
            if (checker.has_target_error_in(checker.span_of(node))) return;
        }

        const held = checker.view(node);
        if (checker.tree_has_any_diag_in(held.span())) return;

        if (held.kind() == .dict_comp) {
            const child_first = held.child_first() orelse return;
            const child_second = child_first.sibling_next() orelse return;
            if (child_second.kind() != .comprehension) return;

            var position = held.token_start() + 1;

            while (position < held.token_end()) : (position += 1) {
                if (held.token_kind(position) == .comment) continue;

                if (held.token_kind(position) == .star_star) {
                    const span = if (checker.version == .py38)
                        held.span()
                    else
                        held.token_at(position).span();

                    checker.unsupported(.comprehension_unpacking, span);
                }

                return;
            }

            return;
        }

        const first = held.child_first() orelse return;
        if (first.kind() != .starred) return;

        const call_generator_38 = blk: {
            if (checker.version != .py38) break :blk false;
            if (held.kind() != .generator_exp) break :blk false;

            const parent_index = checker.tree.parent_of(node) orelse break :blk false;
            const parent = checker.view(parent_index);
            if (parent.kind() != .call) break :blk false;

            break :blk parent.token_first(.paren_open) == null;
        };

        const span = if (call_generator_38) blk: {
            var comps = held.children_of(.comprehension);
            if (comps.next()) |comp| break :blk comp.span();
            break :blk first.span();
        } else first.span();

        checker.unsupported(.comprehension_unpacking, span);
    }

    fn gate_decorator(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .decorator);
        assert(node < checker.tree.count());

        const expression = checker.view(node).child_first() orelse return;
        const target_expression = if (expression.kind() == .call)
            expression.child_first() orelse return
        else
            expression;

        if (checker.is_dotted_name(target_expression)) return;

        checker.unsupported(
            .relaxed_decorator,
            checker.decorator_unsupported_span(node, expression),
        );
    }

    fn decorator_unsupported_span(checker: *const Checker, node: u32, expression: View) Span {
        assert(checker.kind_of(node) == .decorator);
        assert(expression.index() > node);

        const held = checker.view(node);
        const limit = held.token_end();
        var position = checker.skip_comments(.{
            .limit = limit,
            .start = held.token_start() + 1,
        });

        if (position >= limit) return expression.span();
        if (checker.raw[position] != .identifier) return checker.tokens[position].span();

        position = checker.skip_dotted_tokens(.{ .limit = limit, .start = position + 1 });
        position = checker.skip_comments(.{ .limit = limit, .start = position });

        if (position < limit) {
            if (checker.raw[position] == .paren_open) {
                position = checker.skip_bracket_tokens(.{ .limit = limit, .start = position });
            }
        }

        position = checker.skip_comments(.{ .limit = limit, .start = position });

        if (position < limit) {
            if (checker.raw[position] != .newline) return checker.tokens[position].span();
        }

        return expression.span();
    }

    fn skip_dotted_tokens(checker: *const Checker, range: TokenRange) u32 {
        assert(range.start <= range.limit);
        assert(range.limit <= checker.raw.len);

        var position = range.start;

        while (position < range.limit) {
            position = checker.skip_comments(.{ .limit = range.limit, .start = position });

            if (position >= range.limit) break;
            if (checker.raw[position] != .dot) break;

            const next = checker.skip_comments(.{ .limit = range.limit, .start = position + 1 });

            if (next >= range.limit) break;
            if (checker.raw[next] != .identifier) break;

            position = next + 1;
        }

        assert(position <= range.limit);

        return position;
    }

    fn skip_bracket_tokens(checker: *const Checker, range: TokenRange) u32 {
        assert(range.start < range.limit);
        assert(range.limit <= checker.raw.len);

        var position = range.start;
        var depth: u32 = 0;

        while (position < range.limit) : (position += 1) {
            switch (checker.raw[position]) {
                .brace_open, .bracket_open, .paren_open => depth += 1,
                .brace_close, .bracket_close, .paren_close => {
                    depth -|= 1;

                    if (depth == 0) {
                        const next = position + 1;

                        assert(next <= range.limit);

                        return next;
                    }
                },
                else => {},
            }
        }

        assert(position <= range.limit);

        return position;
    }

    fn is_dotted_name(checker: *const Checker, held: View) bool {
        assert(held.index() < checker.tree.count());

        var current = held;

        for (0..checker.tree.count()) |_| {
            assert(current.index() >= held.index());

            switch (current.kind()) {
                .name_node => return true,
                .attribute => current = current.child_first() orelse return false,
                else => return false,
            }
        }

        return false;
    }

    fn gate_starred(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .starred);
        assert(node < checker.tree.count());

        const parent = checker.tree.parent_of(node) orelse return;
        const parent_kind = checker.kind_of(parent);

        if (parent_kind == .arg) {
            if (checker.version == .py38) {
                if (checker.preceded_by_paren(.{ .node = node, .parent = parent })) return;
            }

            checker.unsupported(.starred_annotation, checker.span_of(node));

            return;
        }

        if (parent_kind == .subscript) {
            if (checker.child_index(.{ .node = parent, .ordinal = 1 }) == node) {
                if (checker.tree.sibling_next_of(node)) |sibling_next| {
                    if (checker.kind_of(sibling_next) == .comprehension) return;
                }

                const parenthesized_38 = checker.version == .py38 and
                    checker.preceded_by_paren(.{ .node = node, .parent = parent });
                if (parenthesized_38) return;

                const span = checker.starred_subscript_span(.{
                    .node = node,
                    .subscript = parent,
                });

                checker.unsupported(.starred_subscript, span);
            }

            return;
        }

        if (parent_kind != .tuple) return;

        const grand = checker.tree.parent_of(parent) orelse return;
        const grand_kind = checker.kind_of(grand);
        if (checker.child_index(.{ .node = grand, .ordinal = 1 }) != parent) return;
        if (checker.view(parent).token_first(.paren_open) != null) return;

        const feature: Feature = switch (grand_kind) {
            .subscript => .starred_subscript,
            .async_for, .aug_assign, .@"for" => .starred_unpacking,
            else => return,
        };

        const span = if (feature == .starred_subscript)
            checker.starred_subscript_span(.{ .node = node, .subscript = grand })
        else
            checker.span_of(node);

        checker.unsupported(feature, span);
    }

    fn starred_subscript_span(checker: *const Checker, query: SubscriptNode) Span {
        assert(checker.kind_of(query.subscript) == .subscript);
        assert(query.node < checker.tree.count());

        if (checker.version == .py39) {
            const parent = checker.tree.parent_of(query.node) orelse query.subscript;
            const item_first = parent == query.subscript or
                checker.child_index(.{ .node = parent, .ordinal = 0 }) == query.node;

            if (item_first) {
                const held = checker.view(query.subscript);
                var position = checker.view(query.node).token_end();

                while (position < held.token_end()) : (position += 1) {
                    if (checker.raw[position] == .comment) continue;
                    return .{ .offset = checker.tokens[position].offset, .length = 0 };
                }
            }

            return checker.span_of(query.node);
        }

        if (checker.version == .py310) {
            if (checker.subscript_is_return_annotation(query.subscript)) {
                const held = checker.view(query.subscript);
                const open = held.token_first(.bracket_open) orelse
                    return checker.span_of(query.node);

                return held.token_at(open).span();
            }

            if (check_support.starred_subscript_310_span(
                checker.tree,
                checker.tokens,
                checker.raw,
                .{ .node = query.node, .subscript = query.subscript },
            )) |span| {
                return span;
            }
        }

        return checker.span_of(query.node);
    }

    fn subscript_is_return_annotation(checker: *const Checker, subscript: u32) bool {
        assert(checker.kind_of(subscript) == .subscript);

        const parent = checker.tree.parent_of(subscript) orelse return false;
        const kind = checker.kind_of(parent);
        const is_function = kind == .function_def or kind == .async_function_def;
        if (!is_function) return false;

        return checker.view(parent).token_first(.arrow) != null;
    }

    fn gate_formatted_value(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .formatted_value);

        if (checker.version.at_least(.py312)) {
            checker.f_string_generator(node);
            checker.f_string_debug_nested(node);

            return;
        }

        checker.f_string_pre312(node);
    }

    fn f_string_debug_nested(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .formatted_value);
        assert(checker.version.at_least(.py312));

        const first = checker.view(node).child_first() orelse return;
        if (first.kind() != .constant) return;
        if (first.token_first(.equal) == null) return;

        var depth: u32 = 0;
        var field = node;
        var outer: u32 = none;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(field) orelse return;
            if (checker.kind_of(parent) != .joined_str) return;

            if (checker.is_format_specification(parent)) {
                if (checker.tree.parent_of(parent)) |holder| {
                    if (checker.kind_of(holder) == .formatted_value) {
                        depth += 1;
                        field = holder;

                        continue;
                    }
                }
            }

            outer = parent;

            break;
        }

        if (outer == none) return;
        if (depth < 2) return;

        if (!checker.version.at_least(.py314)) {
            if (checker.f_string_is_template(.{ .field = field, .joined = outer })) return;
        }

        checker.report(.f_string_debug_nested, checker.span_of(node));
    }

    fn f_string_is_template(checker: *const Checker, query: JoinedField) bool {
        assert(checker.kind_of(query.joined) == .joined_str);
        assert(checker.kind_of(query.field) == .formatted_value);

        const position = checker.f_string_start_scan(query) orelse return false;
        const text = checker.tokens[position].text(checker.source);
        if (text.len == 0) return false;

        return literal.prefix_of(text).template;
    }

    fn f_string_generator(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .formatted_value);
        assert(checker.version.at_least(.py312));

        const first = checker.view(node).child_first() orelse return;

        const candidate = if (first.kind() == .constant)
            first.child_first() orelse return
        else
            first;

        if (candidate.kind() != .generator_exp) return;
        if (candidate.token_first(.paren_open) != null) return;

        checker.report(.f_string_unparenthesized_generator, candidate.span());
    }

    fn f_string_pre312(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .formatted_value);
        assert(!checker.version.at_least(.py312));

        var depth: u32 = 0;
        var field = node;
        var outer: u32 = none;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(field) orelse return;
            if (checker.kind_of(parent) != .joined_str) return;

            if (checker.is_format_specification(parent)) {
                if (checker.tree.parent_of(parent)) |holder| {
                    if (checker.kind_of(holder) == .formatted_value) {
                        depth += 1;
                        field = holder;

                        continue;
                    }
                }
            }

            outer = parent;

            break;
        }

        if (outer == none) return;
        if (checker.tree.diagnostic_slice().len > 0) {
            if (checker.version != .py39) return;
            if (checker.diagnostic_before(checker.span_of(outer).end())) return;
        }

        if (depth >= 2) {
            checker.unsupported(.f_string_syntax, checker.pre312_fstring_span(outer));

            return;
        }

        const delimiter = checker.f_string_delimiter(.{ .field = field, .joined = outer }) orelse
            return;

        checker.f_string_field_pre312(&.{ .delimiter = delimiter, .node = node, .outer = outer });
    }

    fn pre312_fstring_span(checker: *const Checker, outer: u32) Span {
        assert(checker.kind_of(outer) == .joined_str);
        assert(!checker.version.at_least(.py312));

        const span = checker.span_of(outer);
        if (checker.version == .py38) return .{ .offset = span.offset, .length = 0 };

        const held = checker.view(outer);

        const offset = recovery.fstring_concat_after(
            checker.source,
            checker.tokens,
            checker.raw,
            .{ .outer_from = held.token_start(), .outer_to = held.token_end() },
            checker.version,
        );

        return .{ .offset = offset, .length = 0 };
    }

    fn diagnostic_before(checker: *const Checker, offset: u32) bool {
        assert(offset <= checker.source.len);

        for (checker.tree.diagnostic_slice()) |diag| {
            if (diag.span.offset < offset) return true;
        }

        return false;
    }

    fn f_string_delimiter(checker: *Checker, query: JoinedField) ?[]const u8 {
        assert(checker.kind_of(query.joined) == .joined_str);
        assert(checker.kind_of(query.field) == .formatted_value);

        const position = checker.f_string_start_token(query) orelse return null;

        return checker.delimiter_of_token(position);
    }

    fn f_string_start_token(checker: *Checker, query: JoinedField) ?u32 {
        assert(checker.kind_of(query.joined) == .joined_str);
        assert(checker.kind_of(query.field) == .formatted_value);

        if (checker.f_string_depth > 0) {
            const frame = &checker.f_string_frames[checker.f_string_depth - 1];
            const limit = checker.tree.at(query.field).token_start;
            const cached = frame.node == query.joined and frame.position <= limit;

            if (cached) {
                return checker.f_string_frame_advance(frame, limit);
            }
        }

        return checker.f_string_start_scan(query);
    }

    fn f_string_frame_advance(checker: *const Checker, frame: *FStringFrame, limit: u32) ?u32 {
        assert(frame.position <= limit);
        assert(limit <= checker.raw.len);

        while (frame.position < limit) : (frame.position += 1) {
            if (checker.raw[frame.position] == .f_string_start) {
                frame.delim_token = frame.position;
            }
        }

        return if (frame.delim_token == none) null else frame.delim_token;
    }

    fn f_string_start_scan(checker: *const Checker, query: JoinedField) ?u32 {
        assert(checker.kind_of(query.joined) == .joined_str);
        assert(checker.kind_of(query.field) == .formatted_value);

        const start = checker.tree.at(query.joined).token_start;
        const limit = checker.tree.at(query.field).token_start;

        assert(start <= limit);
        assert(limit <= checker.raw.len);

        var closed: u32 = 0;
        var position = limit;

        for (0..limit - start) |_| {
            position -= 1;

            switch (checker.raw[position]) {
                .f_string_end => closed += 1,
                .f_string_start => {
                    if (closed == 0) {
                        assert(position < limit);

                        return position;
                    }

                    closed -= 1;
                },
                else => {},
            }
        }

        return null;
    }

    fn delimiter_of_token(checker: *const Checker, position: u32) ?[]const u8 {
        assert(position < checker.tokens.len);

        const text = checker.tokens[position].text(checker.source);
        if (text.len == 0) return null;
        if (literal.prefix_of(text).template) return null;

        if (text.len >= 3) {
            const quote = text[text.len - 1];

            if (text[text.len - 2] == quote) {
                if (text[text.len - 3] == quote) return text[text.len - 3 ..];
            }
        }

        return text[text.len - 1 ..];
    }

    fn is_format_specification(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .joined_str);

        const held = checker.view(node);
        return held.token_start() < held.token_end() and
            held.token_kind(held.token_start()) == .colon;
    }

    fn format_specification_start(checker: *const Checker, held: View) ?u32 {
        assert(held.kind() == .formatted_value);

        var children = held.children();

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;
            if (child.kind() != .joined_str) continue;
            if (!checker.is_format_specification(child.index())) continue;

            return checker.tree.at(child.index()).token_start;
        }

        return null;
    }

    fn f_string_field_pre312(checker: *Checker, field: *const Pre312Field) void {
        assert(checker.kind_of(field.node) == .formatted_value);
        assert(field.outer < checker.tree.count());
        assert(field.delimiter.len == 1 or field.delimiter.len == 3);

        const held = checker.view(field.node);
        const open_position = held.token_start();
        const end_position = held.token_end();
        if (open_position >= end_position) return;
        if (held.token_kind(open_position) != .brace_open) return;

        const specification_start = checker.format_specification_start(held);

        if (field.delimiter.len == 1) {
            if (checker.f_string_pre312_newline_at(held, specification_start)) |nl_offset| {
                const span: Span = if (checker.version.at_least(.py310))
                    .{ .offset = checker.span_of(field.outer).offset, .length = 0 }
                else
                    .{ .offset = nl_offset, .length = 0 };

                return checker.unsupported(.f_string_syntax, span);
            }
        }

        var expression_end = if (held.token_kind(end_position - 1) == .brace_close)
            end_position - 1
        else
            end_position;
        if (specification_start) |start| expression_end = @min(expression_end, start);

        if (checker.f_string_bang_position(held)) |bang| {
            expression_end = @min(expression_end, bang);

            if (f_string_conversion_spaced(held, .{ .bang = bang, .end_position = end_position })) {
                const span = checker.pre312_fstring_span(field.outer);

                return checker.unsupported(.f_string_syntax, span);
            }
        }

        for (open_position + 1..expression_end) |position| {
            if (checker.raw[position] == .comment) {
                const span = checker.pre312_fstring_span(field.outer);

                return checker.unsupported(.f_string_syntax, span);
            }
        }

        const expression_start = held.token_at(open_position).span().end();

        const expression_end_byte = if (expression_end < end_position)
            held.token_at(expression_end).span().offset
        else
            held.span().end();

        if (f_string_expression_forbidden(&.{
            .delimiter = field.delimiter,
            .end = expression_end_byte,
            .source = checker.source,
            .start = expression_start,
        })) {
            return checker.unsupported(.f_string_syntax, checker.pre312_fstring_span(field.outer));
        }
    }

    fn f_string_bang_position(checker: *const Checker, held: View) ?u32 {
        assert(held.kind() == .formatted_value);
        assert(held.index() < checker.tree.count());

        var positions = held.positions();

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            if (held.token_kind(position) == .bang) return position;
        }

        return null;
    }

    fn f_string_pre312_newline_at(
        checker: *const Checker,
        held: View,
        specification_start: ?u32,
    ) ?u32 {
        assert(held.kind() == .formatted_value);
        if (specification_start) |start| assert(start < checker.tokens.len);

        const span = held.span();

        assert(span.end() <= checker.source.len);

        const specification_byte = if (specification_start) |start|
            held.token_at(start).span().offset
        else
            span.end();

        const head_end = @min(specification_byte, span.end());

        if (head_end > span.offset) {
            if (std.mem.findAny(u8, checker.source[span.offset..head_end], "\n\r")) |relative| {
                const offset = span.offset + @as(u32, @intCast(relative));

                assert(offset < head_end);

                return offset;
            }
        }

        if (head_end >= span.end()) return null;

        if (f_string_newline_unescaped_at(checker.source[head_end..span.end()])) |relative| {
            const offset = head_end + relative;

            assert(offset < span.end());

            return offset;
        }

        return null;
    }

    fn gate_handler(checker: *Checker, node: u32) void {
        assert(node < none);

        const parent = checker.tree.parent_of(node) orelse return;

        assert(parent < node);
        assert(checker.kind_of(node) == .except_handler);

        if (checker.kind_of(parent) != .try_star) return;

        const held = checker.view(node);
        const position = held.token_first(.star) orelse return;

        checker.unsupported(.except_star, held.token_at(position).span());
    }

    fn gate_type_parameter(checker: *Checker, node: u32) void {
        assert(node < none);

        const held = checker.view(node);
        const position = held.token_first(.equal) orelse return;

        assert(position >= held.token_start());
        assert(position < held.token_end());

        const span = if (checker.version == .py312)
            checker.type_parameter_default_span_312(held, position) orelse
                held.token_at(position).span()
        else
            held.token_at(position).span();

        checker.unsupported(.type_parameter_defaults, span);
    }

    fn type_parameter_default_span_312(
        checker: *const Checker,
        held: View,
        position: u32,
    ) ?Span {
        assert(held.index() < checker.tree.count());
        assert(position < held.token_end());

        const parameters_node = checker.tree.parent_of(held.index()) orelse return null;
        const owner = checker.tree.parent_of(parameters_node) orelse return null;

        switch (checker.kind_of(owner)) {
            .async_function_def, .function_def => {
                const open = checker.view(parameters_node).token_first(.bracket_open) orelse
                    return null;

                return checker.view(parameters_node).token_at(open).span();
            },
            .type_alias => {
                const use_full = check_support.type_alias_default_uses_full_312(
                    held,
                    position,
                    checker.raw,
                );

                return if (use_full) held.span() else null;
            },
            else => return null,
        }
    }

    fn tree_has_any_diag_in(checker: *const Checker, span: Span) bool {
        assert(span.end() <= checker.source.len);
        assert(checker.tree.count() > 0);

        for (checker.tree.diagnostic_slice()) |diag| {
            if (diag.span.offset < span.offset) continue;
            if (diag.span.offset < span.end()) return true;
            if (diag.span.end() <= span.end()) return true;
        }

        return false;
    }

    fn tree_has_diag_found_in(checker: *const Checker, span: Span, found: Kind) bool {
        assert(span.end() <= checker.source.len);
        assert(found.is_token());

        const expected = found.to_u16();

        for (checker.tree.diagnostic_slice()) |diag| {
            if (diag.found != expected) continue;
            if (diag.span.offset < span.offset) continue;
            if (diag.span.end() <= span.end()) return true;
        }

        return false;
    }

    fn has_target_error_in(checker: *const Checker, span: Span) bool {
        assert(span.end() <= checker.source.len);
        assert(checker.errors.count() <= checker.errors.capacity());

        for (checker.errors.const_slice()) |err| {
            if (err.kind != .target_assign_invalid) continue;
            if (err.span.offset < span.offset) continue;
            if (err.span.end() <= span.end()) return true;
        }

        return false;
    }

    fn gate_except_tuple(checker: *Checker, node: u32) void {
        assert(node < none);

        const handler = checker.view(node);
        const held = handler.child_first_of(.tuple) orelse return;
        const span = held.span();

        assert(held.index() > node);
        assert(span.end() <= checker.source.len);

        if (held.token_first(.paren_open) != null) return;

        const single = held.child_at(1) == null;

        const has_colon = check_support.except_tuple_has_colon(
            &.{ .handler = handler, .tuple = held },
            checker.raw,
        );

        const use_comma = !checker.version.at_least(.py310) or single or !has_colon;

        if (use_comma) {
            const comma_position = held.token_first(.comma) orelse {
                checker.unsupported(.unparenthesized_except_tuple, span);

                return;
            };

            checker.unsupported(
                .unparenthesized_except_tuple,
                held.token_at(comma_position).span(),
            );

            return;
        }

        const item_first = held.child_first() orelse {
            checker.unsupported(.unparenthesized_except_tuple, span);

            return;
        };
        const start = item_first.unwrap_parenthesized().span().offset;
        const end = checker.except_as_end(handler) orelse span.end();

        checker.unsupported(
            .unparenthesized_except_tuple,
            .between(
                .{
                    .start = start,
                    .stop = end,
                },
            ),
        );
    }

    fn except_as_end(checker: *const Checker, handler: View) ?u32 {
        assert(handler.kind() == .except_handler);

        const as_position = handler.token_first(.as_keyword) orelse return null;
        var position = as_position + 1;
        const limit = handler.token_end();

        while (position < limit) : (position += 1) {
            if (checker.raw[position] == .comment) continue;
            if (checker.raw[position] == .identifier) return checker.tokens[position].end();
            return null;
        }

        return null;
    }

    fn gate_with(checker: *Checker, node: u32) void {
        assert(node < none);

        const held = checker.view(node);

        assert(held.kind() == .with or held.kind() == .async_with);

        if (held.token_first(.paren_open) == null) return;

        var items = held.children_of(.with_item);

        for (0..checker.tree.count()) |_| {
            const item = items.next() orelse break;
            const position = item.token_first(.as_keyword) orelse continue;

            assert(position >= item.token_start());

            checker.unsupported(.parenthesized_with_items, item.token_at(position).span());

            return;
        }
    }

    fn gate_string(checker: *Checker, node: u32) void {
        assert(node < none);

        const held = checker.view(node);
        const node_start = held.span().offset;
        var positions = held.positions();

        assert(held.kind() == .constant or held.kind() == .joined_str);

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse break;
            const kind = held.token_kind(position);

            switch (kind) {
                .f_string_start, .string_bytes, .string_format, .string_plain => {},
                else => continue,
            }

            const token = held.token_at(position);
            const text = token.text(checker.source);
            if (!literal.prefix_of(text).template) continue;

            const span = checker.template_unsupported_span(
                held,
                .{ .node_start = node_start, .position = position },
                token,
            );

            checker.unsupported(.template_string, span);
        }

        assert(positions.position >= positions.limit);
    }

    fn template_unsupported_span(
        checker: *const Checker,
        held: View,
        query: TemplateSpan,
        token: Token,
    ) Span {
        assert(query.position >= held.token_start());
        assert(query.position < held.token_end());
        assert(token.end() <= checker.source.len);

        const text = token.text(checker.source);
        const prefix_length: u32 = @intCast(std.mem.findAny(u8, text, "'\"") orelse 0);

        if (token.offset > query.node_start) {
            return .{ .offset = token.offset, .length = prefix_length };
        }

        const start = token.offset + prefix_length;
        const kind = checker.raw[query.position];
        if (kind != .f_string_start) return .between(.{ .start = start, .stop = token.end() });

        var depth: u32 = 1;
        var position = query.position + 1;

        while (position < held.token_end()) : (position += 1) {
            switch (checker.raw[position]) {
                .f_string_start => depth += 1,
                .f_string_end => {
                    depth -= 1;

                    if (depth == 0) return .between(.{
                        .start = start,
                        .stop = checker.tokens[position].end(),
                    });
                },
                else => {},
            }
        }

        return .between(.{ .start = start, .stop = held.span().end() });
    }

    fn unsupported(checker: *Checker, feature: Feature, span: Span) void {
        assert(span.end() <= checker.source.len);
        assert(feature.since().at_least(.py39));

        if (checker.version.at_least(feature.since())) return;

        checker.report(.{ .unsupported = feature }, span);
    }

    fn report(checker: *Checker, kind: CheckKind, span: Span) void {
        assert(span.end() <= checker.source.len);
        assert(checker.errors.count() <= checker.errors.capacity());

        const reported: CheckError = .{ .kind = kind, .span = span };

        if (checker.errors.full()) {
            checker.overrun(.errors_full);
            checker.report_full(reported);

            return;
        }

        checker.errors.push(reported);
    }

    fn report_full(checker: *Checker, reported: CheckError) void {
        assert(reported.span.end() <= checker.source.len);
        assert(checker.errors.full());
        assert(checker.errors.count() > 0);

        const last = checker.error_last orelse checker.error_last_find();
        const rank = checker.error_rank(reported);

        checker.error_last = last;

        if (rank >= checker.error_rank(checker.errors.get(last))) return;

        const held = checker.errors.slice();

        @memmove(held[last .. held.len - 1], held[last + 1 ..]);
        held[held.len - 1] = reported;
        checker.error_last = checker.error_last_find();
    }

    fn is_saturated(checker: *Checker, kind: CheckKind) bool {
        assert(checker.errors.count() <= checker.errors.capacity());

        if (checker.completion == .complete) return false;
        if (!checker.errors.full()) return false;

        const last = checker.error_last orelse checker.error_last_find();
        const reported: CheckError = .{ .kind = kind, .span = .{ .length = 0, .offset = 0 } };

        assert(check_order.phase_of(reported, checker.source, checker.version) != .parse);

        checker.error_last = last;

        return checker.error_rank(reported) >= checker.error_rank(checker.errors.get(last));
    }

    fn error_last_find(checker: *const Checker) u32 {
        assert(checker.errors.count() > 0);

        var last: u32 = 0;
        var rank_last: u64 = 0;

        for (checker.errors.const_slice(), 0..) |held, index| {
            const rank = checker.error_rank(held);
            if (rank < rank_last) continue;

            last = @intCast(index);
            rank_last = rank;
        }

        assert(last < checker.errors.count());

        return last;
    }

    fn error_rank(checker: *const Checker, held: CheckError) u64 {
        assert(held.span.end() <= checker.source.len);

        const phase = check_order.phase_of(held, checker.source, checker.version);
        const offset: u32 = if (phase == .parse) held.span.offset else 0;
        const rank = @as(u64, @backingInt(phase)) << 32 | offset;

        assert(rank >> 32 == @backingInt(phase));

        return rank;
    }

    fn report_from(checker: *Checker, kind: CheckKind, span: Span, node: u32) void {
        assert(node < checker.tree.count());
        assert(span.end() <= checker.source.len);

        const before = checker.errors.count();

        checker.report(kind, span);

        if (checker.errors.count() > before) checker.errors.slice()[before].anchor = node;
    }

    fn overrun(checker: *Checker, completion: Completion) void {
        assert(completion != .complete);

        if (checker.completion == .complete) checker.completion = completion;

        assert(checker.completion != .complete);
    }

    fn kind_of(checker: *const Checker, node: u32) Kind {
        assert(node < checker.tree.count());

        const kind = checker.tree.kind_at(node);

        assert(kind.is_node());

        return kind;
    }

    fn span_of(checker: *const Checker, node: u32) Span {
        assert(node < checker.tree.count());

        const span = checker.tree.at(node).span(Token, checker.tokens);

        assert(span.end() <= checker.source.len);

        return span;
    }

    fn view(checker: *const Checker, node: u32) View {
        assert(node < checker.tree.count());
        assert(checker.tokens.len == checker.raw.len);

        return View.init(checker.tree, checker.tokens, checker.raw, node);
    }

    fn constant_folded_kind(checker: *const Checker, root: u32) ?FoldedKind {
        assert(root < checker.tree.count());
        assert(checker.tree.count() > 0);

        const folded = checker.constant_folded(root) orelse return null;

        return folded.kind;
    }

    fn constant_folded(checker: *const Checker, root: u32) ?Folded {
        assert(root < checker.tree.count());
        assert(checker.tree.count() > 0);

        var stack: [fold_depth_max]FoldFrame = undefined;
        var depth: u32 = 0;
        var replaces: u32 = 0;
        var pending: ?u32 = root;
        var result: ?Folded = null;
        const limit = checker.tree.count() * 4 + 1;

        for (0..limit) |_| {
            if (pending) |target_node| {
                const action = checker.fold_enter(target_node) orelse return null;

                switch (action) {
                    .atom => |folded| {
                        result = folded;
                        pending = null;
                    },
                    .frame => |frame| {
                        if (depth == fold_depth_max) return null;

                        stack[depth] = frame;
                        depth += 1;
                        pending = frame.child;
                    },
                }

                continue;
            }

            const value = result orelse return null;
            if (depth == 0) return value;

            const top = &stack[depth - 1];
            const next = checker.fold_frame_step(top, value) orelse return null;

            switch (next) {
                .push => |child| pending = child,
                .replace => |element| {
                    if (replaces == fold_depth_max) return null;

                    replaces += 1;
                    depth -= 1;
                    pending = element;
                },
                .done => |folded| {
                    result = folded;
                    depth -= 1;
                },
            }
        }

        return null;
    }

    fn fold_enter(checker: *const Checker, target_node: u32) ?FoldEnter {
        assert(target_node < checker.tree.count());
        assert(checker.tree.count() > 0);

        const held = checker.view(target_node).unwrap_parenthesized();
        const current = held.index();

        return switch (held.kind()) {
            .constant, .name_node => .{ .atom = checker.constant_atom(held) orelse return null },
            .tuple => if (checker.tree.child_first_of(current)) |first|
                .{ .frame = .{ .child = first, .count = 1, .left = null, .node = current } }
            else
                .{
                    .atom = .{
                        .kind = .tuple,
                        .length = 0,
                        .origin = current,
                        .repeat_unit = 0,
                        .truthy = false,
                    },
                },
            .bin_op, .subscript, .unary_op => blk: {
                const first = checker.tree.child_first_of(current) orelse break :blk null;

                break :blk .{
                    .frame = .{ .child = first, .count = 0, .left = null, .node = current },
                };
            },
            else => null,
        };
    }

    fn fold_frame_step(checker: *const Checker, top: *FoldFrame, value: Folded) ?FoldStep {
        assert(top.node < checker.tree.count());
        assert(top.child < checker.tree.count());
        if (value.origin != none) assert(value.origin < checker.tree.count());

        switch (checker.kind_of(top.node)) {
            .unary_op => return .{ .done = checker.fold_unary(top.node, value) orelse return null },
            .bin_op, .subscript => {
                if (top.left == null) {
                    const sibling = checker.tree.sibling_next_of(top.child) orelse return null;

                    top.left = value;
                    top.child = sibling;

                    return .{ .push = sibling };
                }

                if (checker.kind_of(top.node) == .bin_op) {
                    const folded = checker.fold_binary(.{
                        .left = top.left.?,
                        .node = top.node,
                        .right = value,
                    }) orelse return null;

                    return .{ .done = folded };
                }

                return checker.fold_subscript(.{ .base = top.left.?, .index = value });
            },
            .tuple => {
                if (checker.tree.sibling_next_of(top.child)) |sibling| {
                    top.child = sibling;
                    top.count += 1;

                    return .{ .push = sibling };
                }

                return .{
                    .done = .{
                        .kind = .tuple,
                        .length = top.count,
                        .origin = top.node,
                        .repeat_unit = top.count,
                        .truthy = top.count > 0,
                    },
                };
            },
            else => unreachable,
        }
    }

    fn constant_atom(checker: *const Checker, held: View) ?Folded {
        assert(held.index() < checker.tree.count());
        assert(checker.tree.count() > 0);

        if (held.kind() == .name_node) {
            if (!checker.is_debug_load(held)) return null;
            return .{ .int_value = 1, .kind = .bool, .truthy = true };
        }

        assert(held.kind() == .constant);

        const kind = checker.constant_token_kind(held) orelse return null;

        switch (kind) {
            .bool => {
                const truth = held.token_kind(held.token_start()) == .true_keyword;

                return .{ .int_value = @intFromBool(truth), .kind = .bool, .truthy = truth };
            },
            .none => return .{ .kind = .none, .truthy = false },
            .ellipsis => return .{ .kind = .ellipsis, .truthy = true },
            .int => {
                const number = checker.keys_of().number_constant(held) orelse {
                    return .{ .kind = .int };
                };

                const integer = switch (number.real) {
                    .integer => |value| value,
                    .float => return .{ .kind = .int },
                };

                const zero = integer_zero(&integer);
                const parsed = constant_int_value(&integer);

                return .{ .int_value = parsed, .kind = .int, .truthy = !zero };
            },
            .float, .complex => {
                const number = checker.keys_of().number_constant(held) orelse {
                    return .{ .kind = kind };
                };

                const zero = number.imaginary == 0 and switch (number.real) {
                    .float => |value| value == 0,
                    .integer => |*integer| integer_zero(integer),
                };

                return .{ .kind = kind, .truthy = !zero };
            },
            .bytes, .string => {
                const length = checker.constant_sequence_length(held, kind == .bytes);
                const truthy = if (length) |count| count > 0 else true;

                return .{ .kind = kind, .length = length, .truthy = truthy };
            },
            .tuple => unreachable,
        }
    }

    fn constant_sequence_length(checker: *const Checker, held: View, is_bytes: bool) ?u32 {
        assert(held.kind() == .constant);
        assert(held.index() < checker.tree.count());

        var text: KeyText = .init(held, checker.source, checker.version);
        var count: u32 = 0;

        for (0..(sequence_bytes_max + 1) * 4 + 1) |_| {
            switch (text.next()) {
                .byte => |byte| {
                    const is_cont = !is_bytes and (byte & 0xc0) == 0x80;
                    if (is_cont) continue;

                    count += 1;
                    if (count > sequence_bytes_max) return null;
                },
                .end => {
                    assert(count <= sequence_bytes_max);

                    return count;
                },
                .malformed => return null,
            }
        }

        return null;
    }

    fn is_debug_load(checker: *const Checker, held: View) bool {
        assert(held.index() < checker.tree.count());
        assert(checker.tree.count() > 0);

        if (held.kind() != .name_node) return false;

        const position = held.token_first(.identifier) orelse return false;
        const text = held.token_at(position).text(checker.source);

        return identifier.equal(text, "__debug__");
    }

    fn constant_token_kind(checker: *const Checker, held: View) ?FoldedKind {
        assert(held.kind() == .constant);
        assert(held.index() < checker.tree.count());

        const position = held.token_start();
        if (position >= held.token_end()) return null;

        return switch (held.token_kind(position)) {
            .false_keyword, .true_keyword => .bool,
            .none_keyword => .none,
            .ellipsis => .ellipsis,
            .number_binary, .number_hexadecimal, .number_integer, .number_octal => .int,
            .number_float => .float,
            .number_complex => .complex,
            .string_bytes => .bytes,
            .string_plain => .string,
            else => null,
        };
    }

    fn fold_unary(checker: *const Checker, node: u32, operand: Folded) ?Folded {
        assert(checker.kind_of(node) == .unary_op);
        assert(node < checker.tree.count());
        if (operand.origin != none) assert(operand.origin < checker.tree.count());

        const held = checker.view(node);
        const start = held.token_start();
        if (start >= held.token_end()) return null;

        return fold_unary_op(held.token_kind(start), &operand);
    }

    fn fold_binary(checker: *const Checker, binary: FoldBinary) ?Folded {
        assert(checker.kind_of(binary.node) == .bin_op);
        assert(binary.node < checker.tree.count());

        const held = checker.view(binary.node);
        const operation = held.as_operation() orelse return null;
        var operators = operation.operator_tokens();
        const operator_position = operators.next() orelse return null;
        const operator = held.token_kind(operator_position);

        return fold_binary_op(
            &.{ .left = binary.left, .operator = operator, .right = binary.right },
            binary.node,
        );
    }

    fn fold_subscript(checker: *const Checker, query: FoldSubscript) ?FoldStep {
        assert(checker.tree.count() > 0);
        assert(query.base.kind != .ellipsis or !query.base.kind.is_sequence());

        const is_int_index = query.index.kind == .int or query.index.kind == .bool;
        if (!is_int_index) return null;

        switch (query.base.kind) {
            .bytes, .string => {
                if (query.base.length) |length| {
                    const raw = query.index.int_value orelse return null;
                    if (sequence_index_resolve(raw, length) == null) return null;
                }

                return .{
                    .done = if (query.base.kind == .string)
                        .{ .kind = .string, .length = 1, .truthy = true }
                    else
                        .{ .kind = .int },
                };
            },
            .tuple => {
                const length = query.base.length orelse return null;
                const raw = query.index.int_value orelse return null;
                const resolved = sequence_index_resolve(raw, length) orelse return null;
                const element = checker.tuple_element_at(query.base, resolved) orelse return null;

                return .{ .replace = element };
            },
            else => return null,
        }
    }

    fn tuple_element_at(checker: *const Checker, base: Folded, index: u32) ?u32 {
        assert(base.kind == .tuple);
        assert(base.length != null);
        assert(index < base.length.?);
        assert(checker.tree.count() > 0);

        var current = base.origin;
        var position = if (base.repeat_unit > 0) index % base.repeat_unit else index;

        for (0..fold_depth_max) |_| {
            if (current == none) return null;

            const held = checker.view(current).unwrap_parenthesized();

            switch (held.kind()) {
                .tuple => {
                    const element = held.child_at(position) orelse return null;

                    return element.index();
                },
                .bin_op => {
                    const left = (held.child_first() orelse return null).unwrap_parenthesized();
                    const right = (held.child_at(1) orelse return null).unwrap_parenthesized();
                    if (left.kind() != .tuple) return null;

                    const left_length = left.children().count();
                    const in_left = position < left_length;

                    current = if (in_left) left.index() else right.index();
                    position = if (in_left) position else position - left_length;
                },
                else => return null,
            }
        }

        return null;
    }

    fn report_warning(
        checker: *Checker,
        category: WarningCategory,
        kind: WarningKind,
        span: Span,
    ) void {
        assert(span.end() <= checker.source.len);
        assert(checker.warnings != null);

        const sink = checker.warnings orelse return;

        sink.report(category, kind, span);
    }

    fn future_track_annotations(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(node < checker.tree.count());

        if (kind == .import_from) {
            if (checker.is_future_import(node)) {
                if (checker.is_lazy_import(node)) return;
                if (!checker.future_allowed) return;

                var aliases = checker.view(node).children_of(.alias);

                for (0..checker.tree.count()) |_| {
                    const alias = aliases.next() orelse break;
                    const position = alias.token_first(.identifier) orelse continue;
                    const text = alias.token_at(position).text(checker.source);

                    if (identifier.equal(text, "annotations")) {
                        checker.future_annotations = true;
                    }
                }

                return;
            }
        }

        if (node == 0) return;

        const parent = checker.tree.parent_of(node) orelse return;
        if (parent != 0) return;

        const first = checker.tree.child_first_of(0) orelse none;

        if (first == node) {
            if (checker.is_docstring(node)) return;
        }

        checker.future_allowed = false;
    }

    fn warnings_tokens(checker: *Checker) void {
        assert(checker.tokens.len == checker.raw.len);
        assert(checker.warnings != null);

        warning.scan_tokens(
            &.{
                .raw = checker.raw,
                .reach = .whole,
                .source = checker.source,
                .tokens = checker.tokens,
                .version = checker.version,
            },
            checker.warnings.?,
        );
    }

    fn warnings_node(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(checker.warnings != null);

        switch (kind) {
            .assert => checker.warning_assert(node),
            .@"break", .@"continue", .@"return" => checker.warning_finally_exit(node, kind),
            .call => checker.warning_call(node),
            .compare => checker.warning_compare(node),
            .import_from => checker.warning_import_from(node),
            .subscript => checker.warning_subscript(node),
            .unary_op => checker.warning_unary(node),
            else => {},
        }
    }

    fn warning_import_from(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .import_from);
        assert(node < checker.tree.count());

        if (!checker.version.at_least(.py315)) return;
        if (checker.is_lazy_import(node)) return;

        const held = checker.view(node);
        var positions = held.positions();
        var dot_end: ?u32 = null;
        var module_token: ?Token = null;

        for (0..checker.tokens.len + 1) |_| {
            const position = positions.next() orelse return;

            switch (held.token_kind(position)) {
                .from_keyword, .comment => {},
                .dot, .ellipsis => {
                    if (module_token != null) return;

                    dot_end = held.token_at(position).end();
                },
                .identifier => {
                    if (dot_end == null) return;
                    if (module_token != null) return;

                    module_token = held.token_at(position);
                },
                .import_keyword => {
                    if (!warning.is_import_parsed(checker.raw, position)) return;

                    break;
                },
                else => return,
            }
        } else return;

        const dot_last = dot_end orelse return;
        const name = module_token orelse return;
        if (dot_last >= name.offset) return;
        if (!identifier.equal(name.text(checker.source), "lazy")) return;

        checker.report_warning(.syntax, .relative_lazy_import, name.span());
    }

    fn warning_assert(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .assert);
        assert(node < checker.tree.count());

        const first = checker.view(node).child_first() orelse return;
        const condition = first.unwrap_parenthesized();
        const non_empty_tuple = condition.kind() == .tuple and condition.child_first() != null;

        const warns = if (checker.version.at_least(.py314))
            non_empty_tuple
        else if (checker.version.at_least(.py310)) blk: {
            if (non_empty_tuple) break :blk true;

            const folded = checker.constant_folded(condition.index()) orelse break :blk false;

            break :blk folded.kind == .tuple and (folded.length orelse 0) > 0;
        } else blk: {
            if (!non_empty_tuple) break :blk false;

            break :blk checker.constant_folded(condition.index()) == null;
        };

        if (warns) checker.report_warning(.syntax, .assert_tuple, checker.span_of(node));
    }

    fn warning_unary(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .unary_op);
        assert(node < checker.tree.count());

        if (!checker.version.at_least(.py312)) return;
        if (checker.version.at_least(.py314)) return;
        if (checker.in_future_annotation(node)) return;

        const held = checker.view(node);
        const start = held.token_start();
        if (start >= held.token_end()) return;
        if (held.token_kind(start) != .tilde) return;

        const operand = held.child_first() orelse return;
        const folded = checker.constant_folded(operand.index()) orelse return;
        if (folded.kind != .bool) return;

        checker.report_warning(.deprecation, .bool_invert, checker.span_of(node));
    }

    fn in_future_annotation(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.depth >= 1);

        if (!checker.future_annotations) return false;

        var child = checker.tree.rise_of(node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return false;

            switch (checker.kind_of(parent)) {
                .ann_assign => {
                    if (checker.child_index(.{ .node = parent, .ordinal = 1 }) == child) {
                        return true;
                    }
                },
                .arg => return true,
                .async_function_def, .function_def => switch (checker.kind_of(child)) {
                    .arguments, .block, .decorator, .type_params => {},
                    else => return true,
                },
                else => {},
            }

            child = checker.tree.rise_of(parent).top;
        }

        return false;
    }

    fn warning_finally_exit(checker: *Checker, node: u32, kind: Kind) void {
        assert(checker.kind_of(node) == kind);
        assert(kind == .@"break" or kind == .@"continue" or kind == .@"return");

        if (!checker.version.at_least(.py314)) return;

        var child = checker.tree.rise_of(node).top;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return;

            switch (checker.kind_of(parent)) {
                .finally_clause => {
                    const reported: WarningKind = switch (kind) {
                        .@"break" => .finally_break,
                        .@"continue" => .finally_continue,
                        .@"return" => .finally_return,
                        else => unreachable,
                    };

                    checker.report_warning(.syntax, reported, checker.span_of(node));

                    return;
                },
                .async_for, .@"for", .@"while" => {
                    if (checker.kind_of(child) == .block) return;
                },
                .async_function_def, .function_def => return,
                else => {},
            }

            child = checker.tree.rise_of(parent).top;
        }
    }

    fn warning_call(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .call);
        assert(node < checker.tree.count());

        if (checker.annotation_uncompiled(node)) return;

        const first = checker.view(node).child_first() orelse return;
        const callee = first.unwrap_parenthesized();
        if (!checker.is_non_callable_literal(callee)) return;

        checker.report_warning(.syntax, .literal_not_callable, checker.span_of(node));
    }

    fn is_non_callable_literal(checker: *const Checker, callee: View) bool {
        assert(callee.index() < checker.tree.count());
        assert(checker.tree.count() > 0);

        return switch (callee.kind()) {
            .constant,
            .dict,
            .dict_comp,
            .generator_exp,
            .list,
            .list_comp,
            .set,
            .set_comp,
            .tuple,
            => true,
            .name_node => checker.is_debug_load(callee),
            .joined_str => checker.version.at_least(.py314) or
                !checker.joined_string_is_template(callee),
            .bin_op => checker.is_percent_joined(callee) or
                (!checker.version.at_least(.py314) and
                    checker.constant_folded_kind(callee.index()) != null),
            else => !checker.version.at_least(.py314) and
                checker.constant_folded_kind(callee.index()) != null,
        };
    }

    fn warning_compare(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .compare);
        assert(node < checker.tree.count());

        if (checker.annotation_uncompiled(node)) return;

        var children = checker.view(node).children();
        var left = children.next() orelse return;
        const single = checker.compare_is_single(node);
        const invert = single and
            !checker.version.at_least(.py314) and
            checker.compare_not_inverted(node);

        for (0..checker.tree.count()) |_| {
            const right = children.next() orelse break;
            const operator = checker.compare_identity_operator(.{
                .end = right.token_start(),
                .start = left.token_end(),
            });

            if (operator) |reported| {
                const left_lit = checker.is_identity_literal(left.index());
                const right_lit = checker.is_identity_literal(right.index());
                const has_literal = left_lit or right_lit;

                if (has_literal) {
                    const effective: WarningKind = if (invert)
                        (if (reported == .is_literal) .is_not_literal else .is_literal)
                    else
                        reported;

                    checker.report_warning(.syntax, effective, checker.span_of(node));

                    return;
                }
            }

            left = right;
        }
    }

    fn compare_is_single(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .compare);
        assert(node < checker.tree.count());

        const first = checker.tree.child_first_of(node) orelse return false;
        const second = checker.tree.sibling_next_of(first) orelse return false;

        return checker.tree.sibling_next_of(second) == null;
    }

    fn compare_not_inverted(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .compare);
        assert(node < checker.tree.count());

        var child = node;
        var odd = false;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse break;
            const kind = checker.kind_of(parent);

            if (kind == .parenthesized) {
                child = parent;

                continue;
            }

            if (kind != .unary_op) break;

            const held = checker.view(parent);
            const start = held.token_start();
            if (start >= held.token_end()) break;
            if (held.token_kind(start) != .not_keyword) break;

            odd = !odd;
            child = parent;
        }

        return odd;
    }

    fn compare_identity_operator(checker: *const Checker, range: IndexRange) ?WarningKind {
        assert(range.start <= range.end);
        assert(range.end <= checker.tokens.len);

        var has_is = false;
        var has_not = false;

        for (range.start..range.end) |index| {
            switch (checker.raw[index]) {
                .is_keyword => has_is = true,
                .not_keyword => has_not = true,
                else => {},
            }
        }

        if (!has_is) return null;
        return if (has_not) .is_not_literal else .is_literal;
    }

    fn is_identity_literal(checker: *const Checker, node: u32) bool {
        assert(node < checker.tree.count());
        assert(checker.tree.count() > 0);

        if (!checker.version.at_least(.py314)) {
            const folded = checker.constant_folded_kind(node) orelse return false;

            return folded.is_literal_identity();
        }

        const held = checker.view(node).unwrap_parenthesized();

        switch (held.kind()) {
            .constant => {
                const token_kind = checker.constant_token_kind(held) orelse return false;

                return token_kind.is_literal_identity();
            },
            .tuple => {
                var children = held.children();

                for (0..checker.tree.count()) |_| {
                    const child = children.next() orelse break;
                    const unwrapped = child.unwrap_parenthesized();
                    const atom = unwrapped.kind() == .constant or
                        checker.is_debug_load(unwrapped);
                    if (!atom) return false;
                }

                return true;
            },
            else => return false,
        }
    }

    fn warning_subscript(checker: *Checker, node: u32) void {
        assert(checker.kind_of(node) == .subscript);
        assert(node < checker.tree.count());

        if (checker.annotation_uncompiled(node)) return;
        if (checker.subscript_is_target(node)) return;

        const held = checker.view(node);
        const base = (held.child_first() orelse return).unwrap_parenthesized();

        switch (checker.subscript_value_kind(base)) {
            .non_subscriptable => {
                checker.report_warning(.syntax, .literal_not_subscriptable, checker.span_of(node));
            },
            .sequence => {
                const index = (held.child_at(1) orelse return).unwrap_parenthesized();

                if (checker.sequence_index_bad(index)) {
                    checker.report_warning(
                        .syntax,
                        .sequence_index_invalid,
                        checker.span_of(node),
                    );
                }
            },
            .other => {},
        }
    }

    fn subscript_is_target(checker: *const Checker, node: u32) bool {
        assert(checker.kind_of(node) == .subscript);
        assert(node < checker.tree.count());

        var child = node;

        for (0..checker.tree.count()) |_| {
            const parent = checker.tree.parent_of(child) orelse return false;
            const kind = checker.kind_of(parent);

            if (holds_targets(kind)) {
                child = parent;

                continue;
            }

            return switch (kind) {
                .delete => true,
                .assign => !checker.is_child_last(child),
                .ann_assign, .async_for, .aug_assign, .comprehension, .@"for" => {
                    return checker.child_index(.{ .node = parent, .ordinal = 0 }) == child;
                },
                .with_item => checker.child_index(.{ .node = parent, .ordinal = 1 }) == child,
                else => false,
            };
        }

        return false;
    }

    fn subscript_value_kind(checker: *const Checker, value: View) SubscriptValue {
        assert(value.index() < checker.tree.count());
        assert(checker.tree.count() > 0);

        switch (value.kind()) {
            .generator_exp, .lambda, .set, .set_comp => return .non_subscriptable,
            .list, .list_comp, .tuple => return .sequence,
            .name_node => return if (checker.is_debug_load(value)) .non_subscriptable else .other,
            .joined_str => {
                if (checker.joined_string_is_template(value)) {
                    return if (checker.version.at_least(.py314)) .non_subscriptable else .other;
                }

                return .sequence;
            },
            .constant => {
                const token_kind = checker.constant_token_kind(value) orelse return .other;

                return if (token_kind.is_sequence()) .sequence else .non_subscriptable;
            },
            else => {
                if (checker.is_percent_joined(value)) return .sequence;
                if (checker.version.at_least(.py314)) return .other;

                const folded = checker.constant_folded_kind(value.index()) orelse return .other;

                return if (folded.is_sequence()) .sequence else .non_subscriptable;
            },
        }
    }

    fn sequence_index_bad(checker: *const Checker, index: View) bool {
        assert(index.index() < checker.tree.count());
        assert(checker.tree.count() > 0);

        return switch (index.kind()) {
            .slice => false,
            .constant => blk: {
                const token_kind = checker.constant_token_kind(index) orelse break :blk false;

                break :blk token_kind != .int and token_kind != .bool;
            },
            .tuple => if (checker.version == .py38)
                !checker.tuple_has_slice(index)
            else
                true,
            .starred => checker.version.at_least(.py311),
            .dict,
            .dict_comp,
            .generator_exp,
            .joined_str,
            .lambda,
            .list,
            .list_comp,
            .set,
            .set_comp,
            => true,
            else => if (checker.is_percent_joined(index))
                true
            else if (checker.version.at_least(.py314)) false else blk: {
                const folded = checker.constant_folded_kind(index.index()) orelse break :blk false;

                break :blk folded != .int and folded != .bool;
            },
        };
    }

    fn is_percent_joined(checker: *const Checker, held: View) bool {
        assert(held.index() < checker.tree.count());
        assert(checker.tree.count() > 0);

        if (held.kind() != .bin_op) return false;
        if (!checker.version.at_least(.py311)) return false;

        const left = held.child_first() orelse return false;
        const right = held.child_at(1) orelse return false;
        const between = checker.raw[left.token_end()..right.token_start()];
        if (std.mem.findScalar(Kind, between, .percent) == null) return false;

        const tuple = right.unwrap_parenthesized();
        if (tuple.kind() != .tuple) return false;

        const is_folded = !checker.version.at_least(.py314) and
            checker.constant_folded_kind(tuple.index()) != null;

        if (is_folded) return false;

        var elements = tuple.children();
        var count: u32 = 0;

        for (0..checker.tree.count()) |_| {
            const element = elements.next() orelse break;
            if (element.kind() == .starred) return false;

            count += 1;
        }

        var format: PercentFormat = .empty;

        for (left.token_start()..left.token_end()) |index| {
            switch (checker.raw[index]) {
                .comment, .paren_close, .paren_open => {},
                .plus => if (checker.version.at_least(.py314)) return false,
                .string_plain => format.literal_push(
                    checker.tokens[index].text(checker.source),
                    checker.version,
                ),
                else => return false,
            }
        }

        return format.is_joined(count);
    }

    fn tuple_has_slice(checker: *const Checker, held: View) bool {
        assert(held.kind() == .tuple);
        assert(held.index() < checker.tree.count());

        var children = held.children();

        for (0..checker.tree.count()) |_| {
            const child = children.next() orelse break;
            if (child.unwrap_parenthesized().kind() == .slice) return true;
        }

        return false;
    }

    fn joined_string_is_template(checker: *const Checker, held: View) bool {
        assert(held.kind() == .joined_str);
        assert(held.index() < checker.tree.count());

        const start = held.token_start();
        if (start >= held.token_end()) return false;

        switch (held.token_kind(start)) {
            .f_string_start, .string_format => {},
            else => return false,
        }

        return literal.prefix_of(held.token_at(start).text(checker.source)).template;
    }
};

const AttributePair = struct {
    first: u32,
    repeated: u32,
};

const Alternative = struct {
    base: u32,
    control_end: u32,
    differs: bool,
    node: u32,
    start: u32,
};

const AlternativeRange = struct {
    base: u32,
    control_end: u32,
    end: u32,
};

const Answer = enum {
    no,
    unasked,
    yes,

    fn known(answer: Answer) ?bool {
        return switch (answer) {
            .no => false,
            .unasked => null,
            .yes => true,
        };
    }

    fn of(found: bool) Answer {
        return if (found) .yes else .no;
    }
};

const Answers = struct {
    suspends: Answer = .unasked,
    yields: Answer = .unasked,
};

const ChildQuery = struct {
    node: u32,
    ordinal: u32,
};

const ComprehensionHome = struct {
    comprehension: u32,
    home: Scope,
};

const DebugName = struct {
    anchor: u32 = anchor_none,
    name: Span,
    span: Span,
};

const DebugOperation = enum {
    assign,
    augmented,
    delete,
};

const Declaration = struct {
    name: []const u8,
    node: u32,
    scope: u32,
};

const ExceptHandler = struct {
    handler: u32,
    try_node: u32,
};

const FStringFrame = struct {
    delim_token: u32,
    node: u32,
    position: u32,
};

const FoldBinary = struct {
    left: Folded,
    node: u32,
    right: Folded,
};

const FoldEnter = union(enum) {
    atom: Folded,
    frame: FoldFrame,
};

const FoldFrame = struct {
    child: u32,
    count: u32,
    left: ?Folded,
    node: u32,
};

const FoldStep = union(enum) {
    done: Folded,
    push: u32,
    replace: u32,
};

const FoldSubscript = struct {
    base: Folded,
    index: Folded,
};

const Found = enum {
    bound,
    type_parameter,
    unbound,
};

const Frame = struct {
    answers: Answers = .{},
    kind: FrameKind,
    node: u32,
};

const Home = enum {
    class,
    free,
    generic,
    type_alias,
    type_bound,
};

const IndexRange = struct {
    end: u32,
    start: u32,
};

const JoinedField = struct {
    field: u32,
    joined: u32,
};

const Local = enum {
    declared,
    global,
    local,
};

const NodeLimit = struct {
    limit: u32,
    node: u32,
};

const NodeOwner = struct {
    node: u32,
    owner: u32,
};

const NodeRoot = struct {
    node: u32,
    root: u32,
};

const PatternWalk = struct {
    alternatives: [alternative_depth_max]Alternative,
    captures: ?CaptureTable,
    depth: u32,
    free: u32,
    pattern_last: u32,
};

const Pre312Field = struct {
    delimiter: []const u8,
    node: u32,
    outer: u32,
};

const Scope = struct {
    kind: ScopeKind,
    node: u32,
    origin: u32,
};

const ScopeCursor = struct {
    node: u32,
    scope: u32,
};

const ScopeKind = enum {
    annotation,
    class,
    comprehension,
    function,
    generic,
    lambda,
    module,
    type_alias,
    type_variable,
};

const ScopeStep = struct {
    below: u32,
    child: u32,
    parent: u32,
};

const SubscriptNode = struct {
    node: u32,
    subscript: u32,
};

const SubscriptValue = enum {
    non_subscriptable,
    other,
    sequence,
};

const TemplateSpan = struct {
    node_start: u32,
    position: u32,
};

const TokenRange = struct {
    limit: u32,
    start: u32,
};

const Unframed = struct {
    answers: Answers = .{},
    scope: u32,
};

const WalrusComprehension = struct {
    comprehension: u32,
    node: u32,
};

const Written = enum {
    annotated,
    global,
    global_use,
    nonlocal_write,
};

pub const error_count_max_default: u32 = 1 << 10;
pub const warning_count_max_default: u32 = 1 << 10;
pub const anchor_none: u32 = none;
const alternative_depth_max: u32 = 1 << 8;
const bracket_depth_max: u32 = 200;

const climbed_kinds = [_]Kind{
    .ann_assign,
    .arg,
    .async_for,
    .async_function_def,
    .class_def,
    .except_handler,
    .finally_clause,
    .@"for",
    .function_def,
    .lambda,
    .@"while",
};

const f_string_depth_max: u32 = bracket_depth_max;
const fold_depth_max: u32 = 64;
const name_set_small_max: u32 = 16;
const none: u32 = std.math.maxInt(u32);
const star_before_max: u32 = 255;

comptime {
    assert(std.math.isPowerOfTwo(error_count_max_default));
    assert(std.math.isPowerOfTwo(warning_count_max_default));
    assert(star_before_max == 255);
    assert(alternative_depth_max > bracket_depth_max);
    assert(@sizeOf(CheckError) <= 16);
    assert(@sizeOf(Frame) <= 8);
    assert(@sizeOf(FStringFrame) <= 16);

    for (climbed_kinds) |kind| assert(kind.is_boundary());
}

pub fn check(
    input: *const Input,
    errors: *ArrayType(CheckError),
    scratch: *ArrayType(Span),
) Completion {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    errors.clear();
    scratch.clear();

    assert(errors.empty());

    if (input.tree.count() == 0) return .complete;

    var checker = checker_init(input, &.{ .errors = errors, .scratch = scratch, .warnings = null });

    checker.run();

    if (checker.completion == .errors_full) assert(errors.full());

    return checker.completion;
}

pub fn check_warnings(
    input: *const Input,
    warnings: *ArrayType(CheckWarning),
) WarningCompletion {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    warnings.clear();

    assert(warnings.empty());

    var errors_storage: [1]CheckError = undefined;
    var scratch_storage: [1]Span = undefined;
    var errors = ArrayType(CheckError).init_storage(&errors_storage);
    var scratch = ArrayType(Span).init_storage(&scratch_storage);
    var sink: WarningSink = .init(input.source, warnings);
    var checker = checker_init(input, &.{
        .errors = &errors,
        .scratch = &scratch,
        .warnings = &sink,
    });

    checker.run_warnings();

    if (sink.completion == .warnings_full) assert(warnings.full());

    return sink.completion;
}

pub fn check_with_warnings(
    input: *const Input,
    errors: *ArrayType(CheckError),
    warnings: *ArrayType(CheckWarning),
    scratch: *ArrayType(Span),
) CheckOutcome {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    errors.clear();
    warnings.clear();
    scratch.clear();

    assert(errors.empty());
    assert(warnings.empty());

    var sink: WarningSink = .init(input.source, warnings);

    var checker = checker_init(input, &.{
        .errors = errors,
        .scratch = scratch,
        .warnings = &sink,
    });

    if (input.tree.count() == 0) {
        checker.warnings_tokens();
    } else {
        checker.run();
    }

    if (checker.completion == .errors_full) assert(errors.full());
    if (sink.completion == .warnings_full) assert(warnings.full());

    return .{ .completion = checker.completion, .warnings = sink.completion };
}

fn checker_init(
    input: *const Input,
    output: *const struct {
        errors: *ArrayType(CheckError),
        scratch: *ArrayType(Span),
        warnings: ?*WarningSink,
    },
) Checker {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));
    if (output.warnings) |sink| assert(sink.list.empty());

    return .{
        .annotation_root = none,
        .annotation_root_uncompiled = false,
        .completion = .complete,
        .declared_end = 0,
        .depth = 0,
        .error_last = null,
        .errors = output.errors,
        .f_string_depth = 0,
        .f_string_frames = @splat(.{ .delim_token = none, .node = none, .position = 0 }),
        .frames = @splat(.{ .kind = .module, .node = none }),
        .future_allowed = true,
        .future_annotations = false,
        .future_closed_offset = none,
        .is_suspending = null,
        .raw = input.raw,
        .scratch = output.scratch,
        .semantic = input.semantic,
        .source = input.source,
        .tokens = input.tokens,
        .tree = input.tree,
        .unframed = .{ .scope = none },
        .version = input.version,
        .walked = none,
        .warnings = output.warnings,
    };
}

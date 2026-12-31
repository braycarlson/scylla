const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Imports = @import("imports.zig").Imports;
const Kind = @import("../../syntax.zig").go.Kind;
const Nodes = @import("nodes.zig").Nodes;
const Operators = @import("nodes.zig").Operators;
const Position = @import("../lines.zig").Position;
const Printer = @import("printer.zig").Printer;
const Space = @import("printer.zig").Space;
const State = @import("printer.zig").State;
const declarations = @import("declarations.zig");
const expressions = @import("expressions.zig");
const fields = @import("fields.zig");
const lists = @import("lists.zig");
const statements = @import("statements.zig");
pub const Error = error{ Overflow, SourceInvalid };

pub const Layout = struct {
    frames: ArrayType(Frame),
    imports: Imports,
    is_indented: bool,
    literals: Buffer,
    measurements: ArrayType(Measurement),
    operators: ArrayType(Operators),
    printer: Printer,
    sizes: ArrayType(u32),
    tasks: ArrayType(Task),

    pub const Capacity = Printer.Capacity;

    pub fn init(
        layout: *Layout,
        gpa: std.mem.Allocator,
        capacity: Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        const count_max = capacity.element_count_max;

        layout.frames = try .init(gpa, @min(count_max, frame_count_max) + frame_count_spare);
        errdefer layout.frames.deinit(gpa);

        layout.imports = try .init(gpa, .{
            .import_count_max = count_max,
            .text_bytes_max = capacity.scratch_bytes_max,
        });

        errdefer layout.imports.deinit(gpa);

        layout.literals = try .init(gpa, capacity.scratch_bytes_max);
        errdefer layout.literals.deinit(gpa);

        layout.measurements = try .init(gpa, measurement_count_max);
        errdefer layout.measurements.deinit(gpa);

        layout.operators = try .init(gpa, count_max);
        errdefer layout.operators.deinit(gpa);

        try layout.printer.init(gpa, capacity);
        errdefer layout.printer.deinit(gpa);

        layout.sizes = try .init(gpa, count_max);
        errdefer layout.sizes.deinit(gpa);

        layout.tasks = try .init(gpa, 2 *| count_max +| task_count_spare);
        layout.is_indented = false;

        assert(layout.tasks.capacity() > count_max);
        assert(layout.operators.capacity() == layout.sizes.capacity());
    }

    pub fn deinit(layout: *Layout, gpa: std.mem.Allocator) void {
        assert(layout.operators.capacity() == layout.sizes.capacity());
        assert(layout.tasks.capacity() > 0);

        layout.tasks.deinit(gpa);
        layout.sizes.deinit(gpa);
        layout.printer.deinit(gpa);
        layout.operators.deinit(gpa);
        layout.measurements.deinit(gpa);
        layout.literals.deinit(gpa);
        layout.imports.deinit(gpa);
        layout.frames.deinit(gpa);
        layout.* = undefined;
    }

    fn begin(layout: *Layout, nodes: *const Nodes) Error!void {
        assert(nodes.tokens.len == nodes.kinds.len);

        const count = nodes.tree.count();
        if (count == 0) return error.SourceInvalid;
        if (count > layout.sizes.capacity()) return error.Overflow;

        layout.frames.clear();
        layout.is_indented = false;
        layout.measurements.clear();
        layout.operators.clear();
        layout.sizes.clear();
        layout.tasks.clear();

        for (0..count) |_| {
            layout.operators.push(.none);
            layout.sizes.push(size_unknown);
        }

        const operators = layout.operators.slice();

        for (0..count) |index| {
            const node: u32 = @intCast(count - 1 - index);
            if (nodes.kind_of(node) != .binary_expr) continue;

            operators[node] = nodes.operators_of(node, operators);
        }

        try layout.printer.begin(nodes);

        try layout.imports.sort(&.{
            .comments = &layout.printer.comments,
            .lines = &layout.printer.lines,
            .nodes = &layout.printer.nodes,
        });

        layout.printer.comment_advance();

        assert(layout.sizes.count() == count);
    }

    pub fn frame(layout: *Layout) *Frame {
        assert(!layout.frames.empty());

        return &layout.frames.slice()[layout.frames.count() - 1];
    }

    pub fn is_measuring(layout: *const Layout) bool {
        assert(layout.measurements.count() <= measurement_count_max);

        return layout.printer.state.measure != null;
    }

    pub fn line_of(layout: *Layout, node: u32) u32 {
        assert(node < layout.printer.nodes.tree.count());

        return layout.printer.lines.line_of(layout.printer.nodes.offset_of(node));
    }

    pub fn line_of_end(layout: *Layout, node: u32) u32 {
        assert(node < layout.printer.nodes.tree.count());

        return layout.printer.lines.line_of(layout.printer.nodes.offset_end(node));
    }

    pub fn line_of_token(layout: *Layout, token: u32) u32 {
        assert(token < layout.printer.nodes.tokens.len);

        return layout.printer.lines.line_of(layout.printer.nodes.tokens[token].offset);
    }

    fn mark(layout: *Layout, range: FrameRange) void {
        assert(range.first <= range.end);
        assert(range.end <= layout.frames.count());

        for (layout.frames.const_slice()[range.first..range.end]) |*held| {
            switch (held.*) {
                .list => |*list| {
                    if (!list.is_enclosed) continue;
                    if (list.index == 0) continue;

                    layout.sizes.slice()[list.element] = size_unfit;
                },
                .declarations, .fields, .parameters, .specifications, .statements => {},
            }
        }
    }

    pub fn measure(layout: *Layout, wanted: Wanted) error{Overflow}!void {
        assert(wanted.limit > 0);
        assert(layout.sizes.get(wanted.node) == size_unknown);

        const state = &layout.printer.state;
        const nodes = &layout.printer.nodes;
        var limit = wanted.limit;

        if (state.measure) |*outer| limit = @min(limit, outer.limit - outer.size);

        try layout.measurements.pushed(.{
            .frame_count = layout.frames.count(),
            .is_capped = limit < wanted.limit,
            .node = wanted.node,
            .state = state.*,
            .task_count = layout.tasks.count(),
        });

        state.* = .fresh;
        state.measure = .{ .failure = .none, .limit = limit, .size = 0, .waiting = 0 };

        if (!is_statement(nodes.kind_of(wanted.node))) {
            return layout.plan(&.{ .plain(wanted.node), .measure_end });
        }

        if (nodes.kind_of(wanted.node) == .labeled_stmt) state.indent = 1;

        try layout.plan(&.{
            .{ .statement = .{ .is_brace_next = false, .node = wanted.node } },
            .measure_end,
        });
    }

    fn measure_end(layout: *Layout) error{Overflow}!void {
        assert(layout.is_measuring());
        assert(!layout.measurements.empty());

        const state = &layout.printer.state;

        state.is_semicolon_implied = false;

        _ = try layout.printer.flush(.beyond, .end);

        const held = state.measure.?;
        if (held.failure != .none) return;

        const measurement = layout.measurements.pop().?;

        assert(layout.frames.count() == measurement.frame_count);
        assert(layout.tasks.count() == measurement.task_count);

        layout.sizes.slice()[measurement.node] = held.size;
        state.* = measurement.state;
    }

    pub fn plan(layout: *Layout, tasks: []const Task) error{Overflow}!void {
        assert(tasks.len > 0);

        for (0..tasks.len) |step_index| {
            try layout.tasks.pushed(tasks[tasks.len - 1 - step_index]);
        }
    }

    pub fn print(layout: *Layout, nodes: *const Nodes) Error!void {
        assert(nodes.tokens.len == nodes.kinds.len);

        try layout.begin(nodes);
        try declarations.file(layout);

        for (0..std.math.maxInt(u32)) |_| {
            const task = layout.tasks.pop() orelse break;

            try layout.step(task);

            const held = layout.printer.state.measure orelse continue;

            if (held.failure != .none) layout.unwind(held.failure == .broken);
        }

        assert(layout.tasks.empty());
        assert(layout.frames.empty());
        assert(!layout.is_measuring());

        const printer = &layout.printer;

        try printer.print_space(.newline);

        printer.state.is_semicolon_implied = false;

        _ = try printer.flush(.beyond, .end);
    }

    fn step(layout: *Layout, task: Task) Error!void {
        const printer = &layout.printer;

        assert(layout.tasks.count() < layout.tasks.capacity());

        if (task == .measure_end) assert(layout.is_measuring());

        return switch (task) {
            .assignment_values => |node| statements.assignment_values(layout, node),
            .binary_right => |held| expressions.binary_right(layout, held),
            .block => |held| statements.block(layout, held),
            .block_end => |node| statements.block_end(layout, node),
            .body => |held| statements.body(layout, held),
            .body_next => |held| statements.body_next(layout, held),
            .call_arguments => |held| expressions.call_arguments(layout, held),
            .call_end => |held| expressions.call_end(layout, held),
            .clause_body => |held| statements.clause_body(layout, held),
            .comma_before => |node| lists.comma_before(layout, node),
            .comment_after => |node| declarations.comment_after(layout, node),
            .composite_elements => |node| expressions.composite_elements(layout, node),
            .composite_end => |node| expressions.composite_end(layout, node),
            .declaration_next => declarations.declaration_next(layout),
            .else_branch => |held| statements.else_branch(layout, held),
            .expression => |held| expressions.expression(layout, held),
            .field_end => |node| fields.field_end(layout, node),
            .field_line_end => |node| fields.field_line_end(layout, node),
            .field_list => |node| fields.field_list(layout, node),
            .field_next => fields.field_next(layout),
            .index_end => |held| expressions.index_end(layout, held),
            .key_value => |held| expressions.key_value(layout, held),
            .level => |level| printer.state.level = level,
            .list_next => lists.list_next(layout),
            .measure_end => layout.measure_end(),
            .parameter_next => fields.parameter_next(layout),
            .parameters => |held| fields.parameters(layout, held),
            .position => |offset| printer.position_set(offset),
            .results => |node| fields.results(layout, node),
            .selector_end => |held| expressions.selector_end(layout, held),
            .signature => |node| fields.signature(layout, node),
            .slice_end => |held| expressions.slice_end(layout, held),
            .space => |space| printer.print_space(space),
            .specification_next => declarations.specification_next(layout),
            .specification_values => |held| declarations.specification_values(layout, held),
            .statement => |held| statements.statement(layout, held),
            .statement_next => statements.statement_next(layout),
            .token => |kind| printer.print_token(kind),
            .token_at => |token| printer.print_token_at(token),
            .type_assert_end => |node| expressions.type_assert_end(layout, node),
        };
    }

    fn unwind(layout: *Layout, is_newline: bool) void {
        assert(layout.is_measuring());
        assert(!layout.measurements.empty());

        var frame_end = layout.frames.count();
        var is_broken = is_newline;

        for (0..measurement_count_max) |_| {
            const held = layout.measurements.pop() orelse break;

            if (is_broken) layout.mark(.{ .end = frame_end, .first = held.frame_count });

            frame_end = held.frame_count;
            is_broken = is_broken or !held.is_capped;

            if (is_broken) layout.sizes.slice()[held.node] = size_unfit;

            layout.printer.state = held.state;
            layout.tasks.truncate(held.task_count);
        }

        layout.frames.truncate(frame_end);

        assert(layout.measurements.empty());
        assert(!layout.is_measuring());
    }
};

pub const Fit = enum { pending, short, wide };

pub const Frame = union(enum) {
    declarations: declarations.Declarations,
    fields: fields.Fields,
    list: lists.List,
    parameters: fields.Parameters,
    specifications: declarations.Specifications,
    statements: statements.Statements,
};

const FrameRange = struct {
    end: u32,
    first: u32,
};

const Measurement = struct {
    frame_count: u32,
    is_capped: bool,
    node: u32,
    state: State,
    task_count: u32,
};

pub const Plan = struct {
    count: u32,
    tasks: [plan_count_max]Task,

    pub const empty: Plan = .{ .count = 0, .tasks = @splat(.list_next) };

    pub fn add(plan: *Plan, task: Task) void {
        assert(plan.count < plan_count_max);

        plan.tasks[plan.count] = task;
        plan.count += 1;
    }

    pub fn slice(plan: *const Plan) []const Task {
        assert(plan.count <= plan_count_max);

        return plan.tasks[0..plan.count];
    }
};

pub const Task = union(enum) {
    assignment_values: u32,
    binary_right: expressions.Binary,
    block: statements.Block,
    block_end: u32,
    body: statements.Body,
    body_next: statements.BodyNext,
    call_arguments: expressions.Context,
    call_end: expressions.CallEnd,
    clause_body: statements.Statement,
    comma_before: u32,
    comment_after: u32,
    composite_elements: u32,
    composite_end: u32,
    declaration_next,
    else_branch: statements.Statement,
    expression: expressions.Expression,
    field_end: u32,
    field_line_end: u32,
    field_list: u32,
    field_next,
    index_end: expressions.Context,
    key_value: expressions.KeyValue,
    level: u32,
    list_next,
    measure_end,
    parameter_next,
    parameters: fields.ParametersStart,
    position: u32,
    results: u32,
    selector_end: expressions.Selector,
    signature: u32,
    slice_end: expressions.Context,
    space: Space,
    specification_next,
    specification_values: declarations.Values,
    statement: statements.Statement,
    statement_next,
    token: Kind,
    token_at: u32,
    type_assert_end: u32,

    pub fn plain(node: u32) Task {
        assert(node > 0);

        return .{ .expression = .{ .depth = 1, .node = node, .precedence = 0 } };
    }
};

pub const Wanted = struct {
    limit: u32,
    node: u32,
};

const frame_count_max: u32 = 3 * 8192;
const frame_count_spare: u32 = 64;
const measurement_count_max: u32 = 64;
const plan_count_max: u32 = 16;
pub const size_unfit: u32 = std.math.maxInt(u32) - 1;
pub const size_unknown: u32 = std.math.maxInt(u32);
const task_count_spare: u32 = 256;

comptime {
    assert(@sizeOf(Task) <= 16);
    assert(@sizeOf(Frame) <= 96);
    assert(@sizeOf(Position) == 12);
    assert(size_unfit < size_unknown);
}

fn is_statement(kind: Kind) bool {
    assert(!kind.is_token());

    return switch (kind) {
        .assign_stmt,
        .block_stmt,
        .branch_stmt,
        .decl_stmt,
        .defer_stmt,
        .empty_stmt,
        .expr_stmt,
        .for_stmt,
        .go_stmt,
        .if_stmt,
        .inc_dec_stmt,
        .labeled_stmt,
        .range_stmt,
        .return_stmt,
        .select_stmt,
        .send_stmt,
        .switch_stmt,
        .type_switch_stmt,
        => true,
        else => false,
    };
}

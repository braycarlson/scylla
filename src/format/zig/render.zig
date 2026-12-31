const std = @import("std");
const assert = std.debug.assert;
const Array = @import("array.zig").Array;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Codes = @import("codes.zig").Codes;
const Input = @import("../zig.zig").Input;
const Kind = @import("../zig.zig").Kind;
const Probe = @import("stream.zig").Probe;
const Quote = @import("identifier.zig").Quote;
const Stream = @import("stream.zig").Stream;
const array = @import("array.zig");
const assembly = @import("assembly.zig");
const control = @import("control.zig");
const declaration = @import("declaration.zig");
const expression = @import("expression.zig");
const identifier_written = @import("identifier.zig").identifier_written;
const pointer = @import("pointer.zig");

pub const Renderer = struct {
    arrays: ArrayType(Array),
    codes: Codes,
    joined: ?u32,
    steps: ArrayType(Step),
    steps_floor: u32,
    stream: Stream,
    widths: ArrayType(u32),

    pub fn init(gpa: std.mem.Allocator, element_count_max: u32) std.mem.Allocator.Error!Renderer {
        assert(element_count_max > 0);
        assert(element_count_max < std.math.maxInt(u32) / 4);

        var arrays = try ArrayType(Array).init(gpa, element_count_max / 4 + 1);
        errdefer arrays.deinit(gpa);

        var codes = try Codes.init(gpa, element_count_max);
        errdefer codes.deinit(gpa);

        var steps = try ArrayType(Step).init(gpa, element_count_max * 2 + step_batch_max);
        errdefer steps.deinit(gpa);

        var stream = try Stream.init(gpa, element_count_max + 1);
        errdefer stream.deinit(gpa);

        const widths = try ArrayType(u32).init(gpa, element_count_max * 2);

        return .{
            .arrays = arrays,
            .codes = codes,
            .joined = null,
            .steps = steps,
            .steps_floor = 0,
            .stream = stream,
            .widths = widths,
        };
    }

    pub fn deinit(renderer: *Renderer, gpa: std.mem.Allocator) void {
        assert(renderer.steps.count() <= renderer.steps.capacity());
        assert(renderer.widths.count() <= renderer.widths.capacity());

        renderer.widths.deinit(gpa);
        renderer.stream.deinit(gpa);
        renderer.steps.deinit(gpa);
        renderer.codes.deinit(gpa);
        renderer.arrays.deinit(gpa);
        renderer.* = undefined;
    }

    pub fn render(renderer: *Renderer, input: *const Input, out: *Buffer) error{Overflow}!void {
        assert(input.tree.count() > 0);
        assert(input.outcome == .complete);

        try renderer.codes.build(input);

        renderer.arrays.clear();
        renderer.joined = null;
        renderer.steps.clear();
        renderer.steps_floor = 0;
        renderer.stream.reset(&input.options, out);
        renderer.widths.clear();

        const codes = &renderer.codes;

        _ = try renderer.comments(.{ .end = codes.at(0).start, .start = 0 });

        if (codes.is_container_doc(0)) try declaration.container_docs_render(renderer, 0);

        if (renderer.child_first(0)) |member| {
            try renderer.then(&.{
                if (is_member(renderer.kind(member)))
                    .{
                        .at = @backingInt(declaration.container_of(renderer, .{
                            .container = 0,
                            .member = member,
                        })),
                        .kind = .members,
                        .node = member,
                        .space = .newline,
                    }
                else
                    .{ .kind = .expression, .node = member, .space = .newline },
            });
        }

        try renderer.drive();

        const disabled = renderer.stream.disabled orelse return;

        try renderer.stream.write_source(input.source[disabled..]);
    }

    fn drive(renderer: *Renderer) error{Overflow}!void {
        assert(renderer.steps_floor == 0);
        assert(renderer.stream.probe == null);

        for (0..step_count_max) |_| {
            const step = renderer.steps.pop() orelse return;

            if (!renderer.is_within_joined()) renderer.joined = null;

            try renderer.advance(&step);

            const probe = renderer.stream.probe orelse continue;
            if (probe.broken) renderer.steps.truncate(renderer.steps_floor);
        }

        return error.Overflow;
    }

    fn advance(renderer: *Renderer, step: *const Step) error{Overflow}!void {
        assert(step.node < renderer.codes.input.tree.count());
        assert(step.at < std.math.maxInt(u32));

        const stream = &renderer.stream;

        switch (step.kind) {
            .argument => try expression.argument_render(renderer, step),
            .arguments => try expression.call_render(renderer, step),
            .array_cell => try array.cell_render(renderer, step),
            .array_column => try array.column_render(renderer, step),
            .array_element => try array.element_measure(renderer),
            .array_inline => try array.inline_render(renderer, step),
            .array_measured => try array.element_measured(renderer),
            .array_open => try array.open_render(renderer, step),
            .array_padding => try stream.padding(step.at),
            .array_rest => try array.rest_render(renderer, step),
            .array_section => try array.section_start(renderer),
            .array_type_probed => try expression.array_type_probed(renderer, step),
            .assembly_colon => try assembly.colon_render(renderer, step),
            .assembly_operand => try assembly.operand_render(renderer, step),
            .close => {
                stream.dedent();
                try renderer.token(step.at, step.space);
            },
            .container_body => try declaration.container_body_render(renderer, step),
            .dedent => stream.dedent(),
            .delta => stream.delta_set(step.at),
            .destructure_target => try expression.destructure_target_render(renderer, step),
            .else_tail => try control.else_render(renderer, step),
            .expression => try expression.expression_render(renderer, step.node, step.space),
            .expressions => try expression.expressions_render(renderer, step),
            .field_tail => try expression.field_tail_render(renderer, step),
            .field_value => try declaration.field_value_render(renderer, step),
            .for_tail => try control.for_tail_render(renderer, step),
            .indent_last_forced => stream.indent_last_forced(),
            .index => try expression.index_render(renderer, step),
            .index_probed => try expression.index_probed(renderer, step),
            .initializer_body => try expression.initializer_body_render(renderer, step),
            .initializer_field => try expression.initializer_field_render(renderer, step),
            .member => try declaration.member_render(renderer, step),
            .members => try declaration.members_render(renderer, step),
            .name => try renderer.name(step.at, step.space, step.quote),
            .newline_extra => try renderer.newline_extra(step.at),
            .operation_tail => try expression.operation_tail_render(renderer, step),
            .parameter => try declaration.parameter_render(renderer, step),
            .paren_close => try stream.write(")"),
            .pointer_tail => try pointer.tail_render(renderer, step),
            .prong => try control.prong_render(renderer, step),
            .proto_tail => try declaration.proto_tail_render(renderer, step),
            .qualifier => try pointer.qualifier_render(renderer, step),
            .slice_tail => try expression.slice_tail_render(renderer, step),
            .space_after => try renderer.spaced(step.at, step.space),
            .space_pop => stream.space_pop(),
            .statement => try expression.statement_render(renderer, step),
            .switch_body => try control.switch_body_render(renderer, step),
            .then_else => try control.then_render(renderer, step),
            .token => try renderer.token(step.at, step.space),
            .while_tail => try control.while_tail_render(renderer, step),
        }
    }

    fn comment_render(
        renderer: *Renderer,
        gap: Range,
        cursor: u32,
    ) error{Overflow}!u32 {
        assert(gap.start <= cursor);
        assert(cursor <= gap.end);
        assert(gap.end <= renderer.codes.input.source.len);

        if (cursor == gap.end) return cursor;

        const stream = &renderer.stream;
        const source = renderer.codes.input.source;
        const offset = std.mem.find(u8, source[cursor..gap.end], "//") orelse return cursor;
        const start: u32 = cursor + @as(u32, @intCast(offset));
        const newline = std.mem.findScalarPos(u8, source[0..gap.end], start, '\n');
        const line = source[start .. newline orelse source.len];
        const trimmed = std.mem.trimEnd(u8, line, &std.ascii.whitespace);

        if (cursor != 0) {
            const lines = std.mem.countScalar(u8, source[cursor..start], '\n');
            const leads = cursor == gap.start;
            const parted = leads and lines >= 2;
            const trails = leads and !stream.line_empty;

            if (parted) {
                try stream.newline();
                try stream.newline();
            } else if (lines > 0) {
                try stream.newline();
            } else if (trails) {
                try stream.write(" ");
            } else {
                assert(lines == 0);
            }
        }

        const next: u32 = if (newline) |held| @intCast(held + 1) else gap.end;

        assert(next > cursor);
        const content = pragma(trimmed);

        if (stream.disabled) |disabled| {
            if (std.mem.eql(u8, content, format_on)) {
                try stream.write_source(source[disabled..start]);
                try stream.write_line_raw("// " ++ format_on);
                return next;
            }
        } else if (std.mem.eql(u8, content, format_off)) {
            try stream.write("// " ++ format_off);
            try stream.newline();

            stream.disabled = next;
            return next;
        } else {
            assert(content.len <= trimmed.len);
        }

        try stream.write(trimmed);
        try stream.newline();
        return next;
    }

    pub fn child_first(renderer: *const Renderer, node: u32) ?u32 {
        assert(node < renderer.codes.input.tree.count());

        return renderer.codes.input.tree.child_first_of(node);
    }

    pub fn child_last(renderer: *const Renderer, node: u32) ?u32 {
        assert(node < renderer.codes.input.tree.count());

        var held = renderer.child_first(node) orelse return null;

        for (0..renderer.codes.input.tree.count()) |_| {
            held = renderer.sibling(held) orelse return held;
        }

        unreachable;
    }

    pub fn comments(renderer: *Renderer, gap: Range) error{Overflow}!bool {
        const source = renderer.codes.input.source;

        assert(gap.start <= gap.end);
        assert(gap.end <= source.len);

        if (gap.start == gap.end) return false;

        if (renderer.stream.probe != null) {
            const commented = std.mem.find(u8, source[gap.start..gap.end], "//") != null;
            if (commented) try renderer.stream.newline();
            return commented;
        }

        var cursor = gap.start;

        for (gap.start..gap.end + 1) |_| {
            const next = try renderer.comment_render(gap, cursor);
            if (next == cursor) break;

            cursor = next;
        }

        if (cursor == gap.start) return false;

        const lines = std.mem.countScalar(u8, source[cursor - 1 .. gap.end], '\n');
        const parted = lines >= 2 and gap.end != source.len;

        if (parted) try renderer.stream.newline();
        return true;
    }

    pub fn is_joined(renderer: *const Renderer) bool {
        assert(renderer.steps.count() <= renderer.steps.capacity());
        assert(renderer.steps_floor <= renderer.steps.count());

        if (renderer.stream.probe != null) return true;
        return renderer.is_within_joined();
    }

    fn is_within_joined(renderer: *const Renderer) bool {
        const floor = renderer.joined orelse return false;

        assert(floor > 0);
        assert(floor <= renderer.steps.capacity());

        return renderer.steps.count() >= floor;
    }

    pub fn kind(renderer: *const Renderer, node: u32) Kind {
        assert(node < renderer.codes.input.tree.count());

        return renderer.codes.input.tree.kind_at(node);
    }

    pub fn name(
        renderer: *Renderer,
        index: u32,
        space: Space,
        quote: Quote,
    ) error{Overflow}!void {
        assert(index + 1 < renderer.codes.items.count());
        assert(@backingInt(quote) <= @backingInt(Quote.preserve_when_shadowing));

        try identifier_written(&renderer.stream, renderer.codes.text(index), quote);
        try renderer.spaced(index, space);
    }

    pub fn newline_extra(renderer: *Renderer, index: u32) error{Overflow}!void {
        assert(index < renderer.codes.items.count());

        const codes = &renderer.codes;
        const start = codes.at(index).start;

        assert(start <= codes.input.source.len);

        if (start == 0) return;

        const end_prior = if (index == 0) 0 else codes.at(index - 1).end;

        if (index > 0) {
            if (codes.has_comment(.{ .from = index - 1, .to = index })) return;
            if (codes.is_item_doc_at(index - 1)) return;
        } else if (codes.at(0).comment_count > 0) {
            return;
        } else {
            assert(end_prior == 0);
        }

        const lines = std.mem.countScalar(u8, codes.input.source[end_prior..start], '\n');

        if (lines >= 2) try renderer.stream.newline();
    }

    pub fn probe_end(renderer: *Renderer) Probe {
        assert(renderer.stream.probe != null);
        assert(renderer.steps.count() + 1 == renderer.steps_floor);

        renderer.steps_floor = 0;

        return renderer.stream.probe_end();
    }

    pub fn probe_start(renderer: *Renderer, steps: []const Step) error{Overflow}!void {
        assert(steps.len > 0);
        assert(renderer.stream.probe != null);

        renderer.steps_floor = renderer.steps.count();

        try renderer.then(steps);
    }

    pub fn sibling(renderer: *const Renderer, node: u32) ?u32 {
        assert(node < renderer.codes.input.tree.count());

        return renderer.codes.input.tree.sibling_next_of(node);
    }

    pub fn spaced(renderer: *Renderer, index: u32, space: Space) error{Overflow}!void {
        assert(index + 1 < renderer.codes.items.count());
        assert(@backingInt(space) <= @backingInt(Space.skip));

        const stream = &renderer.stream;
        const space_next = try renderer.spaced_once(index, space);

        if (space_next != .skip) {
            assert(space_next != .comma);
            assert(space_next != .semicolon);

            try stream.write(renderer.codes.text(index + 1));

            const rest = try renderer.spaced_once(index + 1, space_next);

            assert(rest == .skip);
        }

        stream.space_mode_end();
    }

    fn spaced_once(renderer: *Renderer, index: u32, space: Space) error{Overflow}!Space {
        const codes = &renderer.codes;
        const stream = &renderer.stream;

        assert(index + 1 < codes.items.count());
        assert(codes.at(index).end <= codes.at(index + 1).start);

        if (space == .skip) return .skip;

        const kind_next = codes.kind_at(index + 1);

        if (space == .comma) {
            if (kind_next != .comma) try stream.write(",");

            stream.space_mode_start(.comma);
        }

        if (space == .semicolon) stream.space_mode_start(.semicolon);

        const commented = if (codes.has_comment(.{ .from = index, .to = index + 1 }))
            try renderer.comments(.{
                .end = codes.at(index + 1).start,
                .start = codes.at(index).end,
            })
        else
            false;

        const consumed: ?Kind = switch (space) {
            .comma, .comma_maybe_space, .comma_space => .comma,
            .semicolon => .semicolon,
            .maybe_space, .newline, .none, .skip, .space => null,
        };

        if (kind_next == consumed) {
            return switch (space) {
                .comma, .semicolon => .newline,
                .comma_maybe_space => .maybe_space,
                .comma_space => .space,
                .maybe_space, .newline, .none, .skip, .space => unreachable,
            };
        }

        if (commented) return .skip;

        switch (space) {
            .comma, .newline, .semicolon => try stream.newline(),
            .comma_maybe_space, .comma_space, .space => try stream.write(" "),
            .maybe_space => if (kind_next != .text_line) try stream.write(" "),
            .none, .skip => {},
        }

        return .skip;
    }

    pub fn step_count(renderer: *const Renderer) u32 {
        assert(renderer.steps.count() >= renderer.steps_floor);
        assert(renderer.steps.count() <= renderer.steps.capacity());

        return renderer.steps.count();
    }

    pub fn then(renderer: *Renderer, steps: []const Step) error{Overflow}!void {
        assert(steps.len > 0);
        assert(steps.len <= step_batch_max);

        for (0..steps.len) |position| {
            try renderer.steps.pushed(steps[steps.len - 1 - position]);
        }
    }

    pub fn token(renderer: *Renderer, index: u32, space: Space) error{Overflow}!void {
        assert(index + 1 < renderer.codes.items.count());
        assert(@backingInt(space) <= @backingInt(Space.skip));

        try renderer.stream.write(renderer.codes.text(index));
        try renderer.spaced(index, space);
    }

    pub fn value_space(renderer: *const Renderer, operator: u32) Space {
        const codes = &renderer.codes;

        assert(operator + 1 < codes.items.count());
        assert(codes.kind_at(operator) != .text_line);

        if (codes.kind_at(operator + 1) == .text_line) return .newline;
        if (codes.on_one_line(.{ .from = operator, .to = operator + 1 })) return .space;
        return .newline;
    }
};

pub const Space = enum {
    comma,
    comma_maybe_space,
    comma_space,
    maybe_space,
    newline,
    none,
    semicolon,
    space,
    skip,
};

pub const Step = struct {
    at: u32 = 0,
    kind: StepKind,
    node: u32 = 0,
    quote: Quote = .eagerly_unquote,
    space: Space = .none,
};

pub const StepKind = enum(u8) {
    argument,
    arguments,
    array_cell,
    array_column,
    array_element,
    array_inline,
    array_measured,
    array_open,
    array_padding,
    array_rest,
    array_section,
    array_type_probed,
    assembly_colon,
    assembly_operand,
    close,
    container_body,
    dedent,
    delta,
    destructure_target,
    else_tail,
    expression,
    expressions,
    field_tail,
    field_value,
    for_tail,
    indent_last_forced,
    index,
    index_probed,
    initializer_body,
    initializer_field,
    member,
    members,
    name,
    newline_extra,
    operation_tail,
    parameter,
    paren_close,
    pointer_tail,
    prong,
    proto_tail,
    qualifier,
    slice_tail,
    space_after,
    space_pop,
    statement,
    switch_body,
    then_else,
    token,
    while_tail,
};

pub const Range = struct {
    end: u32,
    start: u32,
};

pub const child_count_max: u32 = 1 << 24;
pub const format_off = "zig fmt: off";
pub const format_on = "zig fmt: on";
pub const step_batch_max: u32 = 32;
const step_count_max: u64 = 1 << 40;

pub fn is_member(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .@"comptime", .container_field, .fn_decl, .fn_proto, .test_decl, .var_decl => true,
        else => false,
    };
}

pub fn pragma(comment: []const u8) []const u8 {
    assert(std.mem.startsWith(u8, comment, "//"));
    assert(comment.len <= std.math.maxInt(u32));

    return std.mem.trimStart(u8, comment[2..], &std.ascii.whitespace);
}

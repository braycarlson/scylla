const std = @import("std");
const assert = std.debug.assert;
const Codes = @import("codes.zig").Codes;
const Gap = @import("codes.zig").Gap;
const Range = @import("render.zig").Range;
const Renderer = @import("render.zig").Renderer;
const Space = @import("render.zig").Space;
const Step = @import("render.zig").Step;
const child_count_max = @import("render.zig").child_count_max;
const format_off = @import("render.zig").format_off;
const format_on = @import("render.zig").format_on;
const pragma = @import("render.zig").pragma;

pub const Array = struct {
    close: u32,
    column: u32,
    column_count: u32,
    current: u32,
    disabled: bool,
    element_count: u32,
    element_first: u32,
    is_first_line: bool,
    line_count: u32,
    section_count: u32,
    section_first: ?u32,
    space: Space,
    width_start: u32,
};

pub fn array_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(node > 0);

    const open: Step = .{ .kind = .array_open, .node = node, .space = space };

    if (renderer.kind(node) == .array_init) {
        const type_of = renderer.child_first(node).?;

        return renderer.then(&.{ .{ .kind = .expression, .node = type_of }, open });
    }

    assert(renderer.kind(node) == .array_init_dot);

    try renderer.token(renderer.codes.first(node), .none);
    try renderer.then(&.{open});
}

pub fn open_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const first = element_first_of(renderer, step.node);
    const open = codes.first(first) - 1;
    const close = codes.last(step.node);

    assert(codes.kind_at(open) == .brace_open);
    assert(codes.kind_at(close) == .brace_close);

    if (!is_spread(renderer, step.node)) {
        if (renderer.sibling(first) == null) return single_render(renderer, step, first);

        try renderer.token(open, .space);

        return renderer.then(&.{
            .{ .kind = .array_inline, .node = first },
            .{ .at = close, .kind = .token, .space = step.space },
        });
    }

    if (renderer.stream.probe != null) return renderer.stream.newline();

    try renderer.stream.indent(.normal);
    try renderer.token(open, .newline);
    try renderer.stream.space_push(.comma);

    try renderer.arrays.pushed(.{
        .close = close,
        .column = 0,
        .column_count = 0,
        .current = first,
        .disabled = false,
        .element_count = element_count_of(renderer, first),
        .element_first = first,
        .is_first_line = true,
        .line_count = 0,
        .section_count = 0,
        .section_first = first,
        .space = step.space,
        .width_start = renderer.widths.count(),
    });

    try renderer.then(&.{.{ .kind = .array_section }});
}

fn single_render(renderer: *Renderer, step: *const Step, element: u32) error{Overflow}!void {
    assert(element > step.node);
    assert(renderer.sibling(element) == null);

    try renderer.token(renderer.codes.first(element) - 1, .none);
    try renderer.then(&.{
        .{ .kind = .expression, .node = element },
        .{ .at = renderer.codes.last(step.node), .kind = .token, .space = step.space },
    });
}

fn element_count_of(renderer: *const Renderer, first: u32) u32 {
    assert(first > 0);
    assert(renderer.arrays.count() <= renderer.arrays.capacity());

    var count: u32 = 0;
    var held: ?u32 = first;

    for (0..child_count_max) |_| {
        const node = held orelse break;

        count += 1;
        held = renderer.sibling(node);
    }

    assert(count > 0);

    return count;
}

pub fn inline_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(step.node > 0);
    assert(renderer.codes.kind_at(renderer.codes.last(step.node) + 1) != .text_line);

    if (renderer.sibling(step.node)) |next| {
        try renderer.then(&.{.{ .kind = .array_inline, .node = next }});
    }

    try renderer.then(&.{.{ .kind = .expression, .node = step.node, .space = .comma_space }});
}

fn frame_of(renderer: *Renderer) *Array {
    const count = renderer.arrays.count();

    assert(count > 0);
    assert(count <= renderer.arrays.capacity());

    return &renderer.arrays.slice()[count - 1];
}

pub fn section_start(renderer: *Renderer) error{Overflow}!void {
    const frame = frame_of(renderer);
    const stream = &renderer.stream;

    assert(stream.probe == null);
    assert(renderer.widths.count() >= frame.width_start);

    renderer.widths.truncate(frame.width_start);

    const first = frame.section_first orelse {
        const held = renderer.arrays.pop().?;

        stream.space_pop();
        stream.dedent();
        return renderer.token(held.close, held.space);
    };

    frame.column = 0;
    frame.column_count = 0;
    frame.current = first;
    frame.disabled = stream.disabled != null;
    frame.is_first_line = true;
    frame.line_count = 0;
    frame.section_count = 0;

    try element_measure(renderer);
}

pub fn element_measure(renderer: *Renderer) error{Overflow}!void {
    const codes = &renderer.codes;

    assert(renderer.stream.probe == null);
    assert(renderer.arrays.count() > 0);

    for (0..child_count_max) |_| {
        const frame = frame_of(renderer);
        const node = frame.current;
        const last = element_last(renderer, node);
        const uncounted = frame.column_count == 0;
        const alone = uncounted and is_line_end(renderer, frame, node);

        const own_line = if (alone)
            false
        else if (frame.disabled)
            true
        else {
            renderer.stream.probe_start(.fresh);

            const separated = last > codes.last(node);

            try renderer.then(&.{.{ .kind = .array_measured }});
            return renderer.probe_start(&.{.{
                .kind = .expression,
                .node = node,
                .space = if (separated) .none else .skip,
            }});
        };

        if (own_line) {
            if (frame.column_count >= 2) {
                frame.disabled = disabled_between(
                    codes,
                    .{ .from = codes.first(node), .to = last + 1 },
                    frame.disabled,
                );
            }
        }

        const more = try line_end(renderer, own_line);
        if (!more) return;
    }

    unreachable;
}

pub fn element_measured(renderer: *Renderer) error{Overflow}!void {
    const frame = frame_of(renderer);
    const node = frame.current;
    const last = element_last(renderer, node);
    const probe = renderer.probe_end();
    const own_line = probe.broken or !probe.aligned;

    assert(!frame.disabled);

    frame.disabled = disabled_measured(renderer, .{ .last = last, .node = node });

    if (!own_line) {
        assert(probe.width > 0);

        try renderer.widths.pushed(probe.width);

        frame.line_count += 1;
        frame.column_count += @intFromBool(frame.is_first_line);
        frame.section_count += 1;

        if (!is_line_end(renderer, frame, node)) {
            frame.current = renderer.sibling(node).?;
            return element_measure(renderer);
        }
    }

    const more = try line_end(renderer, own_line);

    if (more) try element_measure(renderer);
}

fn element_last(renderer: *const Renderer, node: u32) u32 {
    assert(node > 0);

    const last = renderer.codes.last(node);

    assert(last + 1 < renderer.codes.items.count());

    return last + @intFromBool(renderer.codes.kind_at(last + 1) == .comma);
}

fn is_line_end(renderer: *const Renderer, frame: *const Array, node: u32) bool {
    assert(node >= frame.element_first);

    const last = element_last(renderer, node);

    assert(last < frame.close);

    if (last + 1 == frame.close) return true;
    return !renderer.codes.on_one_line(.{ .from = last, .to = last + 1 });
}

fn disabled_between(codes: *const Codes, gap: Gap, disabled: bool) bool {
    assert(gap.from < gap.to);
    assert(gap.to < codes.items.count());

    var held = disabled;
    var start = codes.at(gap.from).start;

    if (!codes.has_comment(gap)) return held;

    for (gap.from + 1..gap.to) |index| {
        const code = codes.at(@intCast(index));
        const end = codes.at(@intCast(index + 1)).start;

        held = disabled_past(codes, .{ .end = end, .start = start + code.end - code.start }, held);
        start = end;
    }

    return held;
}

fn disabled_measured(renderer: *const Renderer, options: struct { last: u32, node: u32 }) bool {
    assert(options.node > 0);
    assert(options.last < renderer.codes.items.count());

    const codes = &renderer.codes;
    const tree = codes.input.tree;
    var held = false;
    var index = codes.first(options.node);

    assert(index <= options.last);

    if (!codes.has_comment(.{ .from = index, .to = options.last + 1 })) return held;

    for (options.node..tree.count()) |position| {
        const inner: u32 = @intCast(position);
        if (codes.first(inner) > options.last) break;
        if (codes.first(inner) < index) continue;
        if (!is_array(renderer, inner)) continue;
        if (!is_spread(renderer, inner)) continue;

        const close = codes.last(inner);
        const open = codes.first(element_first_of(renderer, inner)) - 1;

        held = disabled_gaps(codes, .{ .from = index, .to = open }, held);
        held = disabled_between(codes, .{ .from = open, .to = close }, held);
        index = close + 1;
    }

    return disabled_gaps(codes, .{ .from = index, .to = options.last + 1 }, held);
}

fn disabled_gaps(codes: *const Codes, gap: Gap, disabled: bool) bool {
    var held = disabled;

    assert(gap.from <= gap.to);
    assert(gap.to < codes.items.count());

    if (!codes.has_comment(gap)) return held;

    for (gap.from..gap.to) |index| {
        const position: u32 = @intCast(index);

        held = disabled_past(
            codes,
            .{ .end = codes.at(position + 1).start, .start = codes.at(position).end },
            held,
        );
    }

    return held;
}

fn disabled_past(codes: *const Codes, range: Range, disabled: bool) bool {
    assert(range.start <= range.end);

    const source = codes.input.source;
    var held = disabled;
    var cursor = range.start;

    assert(range.end <= source.len);

    for (range.start..range.end) |_| {
        const offset = std.mem.find(u8, source[cursor..range.end], "//") orelse break;
        const start = cursor + offset;
        const end = std.mem.findScalarPos(u8, source[0..range.end], start, '\n') orelse range.end;
        const content = pragma(std.mem.trimEnd(u8, source[start..end], &std.ascii.whitespace));

        if (std.mem.eql(u8, content, format_on)) {
            held = false;
        } else if (std.mem.eql(u8, content, format_off)) {
            held = true;
        } else {
            assert(content.len <= end - start);
        }

        cursor = @intCast(@min(end + 1, range.end));
    }

    return held;
}

fn is_array(renderer: *const Renderer, node: u32) bool {
    assert(node > 0);

    const kind = renderer.kind(node);

    assert(kind.is_node());

    return kind == .array_init or kind == .array_init_dot;
}

fn is_spread(renderer: *const Renderer, node: u32) bool {
    assert(is_array(renderer, node));

    const codes = &renderer.codes;
    const first = element_first_of(renderer, node);
    const close = codes.last(node);
    const gap: Gap = .{ .from = codes.first(first) - 1, .to = close };
    const lined = codes.kind_at(gap.from + 1) == .text_line;
    const tight = renderer.sibling(first) == null and !lined;

    assert(codes.kind_at(gap.from) == .brace_open);

    if (tight) {
        if (!codes.has_anything(.{ .from = codes.last(first), .to = close })) return false;
    }

    if (codes.kind_at(close - 1) == .comma) return true;
    return codes.has_comment(gap) or codes.has_text_line(gap);
}

fn element_first_of(renderer: *const Renderer, node: u32) u32 {
    assert(is_array(renderer, node));

    const head = renderer.child_first(node).?;

    assert(head > node);

    return if (renderer.kind(node) == .array_init) renderer.sibling(head).? else head;
}

fn line_end(renderer: *Renderer, own_line: bool) error{Overflow}!bool {
    const codes = &renderer.codes;
    const frame = frame_of(renderer);
    const node = frame.current;
    const last = element_last(renderer, node);
    const single = frame.column_count <= 1 and frame.is_first_line;

    assert(renderer.stream.probe == null);
    assert(last < frame.close);

    if (single) {
        try columns_single(renderer);
        return false;
    }

    const holds = !own_line or frame.section_count == 0;

    frame.is_first_line = frame.is_first_line and holds;

    const trails = !frame.is_first_line and codes.has_trailing_comment(last);

    if (trails) {
        if (own_line) frame.line_count = 0;

        frame.section_count -= frame.line_count;

        renderer.widths.truncate(renderer.widths.count() - frame.line_count);

        try section_render(renderer);
        return false;
    }

    if (own_line) {
        try renderer.widths.pushed(0);

        frame.section_count += 1;
    }

    const next = renderer.sibling(node) orelse {
        try section_render(renderer);
        return false;
    };

    frame.current = next;
    frame.is_first_line = false;
    frame.line_count = 0;
    return true;
}

fn columns_single(renderer: *Renderer) error{Overflow}!void {
    const codes = &renderer.codes;
    const frame = frame_of(renderer);
    const first = frame.section_first.?;
    var count: u32 = 1;
    var line_count: u32 = 0;
    var node = renderer.sibling(first);

    assert(frame.is_first_line);
    assert(frame.column_count <= 1);

    renderer.widths.truncate(frame.width_start);

    for (0..child_count_max) |_| {
        const held = node orelse {
            line_count = 0;
            break;
        };

        const last = element_last(renderer, held);

        if (codes.on_one_line(.{ .from = last, .to = last + 1 })) {
            line_count += 1;
        } else if (codes.has_trailing_comment(last)) {
            count -= line_count;
            break;
        } else {
            line_count = 0;
        }

        count += 1;
        node = renderer.sibling(held);
    }

    assert(count > 0);

    try renderer.then(&.{
        .{ .at = count, .kind = .array_column, .node = first },
        .{ .at = line_count, .kind = .array_rest },
    });
}

pub fn column_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const frame = frame_of(renderer);
    const next = renderer.sibling(step.node);

    assert(step.at > 0);
    assert(step.node >= frame.element_first);

    if (step.node != frame.element_first) {
        try renderer.newline_extra(renderer.codes.first(step.node));
    }

    if (step.at > 1) {
        try renderer.then(&.{.{ .at = step.at - 1, .kind = .array_column, .node = next.? }});
    } else {
        frame.section_first = next;
    }

    try renderer.then(&.{.{ .kind = .expression, .node = step.node, .space = .comma }});
}

pub fn rest_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const frame = frame_of(renderer);

    assert(renderer.widths.count() == frame.width_start);
    assert(renderer.stream.probe == null);

    if (step.at == 0) return section_start(renderer);

    frame.column_count = 1;
    frame.current = frame.section_first.?;
    frame.disabled = renderer.stream.disabled != null;
    frame.is_first_line = false;
    frame.line_count = 0;
    frame.section_count = 0;

    try element_measure(renderer);
}

fn section_render(renderer: *Renderer) error{Overflow}!void {
    const codes = &renderer.codes;
    const frame = frame_of(renderer);
    const first = frame.section_first.?;
    const count = frame.section_count;
    const joined = codes.on_one_line(.{ .from = frame.close - 1, .to = frame.close });
    const trailing = codes.kind_at(frame.close - 1) == .comma and joined;
    const whole = frame.column_count == frame.element_count and trailing;
    const single = frame.column_count == 1 or whole;

    assert(frame.column_count > 0);
    assert(renderer.widths.count() - frame.width_start == count);

    try renderer.then(&.{.{ .kind = .array_section }});

    if (single) {
        renderer.widths.truncate(frame.width_start);

        if (count == 0) return;

        return renderer.then(&.{.{ .at = count, .kind = .array_column, .node = first }});
    }

    assert(count >= frame.column_count);

    try widths_fill(renderer);

    frame.column = 0;

    try renderer.then(&.{.{ .at = 0, .kind = .array_cell, .node = first }});
}

fn widths_fill(renderer: *Renderer) error{Overflow}!void {
    const frame = frame_of(renderer);
    const start = frame.width_start;
    const column_count = frame.column_count;
    const count = frame.section_count;

    assert(column_count >= 2);
    assert(renderer.widths.count() == start + count);

    for (0..column_count - 1) |column| {
        try renderer.widths.pushed(renderer.widths.get(start + @as(u32, @intCast(column))));
    }

    const held = renderer.widths.slice()[start..];
    const cells = held[0..count];
    const columns = held[count..];

    assert(columns.len == column_count - 1);

    cells[column_count - 1] = 0;

    var column: u32 = 0;

    for (column_count..count) |index| {
        const width = cells[index];

        if (width == 0) {
            cells[index - 1] = 0;
            column = 0;
        } else if (column + 1 == column_count) {
            cells[index] = 0;
            column = 0;
        } else {
            columns[column] = @max(columns[column], width);
            column += 1;
        }
    }

    cells[count - 1] = 0;
}

pub fn cell_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const frame = frame_of(renderer);
    const next = renderer.sibling(step.node);
    const width = renderer.widths.get(frame.width_start + step.at);
    const follows = frame.column == 0 and step.node != frame.element_first;

    assert(step.at < frame.section_count);
    assert(frame.column < frame.column_count);

    if (follows) try renderer.newline_extra(renderer.codes.first(step.node));

    if (step.at + 1 < frame.section_count) {
        try renderer.then(&.{.{ .at = step.at + 1, .kind = .array_cell, .node = next.? }});
    } else {
        frame.section_first = next;
    }

    if (width == 0) {
        frame.column = 0;

        return renderer.then(&.{
            .{ .kind = .expression, .node = step.node, .space = .comma },
        });
    }

    const column = frame.width_start + frame.section_count + frame.column;
    const padding = renderer.widths.get(column) - width;

    frame.column += 1;

    try renderer.then(&.{
        .{ .kind = .expression, .node = step.node, .space = .comma_space },
        .{ .at = padding, .kind = .array_padding },
    });
}

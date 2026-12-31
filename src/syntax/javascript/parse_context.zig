const std = @import("std");
const assert = std.debug.assert;
const Parser = @import("parse.zig").Parser;
const expression = @import("expression.zig");
const state_module = @import("parse_state.zig");
const Context = state_module.Context;
const FrameRange = state_module.FrameRange;
const Task = state_module.Task;
const task_count_max = state_module.task_count_max;

pub const Enclosure = packed struct(u16) {
    ambient: bool = false,
    arrow_parameter_awaits: bool = false,
    arrow_parameters: bool = false,
    await_banned: bool = false,
    awaits: bool = false,
    class: bool = false,
    padding: u6 = 0,
    scoped: bool = false,
    type_head: bool = false,
    yield_banned: bool = false,
    yields: bool = false,

    fn of(scope: ?Context) Enclosure {
        comptime assert(@sizeOf(Enclosure) == 2);

        const held = scope orelse return .{};

        assert(!held.top_level);

        return .{
            .await_banned = held.await_banned,
            .awaits = held.awaits,
            .scoped = true,
            .yield_banned = held.yield_banned,
            .yields = held.yields,
        };
    }

    pub fn within(inner: Enclosure, around: struct { outer: Enclosure }) Enclosure {
        const outer = around.outer;

        assert(inner.padding == 0);
        assert(outer.padding == 0);

        var result = if (inner.scoped) inner else outer;

        result.ambient = inner.ambient or outer.ambient;
        result.class = inner.class or outer.class;

        if (inner.scoped) return result;

        assert(!inner.type_head);

        if (inner.arrow_parameter_awaits) result.arrow_parameter_awaits = true;
        if (inner.arrow_parameters) result.arrow_parameters = true;

        return result;
    }
};

pub const plain_context: Context = .{
    .await_banned = false,
    .awaits = false,
    .yield_banned = false,
    .yields = false,
};

const module_context: Context = .{
    .await_banned = true,
    .awaits = true,
    .yield_banned = false,
    .yields = false,
};

pub fn context_here(parser: *Parser) Context {
    assert(parser.task_count <= task_count_max);
    assert(parser.frame_count <= expression.depth_max);

    return context_of(parser, enclosure_here(parser));
}

pub fn forget_from(parser: *Parser, depth: u32) void {
    assert(depth <= task_count_max);
    assert(depth <= parser.task_count);

    parser.enclosures_kept = @min(parser.enclosures_kept, depth -| 2);
}

fn context_of(parser: *const Parser, held: Enclosure) Context {
    assert(held.padding == 0);
    assert(held.scoped or !held.type_head);

    const default = if (parser.goal == .module) module_context else plain_context;

    var result: Context = if (held.scoped) .{
        .await_banned = held.await_banned,
        .awaits = held.awaits,
        .yield_banned = held.yield_banned,
        .yields = held.yields,
    } else default;

    if (held.arrow_parameters) {
        const released = !held.scoped and parser.typed();

        result.awaits = false;
        result.yields = false;

        if (released) result.await_banned = false;
    }

    if (!held.scoped) result.top_level = !held.arrow_parameters;

    if (!held.type_head) {
        if (held.arrow_parameter_awaits) {
            result.await_banned = true;
        } else if (parser.goal == .module) {
            const banned = result.top_level or !parser.typed();

            if (!held.ambient) result.await_banned = result.await_banned or banned;
        } else {}

        if (held.class) result.yield_banned = true;
    }

    return result;
}

pub fn enclosure_here(parser: *Parser) Enclosure {
    const count = parser.task_count;
    const settled = count -| 2;
    const kept = @min(parser.enclosures_kept, settled);

    assert(count <= task_count_max);
    assert(parser.enclosures[0] == Enclosure{});

    var depth = count;
    var frame_top = parser.frame_count;
    var result: Enclosure = .{};

    for (0..count - kept) |_| {
        depth -= 1;

        const held = enclosure_of(parser, depth, &frame_top);

        if (depth >= settled) {
            result = result.within(.{ .outer = held });
        } else {
            parser.enclosures[depth + 1] = held;
        }
    }

    assert(depth == kept);

    const outers = parser.enclosures[kept..settled];
    const inners = parser.enclosures[kept + 1 ..][0..outers.len];

    for (outers, inners) |outer, *inner| {
        inner.* = inner.within(.{ .outer = outer });
    }

    parser.enclosures_kept = @max(parser.enclosures_kept, settled);

    return result.within(.{ .outer = parser.enclosures[settled] });
}

pub fn enclosure_of(parser: *const Parser, depth: u32, frame_top: *u32) Enclosure {
    assert(depth < parser.task_count);
    assert(frame_top.* <= parser.frame_count);

    var plain: Enclosure = .of(plain_context);

    switch (parser.tasks[depth]) {
        .ambient_declaration => {
            plain.ambient = true;

            return plain;
        },
        .call_signature, .function_type => {
            plain.type_head = true;

            return plain;
        },
        .signature_member => |*state| {
            plain.type_head = true;

            return if (state.stage == .parameters) plain else .{};
        },
        .class => return .{ .class = true },
        .arrow_head => |*state| return switch (state.stage) {
            .start, .done => .{},
            else => .{ .arrow_parameter_awaits = state.awaits, .arrow_parameters = true },
        },
        .generic_arrow => |*state| return switch (state.stage) {
            .typed, .parameters => .{ .arrow_parameters = true },
            else => .{},
        },
        .expression => |*state| {
            if (state.stage == .start) return .{};

            const range: FrameRange = .{ .base = state.frames_base, .top = frame_top.* };

            frame_top.* = state.frames_base;

            return .of(arrow_context(parser, range));
        },
        else => {
            const child: ?*const Task = if (depth + 1 < parser.task_count)
                &parser.tasks[depth + 1]
            else
                null;

            return .of(task_scope(&parser.tasks[depth], child));
        },
    }
}

fn task_scope(task: *const Task, child: ?*const Task) ?Context {
    assert(task.* != .class);
    assert(task.* != .expression);

    switch (task.*) {
        .function_declaration => |*state| {
            if (child) |held| {
                const starting_head = held.* == .function_head and
                    held.function_head.stage == .start;
                if (starting_head) return null;
            }

            const body = state.stage == .done;

            return .{
                .await_banned = state.awaits,
                .awaits = body and state.awaits,
                .yield_banned = state.generator,
                .yields = body and state.generator,
            };
        },
        .function_expression => |*state| {
            const body = state.stage == .done;

            return .{
                .await_banned = state.awaits,
                .awaits = body and state.awaits,
                .yield_banned = state.generator,
                .yields = body and state.generator,
            };
        },
        .method_definition => |*state| return switch (state.stage) {
            .start, .keyed => null,
            .done => .{
                .await_banned = state.awaits,
                .awaits = state.awaits,
                .yield_banned = state.generator,
                .yields = state.generator,
            },
            else => .{
                .await_banned = state.awaits,
                .awaits = false,
                .yield_banned = state.generator,
                .yields = false,
            },
        },
        .class_member => |*state| return if (state.stage == .valued) plain_context else null,
        .enclosed => |*state| {
            if (state.kind != .class_static_block) return null;

            return .{
                .await_banned = true,
                .awaits = false,
                .yield_banned = false,
                .yields = false,
            };
        },
        .internal_module => |*state| return if (state.stage == .done) plain_context else null,
        .module_declaration => |*state| return if (state.stage == .done)
            plain_context
        else
            null,
        else => return null,
    }
}

fn arrow_context(parser: *const Parser, range: FrameRange) ?Context {
    assert(range.base <= range.top);
    assert(range.top <= parser.frame_count);

    if (range.top == range.base) return null;

    const index = parser.frames[range.top - 1].arrow orelse return null;
    if (index < range.base) return null;

    const frame = &parser.frames[index];

    assert(frame.variant == .arrow);

    return .{
        .await_banned = frame.awaits,
        .awaits = frame.awaits,
        .yield_banned = false,
        .yields = false,
    };
}

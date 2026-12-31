const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../../stdx.zig").bounded.Span;
const fault_module = @import("fault.zig");
const machine_module = @import("machine.zig");
const token_module = @import("token.zig");
const utf8 = @import("utf8.zig");
const Category = fault_module.Category;
const Fault = fault_module.Fault;
const Machine = machine_module.Machine;
const Token = token_module.Token;

pub const Message = struct {
    category: Category = .syntax,
    characters: [2]u21 = @splat(0),
    format: []const u8,
    name: []const u8 = "",
    numbers: [2]u32 = @splat(0),
    text: ?Span = null,
};

pub const Place = struct {
    anchor: ?u32 = null,
    column: i64,
    end: u32,
    first: ?u32 = null,
    line: u32,
    line_start: u32,
};

pub fn last(machine: *Machine, message: *const Message) void {
    assert(message.format.len > 0);

    const context = machine.context();

    assert(context.fill > context.base);

    token(machine, &machine.tokens[context.fill - 1], message);
}

pub fn next(machine: *Machine, message: *const Message) void {
    assert(message.format.len > 0);

    const context = machine.context();

    if (is_kept(machine)) return;

    const is_spent = context.mark == context.fill and !machine.fill();
    if (is_spent) return;

    token(machine, &machine.tokens[context.mark], message);
}

pub fn place(machine: *Machine, spot: *const Place, message: *const Message) void {
    assert(spot.line_start <= machine.source.len);

    const context = machine.context();

    assert(message.format.len > 0);

    if (is_kept(machine)) return;

    const estimated = @as(i64, spot.line_start) + @max(spot.column, 1) - 1;
    const first = if (spot.first) |offset| offset else estimated;
    const column = if (context.is_field) spot.column - context.column_base else spot.column;

    context.is_error = true;
    machine.fault = .{
        .anchor = spot.anchor,
        .category = message.category,
        .characters = message.characters,
        .column = column_of(machine, spot, column),
        .counts_bytes = !machine.counts_characters,
        .end = spot.end,
        .format = message.format,
        .is_field = context.is_field,
        .line = spot.line,
        .name = message.name,
        .numbers = message.numbers,
        .text = message.text,
        .width = @intCast(@max(@as(i64, spot.end) - first, 0)),
    };
}

pub fn span(
    machine: *Machine,
    bounds: struct { end: u32, first: u32 },
    message: *const Message,
) void {
    assert(message.format.len > 0);
    assert(bounds.first <= bounds.end);

    const start = &machine.tokens[bounds.first];

    place(
        machine,
        &.{
            .column = @as(i64, start.column) + 1,
            .end = machine.tokens[bounds.end].end,
            .first = start.start,
            .line = start.line,
            .line_start = machine.context().tokenizer.line_start_of(start.start),
        },
        message,
    );
}

pub fn starting_from(machine: *Machine, first: u32, message: *const Message) void {
    assert(first < machine.context().fill);
    assert(message.format.len > 0);

    const tokenizer = &machine.context().tokenizer;
    const start = &machine.tokens[first];

    assert(tokenizer.cursor >= start.start);

    place(
        machine,
        &.{
            .column = @as(i64, start.column) + 1,
            .end = @min(@max(tokenizer.cursor - 1, start.end), tokenizer.window.end),
            .first = start.start,
            .line = start.line,
            .line_start = tokenizer.line_start_of(start.start),
        },
        message,
    );
}

pub fn token(machine: *Machine, found: *const Token, message: *const Message) void {
    assert(message.format.len > 0);

    const tokenizer = &machine.context().tokenizer;

    if (found.column != Token.column_none) {
        return place(
            machine,
            &.{
                .column = @as(i64, found.column) + 1,
                .end = found.end,
                .first = found.start,
                .line = found.line,
                .line_start = tokenizer.line_start_of(found.start),
            },
            message,
        );
    }

    const start = if (!machine.version.at_least(.py310))
        tokenizer.buffer_start
    else if (tokenizer.cursor == tokenizer.buffer_start)
        tokenizer.cursor
    else
        tokenizer.line_start;

    place(
        machine,
        &.{
            .column = tokenizer.size_between(.{ .end = tokenizer.cursor, .start = start }),
            .end = @min(tokenizer.cursor, tokenizer.window.end),
            .line = found.line,
            .line_start = found.start,
        },
        message,
    );
}

pub fn unclosed(machine: *Machine) void {
    const tokenizer = &machine.context().tokenizer;

    assert(tokenizer.level > 0);

    const bracket = &tokenizer.brackets[tokenizer.level - 1];
    const line_start = tokenizer.line_start_of(bracket.start);

    place(
        machine,
        &.{
            .column = tokenizer.size_between(.{ .end = bracket.start, .start = line_start }) + 1,
            .end = bracket.start + 1,
            .line = bracket.line,
            .line_start = line_start,
        },
        &.{ .characters = .{ bracket.byte, 0 }, .format = "'%c' was never closed" },
    );
}

fn column_of(machine: *Machine, spot: *const Place, column: i64) u32 {
    assert(column <= std.math.maxInt(u32));

    if (column <= 0) return 0;
    if (!machine.counts_characters) return @intCast(column);

    const tokenizer = &machine.context().tokenizer;
    const line_end = tokenizer.line_end_of(spot.line_start);
    const line_stop = @min(line_end, tokenizer.window.end);
    const line_text = machine.source[@min(spot.line_start, line_stop)..line_stop];

    if (utf8.failure_in(line_text) != null) return column_replaced(machine, spot, column);

    const limit = tokenizer.size_between(.{ .end = line_end, .start = spot.line_start }) + 1;
    const has_bom = spot.line == 1 and machine.has_bom and !machine.version.at_least(.py312);
    const is_marked = has_bom and !machine.context().is_field;

    if (is_marked) {
        const wanted: u32 = @intCast(@min(column, @as(i64, limit) + fault_module.bom.len));

        if (wanted <= fault_module.bom.len) return 1;

        const past = 1 + characters_of(machine, .{
            .bytes = @intCast(wanted - fault_module.bom.len),
            .line_start = spot.line_start,
        });

        assert(past <= wanted);

        return past;
    }

    const bytes: u32 = @intCast(@min(column, limit));
    const excess: i64 = if (machine.version.at_least(.py310)) 0 else column - bytes;

    const characters = characters_of(machine, .{
        .bytes = bytes,
        .line_start = spot.line_start,
    }) + @as(u32, @intCast(excess));

    assert(characters <= column);

    return characters;
}

fn characters_of(machine: *Machine, bounds: struct { bytes: u32, line_start: u32 }) u32 {
    assert(bounds.line_start <= machine.source.len);
    assert(bounds.bytes <= std.math.maxInt(u32) - bounds.line_start);

    const window = machine.context().tokenizer.window;
    const end = bounds.line_start + bounds.bytes;

    if (bounds.line_start >= window.end) return bounds.bytes;

    const text = machine.source[bounds.line_start..@min(end, window.end)];
    const characters = fault_module.characters_in(text) + (end -| window.end);

    assert(characters <= bounds.bytes);

    return characters;
}

fn column_replaced(machine: *Machine, spot: *const Place, column: i64) u32 {
    assert(column > 0);
    assert(machine.counts_characters);

    const tokenizer = &machine.context().tokenizer;
    const window = tokenizer.window;
    const is_older = !machine.version.at_least(.py310);
    const is_file = machine.has_encoding and !is_older and !machine.context().is_field;
    const is_buffered = !is_file and (is_older or tokenizer.line <= spot.line);
    const line_start = if (is_buffered) tokenizer.line_start else spot.line_start;
    const has_buffer = is_buffered and !machine.version.at_least(.py312);
    const start = if (has_buffer) tokenizer.buffer_start else line_start;
    const end = tokenizer.line_end_of(line_start);
    const stop = @min(end, window.end);
    const text = machine.source[@min(start, stop)..stop];
    const is_shown = is_buffered or is_file;
    const shown = if (is_shown) text else std.mem.trimEnd(u8, text, "\r\n");
    const added = if (is_buffered) end - stop else 0;

    const has_bom = is_file and spot.line == 1 and machine.has_bom and
        !machine.version.at_least(.py312);

    const marked_size: u32 = if (has_bom) fault_module.bom.len else 0;
    const requested: u32 = @intCast(column);
    if (requested <= marked_size) return 1;

    const wanted = requested - marked_size;
    const replaced = utf8.replaced_in(shown, wanted);
    const excess = wanted -| (replaced.size + added);
    const past = @min(wanted -| replaced.size, added);
    const beyond = if (is_older) excess else @min(excess, 1);
    const characters = replaced.count + past + beyond + @intFromBool(has_bom);

    assert(characters >= 1);
    assert(characters <= requested);

    return characters;
}

fn is_kept(machine: *Machine) bool {
    const is_open = machine.fault == null or !machine.version.at_least(.py311);
    if (is_open) return false;

    return machine.context().is_error;
}

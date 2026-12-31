const std = @import("std");
const assert = std.debug.assert;
const Emitter = @import("../python.zig").Emitter;
const Run = @import("../python.zig").Run;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const opens_suite = @import("../python.zig").opens_suite;
const blank = @import("blank.zig");
const power = @import("power.zig");

const Note = struct {
    clause: Clause,
    column: u32,
    indent: u32,
    innermost: ?u32,
    outer: u32,

    fn body_level(note: *const Note, emitter: *const Emitter, position: u32) u32 {
        assert(note.outer < note.indent);
        assert(position < emitter.raw.len);

        const first = note.outer + 1;
        const sole = first == note.indent;

        if (sole) {
            if (note.innermost == null) return note.outer;
        }

        const column = note.column_at(emitter, first);
        const inside = note.column > column and !sole;
        const flat = note.level_at(.{ .column = column, .level = first });
        const level = if (inside) note.inner_level(emitter, position) else flat;

        assert(level >= note.outer);
        assert(level <= note.indent);

        return level;
    }

    fn column_at(note: *const Note, emitter: *const Emitter, level: u32) u32 {
        assert(level > note.outer);
        assert(level <= note.indent);

        if (level == note.indent) return note.innermost orelse 0;
        return emitter.columns[level - 1];
    }

    fn descended(note: *const Note, emitter: *const Emitter, first: u32) u32 {
        assert(first > note.outer);
        assert(first <= note.indent);

        var level = note.outer;

        for (first..note.indent + 1) |index| {
            const at: u32 = @intCast(index);
            const column = note.column_at(emitter, at);
            if (note.column < column) break;

            level = at;

            if (note.column == column) break;
        }

        assert(level >= note.outer);
        assert(level <= note.indent);

        return level;
    }

    fn follows_body(note: *const Note, emitter: *const Emitter, position: u32) bool {
        assert(note.outer < note.indent);
        assert(emitter.raw[position] == .comment);

        const next = power.significant_after(emitter, position) orelse return false;
        if (!emitter.continues(next)) return false;

        return switch (note.clause) {
            .alternate, .handler => false,
            .conditional, .none => true,
        };
    }

    fn leaves_clause(note: *const Note, emitter: *const Emitter, position: u32) bool {
        assert(note.outer < note.indent);
        assert(emitter.raw[position] == .comment);

        if (note.column >= note.outer_column(emitter)) return false;

        if (note.clause != .handler) return false;

        const next = power.significant_after(emitter, position) orelse return true;
        return emitter.raw[next] != .except_keyword;
    }

    fn level_of(note: *const Note, emitter: *const Emitter, position: u32) u32 {
        assert(note.outer < note.indent);
        assert(emitter.raw[position] == .comment);

        const prior = blank.significant_before(emitter, position);
        const terminated = if (prior) |at| emitter.raw[at] == .semicolon else false;
        if (terminated) return note.outer;

        const level = if (note.follows_body(emitter, position))
            note.body_level(emitter, position)
        else if (note.leaves_clause(emitter, position))
            note.outer
        else
            statement_level(emitter, note);

        assert(level >= note.outer);
        assert(level <= note.indent);

        return level;
    }

    fn inner_level(note: *const Note, emitter: *const Emitter, position: u32) u32 {
        assert(note.outer + 1 < note.indent);
        assert(emitter.raw[position] == .comment);

        const first = note.outer + 1;
        const level = note.descended(emitter, first + 1);
        const kept = level == note.outer and part_blank(emitter, position);

        assert(level <= note.indent);

        return if (kept) first else level;
    }

    fn level_at(note: *const Note, options: struct { column: u32, level: u32 }) u32 {
        assert(options.level == note.outer + 1);
        assert(options.column < std.math.maxInt(u32));

        return if (note.column < options.column) note.outer else options.level;
    }

    fn outer_column(note: *const Note, emitter: *const Emitter) u32 {
        assert(note.outer < note.indent);
        assert(note.indent <= emitter.columns.len + 1);

        return if (note.outer == 0) 0 else emitter.columns[note.outer - 1];
    }
};

pub const Noted = struct {
    at: u32,
    column: u32,
};

pub const Clause = enum(u2) {
    alternate,
    conditional,
    handler,
    none,
};

pub fn clause_of(emitter: *const Emitter, opener: u32) Clause {
    assert(opener < emitter.raw.len);
    assert(emitter.indent < emitter.blocks.len);

    return switch (emitter.raw[opener]) {
        .elif_keyword => .alternate,
        .else_keyword => switch (emitter.blocks[emitter.indent].clause) {
            .alternate, .conditional => .alternate,
            .handler, .none => .none,
        },
        .except_keyword => .handler,
        .if_keyword => .conditional,
        else => .none,
    };
}

pub fn closes(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    if (emitter.@"inline" > 0) return true;
    return emitter.dedents_after(position) > emitter.lowered;
}

pub fn keeps(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.@"inline" > 0);

    if (emitter.raw[position] != .comment) return false;
    if (!emitter.heads_line(position)) return false;
    return level_of(emitter, position) == emitter.indent;
}

pub fn lowers(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    if (emitter.depth > 0) return false;
    if (emitter.elisions > 0) return false;
    return emitter.heads_line(position);
}

pub fn keeps_inlined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    const dedents = emitter.dedents_after(position) -| emitter.lowered;
    const outer = emitter.indent -| dedents;
    const opener = emitter.line_first_at orelse return false;
    const nested = outer < emitter.indent;

    const note: Note = .{
        .clause = if (nested) emitter.blocks[outer].clause else clause_of(emitter, opener),
        .column = column_least(emitter, position),
        .indent = emitter.indent + 1,
        .innermost = null,
        .outer = outer,
    };

    return note.level_of(emitter, position) == note.indent;
}

pub fn level_of(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);
    assert(emitter.@"inline" <= emitter.indent);

    const dedents = emitter.dedents_after(position) -| emitter.lowered;
    const closing = @min(emitter.indent, dedents + emitter.@"inline");
    if (closing == 0) return emitter.indent;

    const outer = emitter.indent - closing;

    const note: Note = .{
        .clause = emitter.blocks[outer].clause,
        .column = column_least(emitter, position),
        .indent = emitter.indent,
        .innermost = statement_column(emitter, position),
        .outer = outer,
    };

    const level = note.level_of(emitter, position);

    assert(level <= emitter.indent);

    return level;
}

fn column_least(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    var column = emitter.line_indent(emitter.tokens[position].offset);
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind != .comment) break;
        if (!emitter.heads_line(scan)) break;

        if (emitter.marks.noted) |held| {
            if (held.at == scan) {
                column = @min(column, held.column);

                break;
            }
        }

        column = @min(column, emitter.line_indent(emitter.tokens[scan].offset));
    }

    emitter.marks.noted = .{ .at = position, .column = column };

    return column;
}

fn part_blank(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    const clause_at = power.significant_after(emitter, position) orelse return false;
    const following = power.significant_after(emitter, clause_at) orelse return false;

    const sole = switch (emitter.raw[clause_at]) {
        .else_keyword, .finally_keyword => emitter.raw[following] == .colon,
        else => false,
    };

    if (!sole) return false;
    return lines_between(emitter, .{ .first = position, .last = clause_at });
}

fn lines_between(emitter: *const Emitter, run: Run) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.tokens.len);

    for (run.first + 1..run.last + 1) |scan| {
        if (emitter.tokens[scan].length == 0) continue;

        const at: u32 = @intCast(scan);
        const offset = emitter.tokens[scan].offset;
        if (emitter.blanks_before(.{ .offset = offset, .position = at }) > 0) return true;
    }

    return false;
}

fn statement_level(emitter: *const Emitter, note: *const Note) u32 {
    assert(note.outer < note.indent);
    assert(note.indent <= emitter.columns.len + 1);

    if (note.column == note.outer_column(emitter)) return note.outer;
    return note.descended(emitter, note.outer + 1);
}

fn statement_column(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.indent > 0);

    const column = emitter.columns[emitter.indent - 1];
    if (emitter.@"inline" > 0) return null;
    if (emitter.lowered > 0) return column;

    var depth: u32 = 0;
    var first: ?u32 = null;
    var parted = false;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_layout(kind)) {
            if (first == null) continue;
            if (depth == 0) break;

            continue;
        }

        if (kind == .comment) continue;

        if (is_close(kind)) depth += 1;
        if (is_open(kind)) depth -|= 1;

        parted = parted or (depth == 0 and kind == .semicolon);
        first = scan;
    }

    const head = first orelse return column;
    if (opens_suite(emitter.raw[head])) return column;
    return if (parted) null else column;
}

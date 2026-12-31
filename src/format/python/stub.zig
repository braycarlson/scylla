const std = @import("std");
const assert = std.debug.assert;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const branch = @import("branch.zig");
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;

pub const Body = struct {
    commented_header: bool,
    ellipsis: u32,
    end_token: u32,
    open_paren: u32,
    parenthesized: bool,
};

pub const End = struct {
    dedented: bool,
    until: u32,
};

pub const Statement = packed struct(u8) {
    decorated: bool,
    ellipsis: bool,
    kind: StatementKind,
    padding: u2,
    trailed: bool,

    pub const none: Statement = .{
        .decorated = false,
        .ellipsis = false,
        .kind = .none,
        .padding = 0,
        .trailed = false,
    };

    fn defines(statement: Statement) bool {
        assert(statement.padding == 0);

        return statement.kind == .class or statement.kind == .function;
    }
};

pub const StatementKind = enum(u3) {
    class,
    decorator,
    function,
    none,
    other,
};

pub const Query = struct {
    held: u32,
    position: u32,
};

const Level = struct {
    held: u32,
    level: u32,
    parted: bool = false,
};

const Pair = struct {
    next: Statement,
    preceding: Statement,
};

pub fn blanks(emitter: *const Emitter, query: Query) ?u32 {
    assert(emitter.stub);
    assert(query.position < emitter.raw.len);
    assert(query.held <= 1);

    const level = emitter.indent;
    const above = comment_above(emitter, query.position);
    if (emitter.raw[query.position] == .comment) return commented(emitter, query, above);

    if (above) {
        if (query.held == 0) return null;
    }

    if (emitter.continues(query.position)) {
        if (above) return null;
        return alternated(emitter, .{ .held = query.held, .level = level });
    }

    const parted = part_blank(emitter, query.position);

    return bounded(
        emitter,
        .{ .held = query.held, .level = level, .parted = parted },
        following(emitter, query.position),
        false,
    );
}

pub fn record(emitter: *Emitter, position: u32) void {
    assert(emitter.stub);
    assert(position < emitter.raw.len);

    const kind = emitter.raw[position];
    const level = emitter.indent;

    assert(level < emitter.statements.len);

    if (kind == .comment) return comments(emitter, position);

    if (emitter.continues(position)) {
        clear_deeper(emitter, level);

        return;
    }

    const held = emitter.statements[level];
    const resolved = kind_of(emitter, position);

    if (held.kind == .decorator) {
        if (resolved == .decorator) return;

        const defining = resolved == .class or resolved == .function;

        if (defining) {
            emitter.statements[level].kind = resolved;

            return;
        }
    }

    emitter.statements[level] = .{
        .decorated = resolved == .decorator,
        .ellipsis = false,
        .kind = resolved,
        .padding = 0,
        .trailed = false,
    };

    clear_deeper(emitter, level);

    assert(emitter.statements[level].kind != .none);
}

fn clear_deeper(emitter: *Emitter, level: u32) void {
    assert(level < emitter.statements.len);
    assert(emitter.stub);

    var scan = level + 1;

    while (scan < emitter.statements.len) : (scan += 1) {
        if (emitter.statements[scan].kind == .none) break;

        emitter.statements[scan] = .none;
    }
}

pub fn ellipsis(emitter: *Emitter, stubbed: bool) void {
    assert(emitter.stub);
    assert(emitter.indent < emitter.statements.len);

    const held = &emitter.statements[emitter.indent];
    if (!held.defines()) return;

    held.ellipsis = stubbed;

    assert(held.ellipsis == stubbed);
}

fn comments(emitter: *Emitter, position: u32) void {
    assert(emitter.raw[position] == .comment);
    assert(emitter.indent < emitter.statements.len);

    const held = &emitter.statements[emitter.indent];
    if (held.kind == .none) return;
    if (held.kind == .decorator) return;
    if (!trails(emitter, position)) return;

    held.trailed = true;
}

fn commented(emitter: *const Emitter, query: Query, above: bool) ?u32 {
    assert(emitter.raw[query.position] == .comment);
    assert(query.held <= 1);

    var level: Level = .{ .held = query.held, .level = emitter.indent };

    if (trails(emitter, query.position)) {
        if (above) return grouped(emitter, level, query.position);

        const documented = emitter.documented and emitter.line_depth == emitter.indent;

        if (documented) return null;
        return trailed(emitter, level);
    }

    if (above) {
        if (query.held == 0) return null;
    }

    const next = statement_after(emitter, query.position).?;
    if (emitter.continues(next)) return alternated(emitter, level);

    level.parted = part_blank(emitter, query.position);

    return bounded(emitter, level, following(emitter, next), true);
}

fn grouped(emitter: *const Emitter, level: Level, position: u32) ?u32 {
    assert(emitter.raw[position] == .comment);
    assert(level.held <= 1);

    if (level.level == 0) return null;
    if (branch.closes(emitter, position)) return null;

    const next = statement_after(emitter, position) orelse return null;
    if (emitter.continues(next)) return null;

    for (position + 1..next) |scan| {
        if (emitter.raw[scan] != .comment) continue;

        const at: u32 = @intCast(scan);
        const offset = emitter.tokens[scan].offset;
        if (emitter.blanks_before(.{ .offset = offset, .position = at }) > 0) return null;
    }

    const parted = part_blank(emitter, position);
    const held: Level = .{ .held = level.held, .level = level.level, .parted = parted };
    const lines = bounded(emitter, held, following(emitter, next), true) orelse return null;
    return if (lines == 0) 0 else null;
}

fn alternated(emitter: *const Emitter, level: Level) u32 {
    assert(level.level < emitter.statements.len);
    assert(level.held <= 1);

    if (chain_first_class(emitter, level.level)) return 1;
    return level.held;
}

fn trails(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    const next = statement_after(emitter, position) orelse return true;
    if (branch.closes(emitter, position)) return true;
    if (emitter.continues(next)) return false;

    const end = emitter.tokens[position].end();
    return empty_line_between(emitter.source, .{
        .start = end,
        .end = emitter.tokens[next].offset,
    });
}

fn empty_line_between(source: []const u8, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= source.len);

    var blank = false;

    for (source[range.start..range.end]) |byte| {
        switch (byte) {
            '\n' => {
                if (blank) return true;

                blank = true;
            },
            ' ', '\t', '\r', 0x0C => {},
            else => blank = false,
        }
    }

    return false;
}

fn trailed(emitter: *const Emitter, level: Level) u32 {
    assert(level.level < emitter.statements.len);
    assert(level.held <= 1);

    return switch (emitter.statements[level.level].kind) {
        .class => 1,
        .function => if (level.level == 0) 1 else level.held,
        .decorator, .none, .other => level.held,
    };
}

fn bounded(
    emitter: *const Emitter,
    level: Level,
    next: Statement,
    leading: bool,
) ?u32 {
    assert(level.level < emitter.statements.len);
    assert(level.held <= 1);
    assert(next.padding == 0);

    const preceding = emitter.statements[level.level];
    if (preceding.kind == .none) return null;

    if (!next.defines()) {
        if (!chain_defines(emitter, level.level)) return null;
    }

    const pair: Pair = .{ .next = next, .preceding = preceding };
    const condition = leading or preceding.trailed or !omits_blank(pair);
    const required = requires_blank(emitter, level.level, pair);

    if (level.level == 0) return @intFromBool(condition or required);
    if (required) return 1;
    return @intFromBool(condition and level.parted);
}

fn part_blank(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var first = position;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (kind == .semicolon) return false;
        if (kind != .comment) break;
        if (!emitter.heads_line(scan)) continue;

        first = scan;
    }

    const offset = emitter.tokens[first].offset;

    return emitter.blanks_before(.{ .offset = offset, .position = first }) > 0;
}

fn omits_blank(pair: Pair) bool {
    assert(pair.preceding.kind != .none);
    assert(pair.next.kind != .none);

    if (!pair.preceding.ellipsis) return false;

    if (pair.preceding.kind == .class) {
        if (pair.next.kind != .class) return false;
        if (pair.next.decorated) return false;
        return pair.next.ellipsis;
    }

    return pair.preceding.kind == .function and pair.next.kind == .function;
}

fn requires_blank(emitter: *const Emitter, level: u32, pair: Pair) bool {
    assert(level < emitter.statements.len);
    assert(pair.preceding.kind != .none);

    if (pair.preceding.kind != .class) return chain_any_class(emitter, level);
    if (!pair.preceding.ellipsis) return !pair.preceding.trailed;
    if (pair.preceding.decorated) return true;
    if (pair.next.kind == .function) return true;
    if (pair.next.kind != .class) return false;
    return !pair.next.ellipsis or pair.next.decorated;
}

fn chain_defines(emitter: *const Emitter, level: u32) bool {
    assert(level < emitter.statements.len);

    var scan = level;

    while (scan < emitter.statements.len) : (scan += 1) {
        const held = emitter.statements[scan];
        if (held.kind == .none) return false;
        if (held.trailed) return false;
        if (held.defines()) return true;
    }

    return false;
}

fn chain_any_class(emitter: *const Emitter, level: u32) bool {
    assert(level < emitter.statements.len);

    var scan = level + 1;

    while (scan < emitter.statements.len) : (scan += 1) {
        const held = emitter.statements[scan];
        if (held.kind == .none) return false;
        if (held.trailed) return false;
        if (held.kind == .class) return true;
    }

    return false;
}

fn chain_first_class(emitter: *const Emitter, level: u32) bool {
    assert(level < emitter.statements.len);

    var scan = level + 1;

    while (scan < emitter.statements.len) : (scan += 1) {
        const held = emitter.statements[scan];
        if (held.kind == .none) return false;
        if (held.trailed) return false;
        if (held.defines()) return held.kind == .class;
    }

    return false;
}

fn following(emitter: *const Emitter, position: u32) Statement {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] != .comment);

    const decorated = emitter.raw[position] == .at;
    const head = if (decorated) definition_after(emitter, position) else position;
    var held: Statement = .none;

    held.decorated = decorated;
    held.kind = if (head) |at| kind_of(emitter, at) else .other;

    if (!held.defines()) {
        held.kind = .other;

        return held;
    }

    const colon = header_colon(emitter, head.?) orelse return held;

    held.ellipsis = body_at(emitter, colon) != null or inline_body(emitter, colon) != null;

    return held;
}

pub fn collapses(emitter: *const Emitter) bool {
    assert(emitter.raw.len == emitter.tokens.len);
    assert(emitter.indent <= emitter.columns.len);

    if (emitter.stub) return true;

    const first = emitter.line_first_at orelse return false;
    return emitter.opens_definition(first);
}

pub fn body_at(emitter: *const Emitter, position: u32) ?Body {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var commented_header = false;
    var indent = false;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) continue;

        const header_comment = kind == .comment and !indent and !emitter.heads_line(scan);

        if (header_comment) {
            commented_header = true;

            continue;
        }

        if (kind == .indent) {
            if (indent) return null;

            indent = true;

            continue;
        }

        if (!indent) return null;

        const body = ellipsis_body(emitter, scan, commented_header) orelse return null;
        if (body_end(emitter, body) == null) return null;

        assert(body.ellipsis >= scan);

        return body;
    }

    return null;
}

pub fn body_end(emitter: *const Emitter, body: Body) ?End {
    assert(body.end_token < emitter.raw.len);
    assert(emitter.raw[body.ellipsis] == .ellipsis);

    const count: u32 = @intCast(emitter.tokens.len);
    const first = if (body.parenthesized) body.open_paren else body.ellipsis;
    const stub_indent = emitter.line_indent(emitter.tokens[first].offset);
    var outer_comment: ?u32 = null;
    var trailed_on_line = false;
    var scan = body.end_token + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const passed = kind == .newline or kind == .semicolon;
        if (passed) continue;

        if (kind == .comment) {
            if (emitter.heads_line(scan)) {
                const column = emitter.line_indent(emitter.tokens[scan].offset);
                const nested = outer_comment == null and column >= stub_indent;
                if (nested) return null;

                outer_comment = outer_comment orelse scan;

                continue;
            }

            if (outer_comment != null) return null;
            if (trailed_on_line) return null;

            trailed_on_line = true;

            continue;
        }

        if (kind == .dedent) {
            assert(scan < emitter.tokens.len);

            if (outer_comment) |comment_at| {
                return .{ .dedented = true, .until = comment_at };
            }

            return .{ .dedented = false, .until = scan + 1 };
        }

        return null;
    }

    return null;
}

pub fn inline_body(emitter: *const Emitter, position: u32) ?Body {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    if (position + 1 >= count) return null;

    const body = ellipsis_body(emitter, position + 1, false) orelse return null;
    var scan = body.end_token + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_layout(kind)) {
            if (kind != .newline) return null;

            scan += 1;

            break;
        }

        const trailing = kind == .comment or kind == .semicolon;
        if (!trailing) return null;
    }

    const following_comment = scan < count and emitter.raw[scan] == .comment and
        emitter.heads_line(scan);

    if (following_comment) {
        if (branch.keeps_inlined(emitter, scan)) return null;
    }

    return body;
}

fn ellipsis_body(emitter: *const Emitter, start: u32, commented_header: bool) ?Body {
    assert(start < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var open_paren = start;
    var parens: u32 = 0;
    var scan = start;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .paren_open) {
            if (parens == 0) open_paren = scan;

            parens += 1;

            continue;
        }

        const paren_comment = parens > 0 and kind == .comment;
        if (paren_comment) continue;

        break;
    }

    if (scan >= count) return null;
    if (emitter.raw[scan] != .ellipsis) return null;

    const ellipsis_at = scan;
    var end_token = ellipsis_at;
    var closes: u32 = 0;

    scan += 1;

    while (closes < parens) : (scan += 1) {
        if (scan >= count) break;
        const kind = emitter.raw[scan];
        if (kind == .comment) continue;
        if (kind != .paren_close) return null;

        end_token = scan;
        closes += 1;
    }

    if (closes != parens) return null;

    return .{
        .commented_header = commented_header,
        .ellipsis = ellipsis_at,
        .end_token = end_token,
        .open_paren = open_paren,
        .parenthesized = parens > 0,
    };
}

fn kind_of(emitter: *const Emitter, position: u32) StatementKind {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    return switch (emitter.raw[position]) {
        .at => .decorator,
        .class_keyword => .class,
        .def_keyword => .function,
        .async_keyword => if (emitter.opens_definition(position)) .function else .other,
        else => .other,
    };
}

fn definition_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .at);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var starts = false;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        if (kind == .newline) {
            starts = true;

            continue;
        }

        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (!starts) continue;

        if (kind == .at) {
            starts = false;

            continue;
        }

        const defined = kind == .class_keyword or kind == .def_keyword or kind == .async_keyword;
        return if (defined) scan else null;
    }

    return null;
}

fn header_colon(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        if (kind == .colon) {
            assert(scan <= emitter.tokens.len);

            return scan;
        }

        if (kind == .newline) return null;
    }

    return null;
}

fn statement_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    const count: u32 = @intCast(emitter.raw.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;

        if (!skipped) {
            assert(scan <= emitter.tokens.len);

            return scan;
        }
    }

    return null;
}

fn comment_above(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (kind != .comment) return false;
        if (!emitter.heads_line(scan)) return false;
        return emitter.line_depth == emitter.indent;
    }

    return false;
}

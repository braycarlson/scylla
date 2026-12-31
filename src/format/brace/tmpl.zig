const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const line = @import("line.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const table = @import("table.zig");
const tern = @import("tern.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

const hole_heads: []const []const u8 = &.{
    "!",
    "+",
    "-",
    "...",
    "async",
    "await",
    "class",
    "delete",
    "function",
    "new",
    "typeof",
    "void",
    "yield",
    "~",
};

const hole_links: []const []const u8 = &.{
    "!=",
    "!==",
    "%",
    "&",
    "&&",
    "*",
    "**",
    "+",
    "-",
    "/",
    "<",
    "<<",
    "<=",
    "==",
    "===",
    ">",
    ">=",
    ">>",
    ">>>",
    "??",
    "^",
    "|",
    "||",
};

const template_scan_max: u32 = 1 << 16;

pub inline fn template_body(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (token.kind != .string) return null;
    if (!emitter.policy.template_spans) return null;
    if (token.length != 1) return null;
    if (emitter.source[token.offset] != '`') return null;
    return template_body_string(emitter, position);
}

fn template_body_string(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const token = emitter.tokens[position];

    assert(token.kind == .string);

    if (!emitter.policy.template_spans) return null;
    if (!walk.eql(token.text(emitter.source), "`")) return null;

    assert(token.length == 1);

    if (template_shut(emitter, position)) return null;

    const end = template_body_scan(emitter, position) orelse return null;

    assert(end > position);
    assert(end < emitter.count);

    return end;
}

fn template_body_scan(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < emitter.count) {
        assert(depth <= scan - position);

        const held = emitter.tokens[scan];
        const opens = held.kind == .block_start or walk.substituting(emitter.source, held);
        const stringed = depth == 0 and held.kind == .string;

        if (opens) {
            depth += 1;
        } else if (held.kind == .block_end) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (stringed) {
            if (walk.eql(held.text(emitter.source), "`")) return scan;
        } else {}

        scan += 1;
    }

    return null;
}

pub fn template_closes(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind != .block_end) return false;

    const held = emitter.brackets.open_of(position) orelse return false;

    assert(held < position);

    return walk.substituting(emitter.source, emitter.tokens[held]);
}

fn template_chunk(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];

    if (position == 0) return false;
    if (token.kind != .string) return false;
    if (walk.substituting(emitter.source, token)) return false;
    if (walk.eql(token.text(emitter.source), "`")) return false;

    const before = emitter.tokens[position - 1];

    assert(before.offset <= token.offset);

    if (before.end() != token.offset) return false;

    if (before.kind == .string) {
        if (walk.eql(before.text(emitter.source), "`")) return true;
    }

    return template_closes(emitter, position - 1);
}

fn template_shut(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (position == 0) return false;

    const before = position - 1;

    assert(emitter.tokens[before].end() <= emitter.tokens[position].offset);

    if (emitter.tokens[before].end() != emitter.tokens[position].offset) return false;
    return template_chunk(emitter, before) or template_closes(emitter, before);
}

pub fn template_opened(emitter: *const Emitter, end: u32) ?u32 {
    assert(end < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[end].text(emitter.source), "`")) return null;
    if (!template_shut(emitter, end)) return null;

    var scan = end;

    for (0..end) |_| {
        if (scan == 0) return null;

        scan -= 1;

        if (template_chunk(emitter, scan)) continue;

        if (template_closes(emitter, scan)) {
            scan = emitter.brackets.open_of(scan) orelse return null;

            continue;
        }

        if (!walk.eql(emitter.tokens[scan].text(emitter.source), "`")) return null;

        assert(scan < end);

        return scan;
    }

    return null;
}

pub fn template_piece(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (walk.substituting(emitter.source, emitter.tokens[position])) return true;
    if (template_closes(emitter, position)) return true;
    return template_chunk(emitter, position);
}

pub fn template_glued(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.template_spans) return false;
    if (template_piece(emitter, step.position)) return true;
    if (template_piece(emitter, step.previous)) return true;

    const held = emitter.tokens[step.previous];

    const named = held.kind != .keyword or walk.eql(held.text(emitter.source), "this") or
        walk.eql(held.text(emitter.source), "super");

    if (!named) return false;
    if (emit.roled(emitter, step.position, brace.role_type)) return false;

    const templated = template_walked(emitter, step.position) or
        (template_whole(emitter, step.position) != null and
            emit.roled(emitter, step.previous, brace.role_jsx_tag));
    if (!templated) return false;

    if (emit.roled(emitter, step.previous, brace.role_jsx_tag)) {
        if (std.mem.endsWith(u8, held.text(emitter.source), ">")) return true;
    }

    if (split.header_closes(emitter, step.previous)) return false;
    return held.ends_a_value();
}

pub fn holed(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];

    assert(frame.open < emitter.count);

    return frame.holed;
}

pub fn hole_flat(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (table.holds(emitter, open)) return true;

    const close = emitter.brackets.close_of(open) orelse return true;

    assert(close > open);

    const parted = body.parted_by(
        emitter,
        .{ .from = emitter.tokens[open].end(), .to = emitter.tokens[close].offset },
    );

    const hardened = hole_hardened(emitter, .{ .close = close, .open = open });

    if (parted != 0) return false;
    if (hardened) return false;
    return !hole_flat_expands(emitter, .{ .close = close, .open = open });
}

fn hole_flat_expands(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var held = pair.open + 1;

    while (held < pair.close) {
        if (span.chain_expanded(emitter, held)) return true;
        if (call.composed_arguments(emitter, held)) return true;

        held += 1;
    }

    return false;
}

fn hole_parted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const close = emitter.brackets.close_of(open) orelse return false;

    assert(close > open);

    return body.parted_by(
        emitter,
        .{ .from = emitter.tokens[open].end(), .to = emitter.tokens[close].offset },
    ) > 0;
}

fn hole_hardened(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open <= pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open;

    while (scan < pair.close) {
        const token = emitter.tokens[scan];

        switch (token.kind) {
            .comment => {
                if (!std.mem.startsWith(u8, token.text(emitter.source), "/*")) return true;
            },
            .block_start => {
                if (call.chain_hardened(emitter, .{ .from = scan, .to = scan + 1 })) return true;
            },
            else => {},
        }

        scan += 1;
    }

    return false;
}

pub fn template_walked(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.template_spans) return false;

    const token = emitter.tokens[position];
    if (token.kind != .string) return false;
    if (!walk.eql(token.text(emitter.source), "`")) return false;

    assert(token.length == 1);

    if (template_shut(emitter, position)) return false;
    return template_held(emitter, position);
}

fn template_held(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    var depth: u32 = 0;
    var holed_hole = false;
    var hole = position;
    var scan = position + 1;

    while (scan < emitter.count) {
        assert(hole < scan);
        assert(depth <= scan - position);

        const held = emitter.tokens[scan];

        if (held.kind == .comment) {
            if (depth == 0) return false;

            const enclosed = std.mem.startsWith(u8, held.text(emitter.source), "/*") or
                hole_parted(emitter, hole);

            if (!enclosed) return false;
        }

        const opens = held.kind == .block_start or walk.substituting(emitter.source, held);
        const stringed = depth == 0 and held.kind == .string;

        if (opens) {
            if (depth == 0) hole = scan;

            holed_hole = holed_hole or depth == 0;
            depth += 1;
        } else if (held.kind == .block_end) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (stringed) {
            if (walk.eql(held.text(emitter.source), "`")) return holed_hole;
        } else {}

        scan += 1;
    }

    return false;
}

pub fn hole_level(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    if (!walk.substituting(emitter.source, emitter.tokens[open])) return null;
    if (table.holds(emitter, open)) return null;

    const width = hole_indention(emitter, open) orelse return null;

    if (width == 0) {
        if (hole_opens(emitter, open)) return 0;
        return null;
    }

    assert(emitter.options.indent_width > 0);

    const level = @divFloor(width, emitter.options.indent_width);

    assert(level * emitter.options.indent_width <= width);

    return level;
}

fn hole_opens(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (open == 0) return false;

    const before = open - 1;

    assert(emitter.tokens[before].end() <= emitter.tokens[open].offset);

    if (!template_chunk(emitter, before)) return false;
    return std.mem.endsWith(u8, emitter.tokens[before].text(emitter.source), "\n");
}

fn hole_indention(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    var scan = open;

    for (0..template_scan_max) |_| {
        if (scan == 0) return null;

        scan -= 1;

        const token = emitter.tokens[scan];
        const closes = token.kind == .block_end and template_closes(emitter, scan);

        if (closes) {
            scan = emitter.brackets.open_of(scan) orelse return null;

            continue;
        }

        const ticked = token.kind == .string and walk.eql(token.text(emitter.source), "`");
        if (ticked) return null;
        if (!template_chunk(emitter, scan)) continue;

        const width = hole_indention_width(emitter, token.text(emitter.source)) orelse continue;
        return width;
    }

    return null;
}

fn hole_indention_width(emitter: *const Emitter, text: []const u8) ?u32 {
    assert(emitter.options.indent_width > 0);
    assert(text.len <= std.math.maxInt(u32));

    const at = std.mem.findScalarLast(u8, text, '\n') orelse return null;
    var width: u32 = 0;

    for (text[at + 1 ..]) |byte| {
        if (byte == '\t') {
            width += emitter.options.indent_width - width % emitter.options.indent_width;
        } else if (byte == ' ') {
            width += 1;
        } else {
            break;
        }
    }

    assert(width <= @as(u64, text.len - at - 1) * emitter.options.indent_width);

    return width;
}

pub fn hole_indents(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (hole_flat(emitter, pair.open)) return false;

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (head >= pair.close) return false;

    const tail = emit.back_of(emitter, pair.close) orelse return false;
    if (tail < head) return false;
    if (hole_noted(emitter, .{ .head = head, .tail = tail })) return true;

    const linked = hole_indents_scan(emitter, .{ .head = head, .tail = tail }) orelse return false;
    if (linked) return true;
    return hole_indents_tail(emitter, .{ .head = head, .tail = tail });
}

fn hole_noted(emitter: *const Emitter, bounds: struct { head: u32, tail: u32 }) bool {
    assert(bounds.head <= bounds.tail);
    assert(bounds.tail < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[bounds.head].kind == .comment) return true;

    const token = emitter.tokens[bounds.tail];
    if (token.kind != .comment) return false;
    return std.mem.startsWith(u8, token.text(emitter.source), "//");
}

fn hole_noted_parted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    const tail = emit.back_of(emitter, pair.close) orelse return false;
    if (!hole_noted(emitter, .{ .head = head, .tail = tail })) return false;
    if (emitter.tokens[head].kind != .comment) return true;

    const after = emit.ahead_of(emitter, head) orelse return false;

    return body.parted_by(
        emitter,
        .{ .from = emitter.tokens[head].end(), .to = emitter.tokens[after].offset },
    ) > 0;
}

fn hole_indents_scan(emitter: *const Emitter, bounds: struct { head: u32, tail: u32 }) ?bool {
    assert(bounds.head <= bounds.tail);
    assert(bounds.tail < emitter.count);

    var depth: u32 = 0;
    var linked = false;
    var scan = bounds.head;

    while (scan <= bounds.tail) {
        const token = emitter.tokens[scan];
        const kind = token.kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = token.text(emitter.source);
            if (walk.eql(text, "=>")) return null;
            if (walk.eql(text, "=")) return null;

            if (hole_indents_linked(emitter, scan, text)) linked = true;
        } else {}

        scan += 1;
    }

    return linked;
}

fn hole_indents_linked(emitter: *const Emitter, scan: u32, text: []const u8) bool {
    assert(scan < emitter.count);

    if (walk.eql(text, ",")) return true;
    if (walk.eql(text, "as")) return true;
    if (walk.eql(text, "in")) return true;
    if (walk.eql(text, "instanceof")) return true;
    if (walk.eql(text, "satisfies")) return true;

    if (walk.eql(text, "?")) {
        if (!tern.optional(emitter, scan)) return true;
    }

    if (!words_contain(hole_links, text)) return false;

    const before = emit.back_of(emitter, scan) orelse return false;
    return walk.ends_operand(emitter.tokens[before].kind);
}

fn hole_indents_tail(emitter: *const Emitter, bounds: struct { head: u32, tail: u32 }) bool {
    assert(bounds.head <= bounds.tail);
    assert(bounds.tail < emitter.count);

    if (hole_membered(emitter, .{ .head = bounds.head, .tail = bounds.tail })) return true;

    const token = emitter.tokens[bounds.head];
    if (walk.is_open(token.kind)) return false;
    if (token.kind == .block_start) return false;
    if (bind.spans_open(emitter, bounds.head)) return false;
    if (words_contain(hole_heads, token.text(emitter.source))) return false;

    const kind = emitter.tokens[bounds.tail].kind;
    if (kind == .identifier) return true;
    if (kind == .keyword) return true;
    return kind.eql(.{ .punctuation = .bracket_close });
}

fn hole_membered(emitter: *const Emitter, bounds: struct { head: u32, tail: u32 }) bool {
    assert(bounds.head <= bounds.tail);
    assert(bounds.tail < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const head = emitter.tokens[bounds.head];
    const text = head.text(emitter.source);
    const constructed = walk.eql(text, "new");
    const headed = !constructed and words_contain(hole_heads, text);
    if (headed) return false;

    const tail = emitter.tokens[bounds.tail];
    const looked = tail.is_punctuation(.bracket_close);
    const opener = if (looked) emitter.brackets.open_of(bounds.tail) else bounds.tail;
    const link = opener orelse return false;
    if (link <= bounds.head) return false;

    const before = emit.back_of(emitter, link) orelse return false;
    if (before < bounds.head) return false;

    const linked = looked or emit.is_dot(emitter, before);
    if (!linked) return false;
    if (!constructed) return true;

    var scan = bounds.head;

    for (bounds.head..bounds.tail) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return false;
        if (scan >= link) return false;
        if (emitter.tokens[scan].is_punctuation(.paren_open)) return true;
    }

    return false;
}

pub fn hole_held(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.lined < core.line_level_max);

    return emitter.printed;
}

pub fn holed_close(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const close = emitter.brackets.close_of(position) orelse return position;

    assert(close > position);

    return close;
}

pub fn seats(emitter: *Emitter, bounds: struct { level: u32, position: u32 }) void {
    assert(bounds.position < emitter.count);
    assert(emitter.lined < core.line_level_max);
    assert(bounds.level < std.math.maxInt(u32));

    emitter.printed = bounds.level;
    emitter.leds[emitter.lined] = 0;
    emitter.lines[emitter.lined] = .{ .start = bounds.position + 1, .level = bounds.level };
    emitter.lined = (emitter.lined + 1) % core.line_level_max;
}

pub fn hole_restored(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);

    if (!template_closes(emitter, position)) return;

    assert(emitter.tokens[position].kind == .block_end);

    if (hole_level(emitter, emitter.closed.open) == null) {
        if (hole_indents(emitter, .{ .close = position, .open = emitter.closed.open })) {
            seats(emitter, .{ .level = emitter.closed.seated, .position = position });
        }

        return;
    }

    seats(emitter, .{ .level = emitter.closed.seated, .position = position });

    try line.level(emitter, emitter.closed.inset);
}

pub fn hole_closed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);

    if (!template_closes(emitter, position)) return;

    assert(emitter.tokens[position].kind == .block_end);

    const open = emitter.brackets.open_of(position) orelse return;

    assert(open < position);

    const rooted = hole_level(emitter, open);

    if (hole_indents(emitter, .{ .close = position, .open = open })) {
        const pair: core.Pair = .{ .close = position, .open = open };
        if (hole_noted_parted(emitter, pair)) try emitter.document.push(.broken);

        try line.level(emitter, rooted orelse hole_closed_level(emitter));
        try emitter.document.push(.soft_line);
        try emitter.document.push(.group_close);
    }

    if (rooted) |level| try line.level(emitter, level);
}

pub fn hole_unroots(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!template_closes(emitter, position)) return;

    const open = emitter.brackets.open_of(position) orelse return;
    const level = hole_level(emitter, open) orelse return;
    const held = emitter.indent;

    try line.level(emitter, level);
    try emitter.document.push(.unrooted);
    try line.level(emitter, held);
}

pub fn hole_roots(emitter: *Emitter, open: u32) error{Overflow}!void {
    assert(open < emitter.count);
    assert(walk.substituting(emitter.source, emitter.tokens[open]));

    const level = hole_level(emitter, open) orelse return;
    const width = hole_indention(emitter, open) orelse return;

    try line.level(emitter, level);
    try emitter.document.push(.{ .rooted = width });
}

fn hole_closed_level(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.lined < core.line_level_max);

    if (emitter.depth > 0) return line.frame(emitter).seated;
    return hole_held(emitter);
}

fn words_contain(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        assert(word.len > 0);

        if (walk.eql(word, text)) return true;
    }

    return false;
}

pub fn template_whole(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (emitter.policy.template_spans) {
        const token = emitter.tokens[position];
        const text = token.text(emitter.source);
        const backtick = token.kind == .string and token.length > 1 and text[0] == '`';
        if (backtick) return position;
    }

    const end = template_body(emitter, position) orelse return null;

    assert(end > position);

    return end;
}

pub fn template_callee(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.template_spans) return false;

    const token = emitter.tokens[position];
    if (token.kind != .string) return false;
    if (!std.mem.startsWith(u8, token.text(emitter.source), "`")) return false;
    return token.length > 1 or template_opened(emitter, position) != null;
}

pub fn templated_unit(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.template_units) return null;
    return template_body(emitter, position);
}

pub inline fn spanned_unit(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (template_body(emitter, position)) |found| {
        assert(found > position);

        return found;
    }

    return span.jsx_body(emitter, position);
}

pub fn template_lined(emitter: *const Emitter, bounds: struct { end: u32, open: u32 }) bool {
    assert(bounds.open <= bounds.end);
    assert(bounds.end < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.open;

    while (scan <= bounds.end) {
        assert(depth <= scan - bounds.open);

        const token = emitter.tokens[scan];
        const closes = depth > 0 and template_closes(emitter, scan);
        const stringed = depth == 0 and token.kind == .string;

        if (walk.substituting(emitter.source, token)) {
            depth += 1;
        } else if (closes) {
            depth -= 1;
        } else if (stringed) {
            if (std.mem.findScalar(u8, token.text(emitter.source), '\n') != null) return true;
        } else {}

        scan += 1;
    }

    return false;
}

pub fn template_columns(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const source = emitter.source;
    const tokens = emitter.tokens;
    const bounds: walk.Bounds = .{
        .from = tokens[pair.open].offset,
        .to = tokens[pair.close].end(),
    };

    const spanned = walk.columns(source, bounds);
    var width = spanned;

    for (pair.open + 1..pair.close) |scan| {
        const token = tokens[scan];
        const opened = walk.substituting(source, token);
        const emptied = walk.substituting(source, tokens[scan - 1]);
        const shut = template_closes(emitter, @intCast(scan)) and !emptied;
        const after: walk.Bounds = .{ .from = token.end(), .to = tokens[scan + 1].offset };
        const before: walk.Bounds = .{ .from = tokens[scan - 1].end(), .to = token.offset };

        if (opened) width -= walk.columns(source, after);
        if (shut) width -= walk.columns(source, before);
        if (hole_spaced(emitter, @intCast(scan))) width += 1;
    }

    assert(width <= @as(u64, spanned) + (pair.close - pair.open - 1));

    return width;
}

fn hole_spaced(emitter: *const Emitter, position: u32) bool {
    assert(position > 0);
    assert(position < emitter.count);

    const previous = position - 1;
    const token = emitter.tokens[position];
    const held = emitter.tokens[previous];
    const coded = token.length > 0 and token.kind != .newline;
    const held_coded = held.length > 0 and held.kind != .newline;

    if (!coded) return false;
    if (!held_coded) return false;
    if (held.end() != token.offset) return false;
    if (template_piece(emitter, position)) return false;
    if (template_piece(emitter, previous)) return false;
    return span.printed_blank(emitter, .{ .position = position, .previous = previous });
}

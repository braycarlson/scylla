const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const commenting = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const span = @import("span.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

const Heritage = struct {
    commented: bool,
    extends: ?u32,
    head: u32,
    implements: ?u32,
    interface: bool,
    keyword: u32,
    open: u32,
    parted: bool,
    trailed: bool,
};

const heritage_scan_max: u32 = 256;

fn heritage_of(emitter: *const Emitter, position: u32) ?Heritage {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    const text = token.text(emitter.source);
    const opens = token.kind == .block_start;
    const listed = heritage_of_listed(emitter, position);
    const named = walk.eql(text, "extends") or walk.eql(text, "implements");
    const qualifies = opens or listed or named;
    if (!qualifies) return null;

    var scan = if (opens) emit.back_of(emitter, position) orelse return null else position;

    assert(scan < emitter.count);

    var depth: u32 = 0;
    var word: ?struct { u32, bool } = null;

    for (0..heritage_scan_max) |_| {
        const kind = emitter.tokens[scan].kind;
        const closes = brace.is_close(kind) or kind == .block_end;
        const opened = bind.bracket_opens(emitter, scan);

        if (closes) {
            const parted = depth == 0 and edge.statement_bodied(emitter, scan);
            if (parted) return null;

            depth += 1;
        } else if (opened) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            const held = emitter.tokens[scan].text(emitter.source);
            const classy = walk.eql(held, "class");
            const interfaced = walk.eql(held, "interface");
            const worded = classy or interfaced;

            if (worded) {
                word = .{ scan, interfaced };

                break;
            }

            if (emitter.tokens[scan].is_punctuation(.semicolon)) return null;
        } else {}

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    const keyword, const interface = word orelse return null;
    const held = heritage_clauses(emitter, keyword, interface) orelse return null;
    const extends_matched = if (held.extends) |found| found == position else false;
    const implements_matched = if (held.implements) |found| found == position else false;

    const matched = position == held.open or extends_matched or implements_matched or
        heritage_led(emitter, &held, position) or heritage_item(emitter, &held, position);

    if (!matched) return null;
    return held;
}

fn heritage_of_listed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const commented = emitter.policy.chain_simples and emitter.tokens[position].kind == .comment;
    const listed = commented or emitter.tokens[position].kind == .identifier;
    if (!listed) return false;

    const held = join.coded_before(emitter, position) orelse return false;

    assert(held < emitter.count);

    const comma = emitter.tokens[held].is_punctuation(.comma);
    const text = emitter.tokens[held].text(emitter.source);
    const keyword = walk.eql(text, "implements") or walk.eql(text, "extends");

    return comma or keyword;
}

fn heritage_item(emitter: *const Emitter, held: *const Heritage, position: u32) bool {
    assert(position < emitter.count);
    assert(held.open < emitter.count);

    const clause = if (held.interface) held.extends else held.implements;
    const start = clause orelse return false;
    if (position <= start) return false;
    if (position >= held.open) return false;

    var depth: u32 = 0;
    var last = start;
    var nested: u32 = 0;
    var scan = start;

    for (0..heritage_scan_max) |_| {
        const ahead = emit.ahead_of(emitter, scan) orelse break;
        if (ahead >= position) break;

        scan = ahead;

        const kind = emitter.tokens[ahead].kind;
        if (kind == .comment) continue;

        last = ahead;

        const opens = bind.bracket_opens(emitter, ahead);
        const closes = brace.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth = depth -| 1;
        } else if (depth == 0) {
            const text = emitter.tokens[ahead].text(emitter.source);

            if (walk.eql(text, "<")) nested += 1;
            if (walk.eql(text, ">")) nested = nested -| 1;
        } else {}
    }

    if (depth > 0) return false;
    if (nested > 0) return false;
    if (last == start) return !held.interface;
    return emitter.tokens[last].is_punctuation(.comma);
}

fn heritage_led(emitter: *const Emitter, held: *const Heritage, position: u32) bool {
    assert(position < emitter.count);
    assert(held.open < emitter.count);

    const before = emit.back_of(emitter, position) orelse return false;
    const extends = held.extends orelse return false;

    return extends == before;
}

fn heritage_clauses(emitter: *const Emitter, keyword: u32, interface: bool) ?Heritage {
    assert(keyword < emitter.count);

    var scan = keyword;
    var nested: u32 = 0;
    var depth: u32 = 0;
    var found = heritage_opened(keyword, interface);

    for (0..heritage_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        assert(scan < emitter.count);

        const kind = emitter.tokens[scan].kind;
        const angled = nested > 0;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = brace.is_close(kind) or kind == .block_end;

        if (opens) {
            const heads = depth == 0 and kind == .block_start and !angled;

            if (heads) {
                found.head = heritage_head(emitter, keyword);
                found.open = scan;

                if (!heritage_filled(emitter, scan)) {
                    found.trailed = found.trailed or heritage_trailed(emitter, &found, scan);
                }

                return found;
            }

            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            const text = emitter.tokens[scan].text(emitter.source);

            if (jsx.jsxing(emitter, scan)) {
                scan = span.jsx_body(emitter, scan) orelse return null;

                continue;
            }

            if (walk.eql(text, "<")) {
                nested += 1;

                continue;
            }

            if (walk.eql(text, ">")) {
                nested = nested -| 1;

                continue;
            }

            if (angled) continue;
            if (emitter.tokens[scan].is_punctuation(.semicolon)) return null;

            heritage_worded(emitter, &found, scan);
        } else {}
    }

    return null;
}

fn heritage_opened(keyword: u32, interface: bool) Heritage {
    assert(keyword < core.memo_none);

    return .{
        .commented = false,
        .extends = null,
        .head = keyword,
        .implements = null,
        .interface = interface,
        .keyword = keyword,
        .open = keyword,
        .parted = false,
        .trailed = false,
    };
}

fn heritage_worded(emitter: *const Emitter, found: *Heritage, word: u32) void {
    assert(word < emitter.count);
    assert(found.keyword < word);

    const text = emitter.tokens[word].text(emitter.source);
    const extends = walk.eql(text, "extends");
    const clauses = extends or walk.eql(text, "implements");

    if (!clauses) {
        if (heritage_parted(emitter, found, word)) found.parted = true;

        return;
    }

    if (heritage_commented(emitter, word)) found.commented = true;
    if (heritage_trailed(emitter, found, word)) found.trailed = true;

    if (extends) {
        found.extends = word;
    } else {
        found.implements = word;
    }
}

fn heritage_commented(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const before = emit.back_of(emitter, word) orelse return false;
    if (emitter.tokens[before].kind != .comment) return false;
    return heritage_breaking(emitter, before);
}

fn heritage_trailed(emitter: *const Emitter, found: *const Heritage, word: u32) bool {
    assert(word < emitter.count);
    assert(found.keyword < word);

    if (!emitter.policy.chain_simples) return false;
    if (found.interface) return false;

    const before = emit.back_of(emitter, word) orelse return false;
    if (emitter.tokens[before].kind != .comment) return false;

    const coded = commenting.back(emitter, word) orelse return false;
    return coded != found.keyword;
}

fn heritage_filled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    const close = emit.closing(emitter, open) orelse return false;
    if (!emitter.policy.chain_simples) return emit.ahead_of(emitter, open) != close;

    const member = line.coding(emitter, open) orelse return false;
    return member != close;
}

fn heritage_breaking(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    const text = emitter.tokens[comment].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return true;

    const above = emit.back_of(emitter, comment) orelse return false;
    return body.parts_at(emitter, .{ .position = comment, .previous = above });
}

fn heritage_parted(emitter: *const Emitter, found: *const Heritage, comment: u32) bool {
    assert(comment < emitter.count);
    assert(found.keyword < comment);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[comment].kind != .comment) return false;

    const start = if (found.interface) found.extends else found.implements;
    if (start == null) return false;

    const after = emit.ahead_of(emitter, comment) orelse return false;
    if (emitter.tokens[after].kind == .block_start) return false;
    return heritage_breaking(emitter, comment);
}

fn heritage_grouped(held: *const Heritage) bool {
    assert(held.keyword <= held.open);
    assert(held.head <= held.keyword);

    if (held.commented) return true;
    if (held.trailed) return held.extends != null or held.implements != null;
    return if (held.interface) held.extends != null else held.implements != null;
}

fn heritage_split(emitter: *const Emitter, position: u32) ?bool {
    assert(position < emitter.count);

    if (!emitter.policy.heritage_parts) return null;

    const held = heritage_of(emitter, position) orelse return null;

    assert(held.open < emitter.count);

    if (!heritage_grouped(&held)) return false;
    if (heritage_led(emitter, &held, position)) return false;

    if (position == held.open) {
        if (held.interface) return false;
        if (!heritage_filled(emitter, held.open)) return false;
        return heritage_wide(emitter, &held);
    }

    const before = emit.back_of(emitter, position) orelse return null;
    const follows = emitter.tokens[before].kind == .comment;

    if (emitter.tokens[position].kind == .comment) {
        const leads = !follows and !heritage_breaking(emitter, position) and
            heritage_item(emitter, &held, position);

        if (!leads) return null;
    }

    if (follows) {
        if (heritage_seated(emitter, &held, position)) return false;
    }

    if (!held.interface) {
        if (heritage_item(emitter, &held, position)) return heritage_listed(emitter, &held);
    }

    if (heritage_angled(emitter, &held, position)) return false;
    return heritage_wide(emitter, &held);
}

fn heritage_seated(emitter: *const Emitter, held: *const Heritage, position: u32) bool {
    assert(position > 0);
    assert(position < emitter.count);

    const kind = emitter.tokens[position].kind;
    if (kind == .comment) return false;
    if (body.parts_at(emitter, .{ .position = position, .previous = position - 1 })) return false;
    return heritage_item(emitter, held, position);
}

fn heritage_angled(emitter: *const Emitter, held: *const Heritage, position: u32) bool {
    assert(position < emitter.count);
    assert(held.head < emitter.count);

    const clause = heritage_angled_clause(held);
    const matched = if (clause) |found| found == position else false;
    if (!matched) return false;

    const name = emit.ahead_of(emitter, held.keyword) orelse return false;
    const open = emit.ahead_of(emitter, name) orelse return false;
    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    const ahead = emit.ahead_of(emitter, close) orelse return false;
    if (ahead != position) return false;

    const level = line.level_at(emitter, held.head) orelse emitter.levels;
    const width = span.printed_columns(emitter, .{ .from = held.head, .to = close });

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn heritage_angled_clause(held: *const Heritage) ?u32 {
    if (held.interface) return held.extends;
    if (held.extends == null) return held.implements;
    return null;
}

pub fn broken(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const split = heritage_split(emitter, position) orelse return false;
    return split;
}

pub fn joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const split = heritage_split(emitter, position) orelse return false;
    return !split;
}

pub fn bodied(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.heritage_parts) return false;
    if (emitter.tokens[position].kind != .block_start) return false;

    const held = heritage_of(emitter, position) orelse return false;

    assert(held.open < emitter.count);

    const opened = held.open == position;
    if (!opened) return false;
    if (!heritage_grouped(&held)) return false;
    return heritage_wide(emitter, &held);
}

pub fn level_at(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (!emitter.policy.heritage_parts) return null;

    const held = heritage_of(emitter, position) orelse return null;

    assert(held.head < emitter.count);

    if (!heritage_grouped(&held)) return null;

    const level = line.level_at(emitter, held.head) orelse emitter.levels;
    if (position == held.open) return level;

    if (heritage_item(emitter, &held, position)) {
        assert(level + 2 < std.math.maxInt(u32));

        return level + 2;
    }

    assert(level + 1 < std.math.maxInt(u32));

    return level + 1;
}

pub fn both(emitter: *const Emitter, keyword: u32) bool {
    assert(keyword < emitter.count);

    const held = heritage_clauses(emitter, keyword, false) orelse return false;

    assert(held.keyword == keyword);

    return held.extends != null and held.implements != null;
}

fn heritage_head(emitter: *const Emitter, keyword: u32) u32 {
    assert(keyword < emitter.count);

    if (span.line_opened(emitter, keyword)) |head| return head;

    var head = keyword;

    for (0..heritage_scan_max) |_| {
        const before = emit.back_of(emitter, head) orelse break;
        const kind = emitter.tokens[before].kind;
        const closes_colon = kind.eql(.{ .punctuation = .colon });
        const closes_comma = kind.eql(.{ .punctuation = .comma });
        const closes_semicolon = kind.eql(.{ .punctuation = .semicolon });

        const stops = brace.is_open(kind) or brace.is_close(kind) or kind == .comment or
            closes_colon or closes_comma or closes_semicolon;

        if (stops) break;

        head = before;
    }

    assert(head <= keyword);

    return head;
}

fn heritage_wrapped(emitter: *const Emitter, held: *const Heritage) u32 {
    assert(held.keyword < emitter.count);

    if (!line.word_is(emitter, held.keyword, emitter.policy.declaration_words)) return 0;

    const word = emit.back_of(emitter, held.keyword) orelse return 0;

    assert(word < emitter.count);

    return @intFromBool(line.word_is(emitter, word, emitter.policy.construct_words));
}

fn heritage_listed(emitter: *const Emitter, held: *const Heritage) bool {
    assert(held.open < emitter.count);
    assert(emitter.options.indent_width > 0);

    if (held.interface) return false;

    const start = held.implements orelse return false;
    if (held.parted) return true;

    assert(start < held.open);

    const end = emit.back_of(emitter, held.open) orelse return false;
    const level = (line.level_at(emitter, held.head) orelse emitter.levels) + 1;
    const width = level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = start, .to = end },
    );

    return width > emitter.options.line_width;
}

fn heritage_wide(emitter: *const Emitter, held: *const Heritage) bool {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);
    assert(emitter.options.indent_width > 0);

    if (held.commented) return true;
    if (held.parted) return true;

    const base = if (lead.spread(emitter, held.keyword)) |found|
        found
    else blk: {
        const level = link.line_led(emitter, held.head) orelse emitter.levels;

        break :blk .{ held.head, level };
    };

    const from, const level = base;
    const close = emit.closing(emitter, held.open);
    const emptied = if (close) |found| emit.ahead_of(emitter, held.open) == found else false;

    const width = span.printed_columns(
        emitter,
        .{ .from = from, .to = held.open },
    ) + heritage_wrapped(emitter, held) +
        @intFromBool(emptied);

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

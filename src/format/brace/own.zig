const std = @import("std");
const assert = std.debug.assert;
const access = @import("access.zig");
const awaited = @import("awaited.zig");
const Token = @import("../../syntax.zig").Token;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const commenting = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const destructure = @import("destructure.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const headline = @import("headline.zig");
const hug = @import("hug.zig");
const ir = @import("../ir.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const key = @import("key.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const measure = @import("measure.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const targets = @import("targets.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const value = @import("value.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const AssignRun = struct {
    equals_count: u32,
    equals_lead: u32,
    equals_trail: u32,
};

const SourcedWalk = struct {
    scan: u32,
    opened: ?u32,
};

const SourcedStep = union(enum) {
    stepped,
    stopped,
    decided: bool,
};

const AssignWalk = struct {
    position: u32,
    bound: ?u32,
    breaks: bool,
    fluid_head: ?bool,
    inlined: bool,
    lowered: bool,
    unslight: bool,
    close: ?u32,
    opened: bool,
    prior: ?u32,
    scan: u32,
};

const AssignStep = union(enum) {
    stepped,
    refused,
    found: struct { u32, u32 },
};

const AssignBracket = struct {
    filled: bool,
    indexed: bool,
    lead: bool,
    poorly: bool,
};

const LeftRigidStep = union(enum) {
    scan: u32,
    stop: bool,
};

const ValueWrap = struct {
    argued: bool,
    listing: ?core.Frame,
    outer: ?core.Frame,
    paired: bool,
};

const BinaryRunEdge = struct {
    cacheable: bool,
    edge: u32,
    has_jumps: bool,
};

const ValueBranchScan = struct {
    end: u32,
    has_jumps: bool,
    owed_max: u32,
    result: ?u32,
};

const AnnotationArgument = enum { fresh, opening, named, mixed };

const AnnotationScan = struct {
    argument: AnnotationArgument,
    arguments: u32,
    brackets: u32,
    complex: bool,
    depth: u32,
    start: ?u32,
};

const ChainPoorlyStep = struct { scan: u32, chained: bool };

const binary_stops: [17][]const u8 = .{
    "%=",
    "&&=",
    "*=",
    ",",
    "+=",
    "-=",
    "/=",
    ":",
    ";",
    "=",
    "=>",
    "?",
    "??=",
    "case",
    "return",
    "throw",
    "||=",
};

const assign_operators: [20][]const u8 = .{
    "!=",
    "!==",
    "%",
    "&&",
    "*",
    "+",
    "-",
    "/",
    "<",
    "<=",
    "==",
    "===",
    ">",
    ">=",
    "as",
    "in",
    "instanceof",
    "satisfies",
    "??",
    "||",
};

const alias_paren_max: u32 = 8;
const annotation_scan_max: u32 = 256;
const assign_chain_max: u32 = 32;
const assign_call_scan_max: u32 = 32;
const assign_chain_min: u32 = 3;
const assign_left_max: u32 = 32;

const assign_modifiers: [9][]const u8 = .{
    "abstract",
    "accessor",
    "declare",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "static",
};

const assign_source_scan_max: u32 = 4096;
const binary_operator_max: u32 = 64;
const cast_trail_max: u32 = 8;
const cast_words: [2][]const u8 = .{ "as", "satisfies" };
const compound_refused: [6][]const u8 = .{ "!=", "!==", "<=", "==", "===", ">=" };
const ending_marks: [8][]const u8 = .{ ".", "<", ">", "[", "]", "|", "&", "," };
const flat_unaries: [5][]const u8 = .{ "!", "delete", "typeof", "void", "~" };
const logical_level_max: u32 = 3;

const property_modifiers: [5][]const u8 = .{
    "private",
    "protected",
    "public",
    "readonly",
    "override",
};

const comment_run_max: u32 = 16;
const required_whole_refused: [4][]const u8 = .{ "as", "satisfies", "in", "instanceof" };
const arrow_returned_max: u32 = 16;
const statement_words: [5][]const u8 = .{ "const", "declare", "export", "let", "var" };

pub fn hugs_body(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (assign_hugs(emitter, position)) {
        emitter.assign_hug = false;

        return emitter.document.push(.hugs);
    }

    if (list.spreads(emitter)) {
        if (emitter.nest[emitter.depth - 1].open == position) return;
    }

    if (emitter.tokens[position].kind != .block_start) return;
    if (!hugging(emitter, position)) return;

    const headed = heading(emitter, position) or cast_hug_bodied(emitter, position);
    if (headed) return emitter.document.push(.heads);
    return emitter.document.push(.hugs);
}

pub fn hugs_function(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (hug_functions(emitter, position)) try emitter.document.push(.hugs);
}

fn hug_functions(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const token = emitter.tokens[position];
    const parts = token.is_punctuation(.colon) or walk.is_open(token.kind) or
        line.word_is(emitter, position, &.{ "<", "=>" });
    if (!parts) return false;

    const opened = emitter.nest[emitter.depth - 1].open == position;
    const levels: u32 = if (opened) 2 else 1;
    if (emitter.depth < levels) return false;

    const outer = &emitter.nest[emitter.depth - levels];
    if (outer.hugged == 0) return false;
    if (position < outer.hugged) return false;
    return hug.function_parted(
        emitter,
        .{ .close = outer.close, .open = outer.open },
        outer.hugged,
    ) == position;
}

fn heading(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.body_owns) return false;

    const outer = hug_frame(emitter) orelse return false;
    if (ending(
        emitter,
        .{ .close = outer.close, .position = emitter.nest[emitter.depth - 1].close },
    )) return false;
    if (!call.hugged_first(
        emitter,
        .{ .close = outer.close, .open = outer.open, .position = position },
    )) return false;
    return functioned_first(emitter, outer.open);
}

fn functioned_first(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const opened = emit.ahead_of(emitter, open) orelse return false;
    const async_word = walk.eql(emitter.tokens[opened].text(emitter.source), "async");

    const head = if (async_word)
        emit.ahead_of(emitter, opened) orelse opened
    else
        opened;

    return walk.eql(emitter.tokens[head].text(emitter.source), "function");
}

fn assign_hugs(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.assign_hug) return false;
    if (emitter.depth == 0) return false;
    if (!assign_hugs_held(emitter, position)) return false;
    if (assign_hugs_indexed(emitter, position)) return false;
    if (assign_hugs_nested(emitter, position)) return false;
    if (list.bracket_slight(emitter, position)) return false;
    return assign_hugs_operated(emitter, position);
}

fn assign_hugs_held(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.open != position) return false;
    if (frame.spread == null) return false;

    for (0..emitter.assigns) |owed| {
        if (position < emitter.assigned[owed].close) return true;
    }

    return false;
}

fn assign_hugs_indexed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    if (!kind.eql(.{ .punctuation = .bracket_open })) return false;

    const before = emit.back_of(emitter, position) orelse return false;
    if (emitter.tokens[before].ends_a_value()) return true;
    if (!walk.eql(emitter.tokens[before].text(emitter.source), "!")) return false;

    const object = emit.back_of(emitter, before) orelse return false;
    return emitter.tokens[object].ends_a_value();
}

fn assign_hugs_nested(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth < 2) return false;

    const outer = emitter.nest[emitter.depth - 2].open;

    for (0..emitter.assigns) |owed| {
        const slot = emitter.assigned[owed];
        if (slot.equals >= outer) continue;
        if (outer >= position) continue;
        if (position >= slot.close) continue;
        return true;
    }

    return false;
}

fn assign_hugs_operated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    for (0..emitter.assigns) |owed| {
        const slot = emitter.assigned[owed];
        if (!assign_operated(emitter, .{ .close = slot.close, .equals = slot.equals })) return true;
    }

    return false;
}

fn assign_operated(emitter: *const Emitter, bounds: struct { close: u32, equals: u32 }) bool {
    assert(bounds.close < emitter.count);
    assert(bounds.equals < bounds.close);

    var depth: u32 = 0;
    var scan = bounds.equals + 1;

    for (0..emitter.count) |_| {
        if (scan >= bounds.close) return false;

        const token = emitter.tokens[scan];
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(token.kind) or token.kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            if (assign_operated_at(emitter, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn assign_operated_at(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    const text = token.text(emitter.source);

    if (walk.eql(text, "?")) {
        if (!tern.optional(emitter, scan)) return true;
    }

    if (token.is_punctuation(.colon)) return true;
    return word_listed(&assign_operators, text);
}

fn alias_commented_union(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const coded = value_commented(emitter, equals) orelse return null;
    const end = call.valued_semicolon(emitter, coded) orelse return null;
    var scan = coded;

    if (walk.eql(emitter.tokens[coded].text(emitter.source), "|")) return end;

    for (0..emitter.count) |_| {
        if (scan >= end) return null;

        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or kind == .block_start;

        if (opened) {
            const shut = join.closing_of(emitter, scan) orelse return null;

            scan = shut + 1;

            continue;
        }

        if (walk.eql(emitter.tokens[scan].text(emitter.source), "|")) return end;

        scan += 1;
    }

    return null;
}

fn value_sequenced(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;
    if (parameter_defaulted(emitter)) return null;
    if (assigning_refused(emitter, equals)) return null;

    const open = emit.ahead_of(emitter, equals) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    if (!bind.sequence_spread(emitter, open)) return null;

    if (emitter.brackets.enclosing_of(open)) |enclosing| {
        if (bind.destructures(emitter, enclosing)) return null;
    }

    const close = emitter.brackets.close_of(open) orelse return null;
    const end = emitter.brackets.code_after(close) orelse return null;
    const token = emitter.tokens[end];
    if (token.is_punctuation(.semicolon)) return end;
    if (walk.is_close(token.kind)) return end;
    if (!token.is_punctuation(.comma)) return null;
    if (emitter.depth > 0) return end;
    return if (bind.declares_item(emitter, end)) end else null;
}

pub fn value_continued(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const head = value_head(emitter, equals) orelse return null;
    const token = emitter.tokens[head];
    if (token.kind != .string) return null;
    if (std.mem.findScalar(u8, token.text(emitter.source), '\n') == null) return null;
    if (aliased(emitter, equals)) return null;
    if (assign_refused(emitter, equals)) return null;
    if (parameter_defaulted(emitter)) return null;
    if (assigning_refused(emitter, equals)) return null;

    const end = emit.ahead_of(emitter, head) orelse return null;
    const stop = emitter.tokens[end];
    const ended = stop.is_punctuation(.semicolon) or stop.is_punctuation(.comma) or
        stop.is_punctuation(.paren_close);

    if (!ended) return null;
    return end;
}

pub fn value_head(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return value_commented(emitter, equals) orelse emit.ahead_of(emitter, equals);
}

pub fn value_commented(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comment_suffix) return null;

    const head = emit.ahead_of(emitter, equals) orelse return null;
    if (emitter.tokens[head].kind != .comment) return null;

    const assigned = emitter.tokens[equals].is_punctuation(.assign) or
        compound_assign(emitter, equals);

    if (!assigned) return null;
    if (body.parts_at(emitter, .{ .position = head, .previous = equals })) return null;

    const coded = line.coding(emitter, equals) orelse return null;
    if (emit.roled(emitter, coded, brace.role_jsx_wrap)) return null;

    for (head..coded) |index| {
        const text = emitter.tokens[index].text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return null;
    }

    assert(coded > head);

    return coded;
}

pub fn value_broken(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (value_commented(emitter, equals) == null) return false;
    if (value_parted(emitter, equals) != null) return true;
    return alias_commented_union(emitter, equals) != null;
}

fn value_parted(emitter: *const Emitter, equals: u32) ?struct { binary: bool, end: u32 } {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const coded = value_commented(emitter, equals) orelse return null;
    const previous = emit.back_of(emitter, coded) orelse return null;

    assert(previous > equals);

    if (!body.parts_at(emitter, .{ .position = coded, .previous = previous })) return null;

    const end = call.valued_semicolon(emitter, coded) orelse return null;
    const stop = emit.back_of(emitter, end) orelse return null;
    const binary = stop > coded and valued_binary(emitter, .{ .head = coded, .stop = stop });

    return .{ .binary = binary, .end = end };
}

fn value_opened(emitter: *const Emitter) ?u32 {
    assert(emitter.assigns <= core.assign_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed > 0) {
        const wrapped = emitter.wrapped[emitter.wraps_owed - 1];

        if (wrapped.wrap == .valued) return wrapped.start;
    }

    if (emitter.assigns == 0) return null;
    return emitter.assigned[emitter.assigns - 1].equals;
}

pub fn value_led(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (emitter.tokens[step.previous].kind != .comment) return false;

    const equals = value_opened(emitter) orelse return false;
    if (step.previous < equals) return false;

    const coded = value_commented(emitter, equals) orelse return false;
    if (step.previous >= coded) return false;
    return step.position <= (line.coding(emitter, coded) orelse coded);
}

fn arrow_returned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.body_owns) return false;
    if (emitter.tokens[position].kind != .block_start) return false;

    var scan = position;

    for (0..arrow_returned_max) |_| {
        const held = emitter.brackets.code_before(scan) orelse return false;
        const token = emitter.tokens[held];

        if (walk.eql(token.text(emitter.source), "=>")) {
            const head = line.coding(emitter, held) orelse return false;
            if (functioned_first(emitter, held)) return true;
            return walk.eql(emitter.tokens[head].text(emitter.source), "class");
        }

        if (walk.is_open(token.kind)) return false;
        if (token.kind == .block_start) return false;
        if (token.is_punctuation(.comma)) return false;
        if (token.is_punctuation(.semicolon)) return false;

        scan = emitter.brackets.open_of(held) orelse held;
    }

    return false;
}

pub fn hugging(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth < 2) return false;

    const outer = hug_frame(emitter) orelse return false;
    const kind = emitter.tokens[position].kind;
    const braced = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });

    assert(outer.spread != null);

    if (!braced) return false;
    if (hug.cast_type_hugged(emitter, position)) return true;

    if (outer.hugged == position) {
        if (outer.cast_open != null) return false;
    }

    const close = join.closing_of(emitter, position);

    if (close) |held| {
        if (emit.ahead_of(emitter, position) == held) return false;
    } else if (emit.ahead_of(emitter, position) == null) {
        return false;
    } else {}

    if (arrow_returned(emitter, position)) return false;
    if (header_framed(emitter, outer.open)) return false;
    if (list.bracket_lookup(emitter, position)) return false;
    if (emitter.brackets.angles_at(position) > 0) return false;
    if (list.pattern_defaulted(emitter, outer.open)) return false;
    if (hug_signed(
        emitter,
        .{ .close = outer.close, .open = outer.open, .position = position },
    )) return false;

    const inner = emitter.nest[emitter.depth - 1];
    const ended = ending(emitter, .{ .close = outer.close, .position = inner.close });
    if (!ended) return hugging_first(emitter, &outer, position);
    return hugging_ended(emitter, &outer, position);
}

fn header_framed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.body_owns) return false;

    const word = emit.back_of(emitter, open) orelse return false;
    if (!line.word_is(emitter, word, &.{ "if", "switch", "while" })) return false;

    const before = emit.back_of(emitter, word) orelse return true;
    return !emitter.tokens[before].is_punctuation(.dot);
}

fn hug_signed(
    emitter: *const Emitter,
    bounds: struct { close: u32, open: u32, position: u32 },
) bool {
    assert(bounds.open < bounds.position);
    assert(bounds.position < bounds.close);

    if (!emitter.tokens[bounds.open].is_punctuation(.paren_open)) return false;

    const first = emitter.brackets.code_after(bounds.open) orelse return false;
    const decorated = unite.decorated_word(emitter, first) != null;
    const preceded = decorated or
        hug_preceded(emitter, .{ .open = bounds.open, .position = bounds.position });

    if (!preceded) return false;

    const after = emit.ahead_of(emitter, bounds.close) orelse return false;
    const bodied = emitter.tokens[after].kind == .block_start;

    if (!bodied) {
        const typed = emitter.tokens[after].is_punctuation(.colon);
        if (!typed) return false;
    }

    return list.signature_opens(emitter, bounds.open);
}

fn hug_preceded(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.open < bounds.position);
    assert(bounds.position < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.open + 1;

    while (scan < bounds.position) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(kind) or kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.comma)) return true;
        } else {}
    }

    return false;
}

fn hugging_ended(emitter: *const Emitter, outer: *const core.Frame, position: u32) bool {
    assert(position < emitter.count);
    assert(outer.open < position);

    const written = emit.word_before(emitter, position) orelse return false;
    const assertion = hugging_assertion(emitter, outer, written);
    const before = assertion orelse written;

    if (emitter.tokens[before].is_punctuation(.comma)) {
        return hugging_listed(
            emitter,
            .{ .before = before, .open = outer.open, .position = position },
            assertion != null,
        );
    }

    const casted = cast_tailed(emitter, position);

    if (before == outer.open) {
        return !casted or list.calling(emitter, outer.open);
    }

    if (emitter.tokens[before].is_punctuation(.colon)) {
        if (span.type_framed(emitter, position)) {
            const shut = join.closing_of(emitter, position);
            const after = if (shut) |held| emit.ahead_of(emitter, held) else null;
            const ended = after == outer.close or
                (after != null and emitter.tokens[after.?].is_punctuation(.comma) and
                    emit.ahead_of(emitter, after.?) == outer.close);

            if (ended) {
                const count =
                    wide.element_count(emitter, .{ .close = outer.close, .open = outer.open });

                if (count == 1) return hugging_typed(
                    emitter,
                    .{ .open = outer.open, .position = position },
                );
            }
        }

        if (tern.ternary_within(emitter, .{ .colon = before, .stop = outer.open })) return false;
    }

    if (cast_braced(emitter, before)) return false;

    const head = call.argument_start(emitter, .{ .open = outer.open, .position = position });

    if (body_refused(emitter, before)) return false;
    if (!emitter.policy.body_owns) return false;
    if (head >= position) return false;
    if (casted) return cast_function_hugged(emitter, head, outer);
    return hug_functioned(emitter, head, outer);
}

fn cast_function_hugged(emitter: *const Emitter, head: u32, outer: *const core.Frame) bool {
    assert(head < emitter.count);
    assert(emitter.depth >= 2);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.nest[emitter.depth - 2].open != outer.open) return false;

    const text = emitter.tokens[head].text(emitter.source);
    if (walk.eql(text, "function")) return true;
    if (!walk.eql(text, "async")) return false;

    const after = emit.ahead_of(emitter, head) orelse return false;
    return walk.eql(emitter.tokens[after].text(emitter.source), "function");
}

fn hug_functioned(emitter: *const Emitter, head: u32, outer: *const core.Frame) bool {
    assert(head < emitter.count);
    assert(outer.close < emitter.count);

    if (call.functioned(emitter, .{ .from = head, .to = outer.close })) return true;
    return cast_functioned(emitter, head);
}

pub fn cast_functioned(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[head].is_punctuation(.paren_open)) return false;

    const shut = emitter.brackets.close_of(head) orelse return false;
    const word = emit.ahead_of(emitter, shut) orelse return false;
    if (!word_listed(&cast_words, emitter.tokens[word].text(emitter.source))) return false;

    const inner = emit.ahead_of(emitter, head) orelse return false;
    return call.functioned(emitter, .{ .from = inner, .to = shut });
}

fn body_refused(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.depth >= 2);

    const inner = emitter.nest[emitter.depth - 2];
    if (list.value_assigned(emitter, .{ .close = inner.close, .open = inner.open })) return true;
    return span.wrapping_operator(emitter, before);
}

fn cast_braced(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return word_listed(&cast_words, emitter.tokens[before].text(emitter.source));
}

pub fn wrapper_paren(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(frame.close < emitter.count);

    if (frame.close <= frame.open) return false;
    return wrapper_parens(emitter, .{ .close = frame.close, .open = frame.open });
}

fn wrapper_called(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const last = emit.back_of(emitter, pair.close) orelse return false;
    if (wrapper_called_at(emitter, .{ .held = last, .open = pair.open })) return true;

    var scan = last;

    for (0..core.define_scan_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);

        if (word_listed(&cast_words, text)) {
            const before = emit.back_of(emitter, scan) orelse return false;
            return wrapper_called_at(emitter, .{ .held = before, .open = pair.open });
        }

        if (!wrapper_called_typed(token, text)) return false;

        const held = emit.back_of(emitter, scan) orelse return false;
        if (held <= pair.open) return false;

        scan = held;
    }

    return false;
}

fn wrapper_called_at(emitter: *const Emitter, bounds: struct { held: u32, open: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.open < emitter.count);

    if (!emitter.tokens[bounds.held].is_punctuation(.paren_close)) return false;

    const inner = emitter.brackets.open_of(bounds.held) orelse return false;
    if (inner <= bounds.open) return false;
    return list.calling(emitter, inner);
}

fn wrapper_called_typed(token: Token, text: []const u8) bool {
    assert(text.len == token.length);
    assert(token.kind != .newline);

    if (token.kind == .identifier) return true;
    if (token.kind == .keyword) return true;
    return word_listed(&ending_marks, text);
}

pub fn wrapper_parens(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (head >= pair.close) return false;
    if (wrapper_parens_bodied(emitter, pair)) return true;
    if (wrapper_parens_arrow_object(emitter, pair)) return true;
    if (wrapper_parens_called(
        emitter,
        .{ .close = pair.close, .head = head, .open = pair.open },
    )) return true;

    const kind = emitter.tokens[head].kind;
    const framed = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!framed) return false;
    return join.closing_of(emitter, head) == wrapper_tail(emitter, pair);
}

fn wrapper_parens_bodied(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const last = emit.back_of(emitter, pair.close) orelse return false;
    if (emitter.tokens[last].kind != .block_end) return false;

    const inner = emitter.brackets.open_of(last) orelse return false;
    return inner > pair.open;
}

fn wrapper_parens_arrow_object(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const last = emit.back_of(emitter, pair.close) orelse return false;
    if (!emitter.tokens[last].is_punctuation(.paren_close)) return false;

    const inner = emitter.brackets.open_of(last) orelse return false;
    if (inner <= pair.open) return false;
    return wrapper_parens_arrowed(emitter, .{ .inner = inner, .last = last });
}

fn wrapper_parens_arrowed(emitter: *const Emitter, bounds: struct { inner: u32, last: u32 }) bool {
    assert(bounds.inner < bounds.last);
    assert(bounds.last < emitter.count);

    const held = emit.back_of(emitter, bounds.inner) orelse return false;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "=>")) return false;

    const curly = emit.ahead_of(emitter, bounds.inner) orelse return false;
    if (emitter.tokens[curly].kind != .block_start) return false;
    return join.closing_of(emitter, curly) == emit.back_of(emitter, bounds.last);
}

fn wrapper_parens_called(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.head < emitter.count);

    if (bounds.head == bounds.close) return false;
    if (wrapper_parens_commented(emitter, bounds.open)) return false;
    return wrapper_called(emitter, .{ .close = bounds.close, .open = bounds.open });
}

fn wrapper_parens_commented(emitter: *const Emitter, open: u32) bool {
    assert(open <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = open;

    for (0..open) |_| {
        scan -= 1;

        const token = emitter.tokens[scan];
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;
        return token.kind == .comment;
    }

    return false;
}

fn wrapper_tail(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const last = emit.back_of(emitter, pair.close) orelse return null;
    var scan = last;

    for (0..core.define_scan_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);

        if (word_listed(&cast_words, text)) {
            const before = emit.back_of(emitter, scan) orelse return null;
            if (before <= pair.open) return null;
            return before;
        }

        if (!wrapper_called_typed(token, text)) return last;

        const held = emit.back_of(emitter, scan) orelse return last;
        if (held <= pair.open) return last;

        scan = held;
    }

    return last;
}

pub fn switch_framed(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const frame = switch_framed_find(emitter, word) orelse return false;
    if (frame.kind != .block_start) return false;
    return switch_framed_named(emitter, frame.open);
}

fn switch_framed_find(emitter: *const Emitter, word: u32) ?core.Frame {
    assert(word < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    emitter.statements.contextual = true;

    var held = emitter.depth;

    for (0..emitter.depth) |_| {
        held -= 1;

        const frame = emitter.nest[held];

        if (frame.open < word) {
            if (word < frame.close) return frame;
        }
    }

    return null;
}

fn switch_framed_named(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.paren_close)) return false;

    const paren = emitter.brackets.open_of(held) orelse return false;
    const name = emit.back_of(emitter, paren) orelse return false;

    return walk.eql(emitter.tokens[name].text(emitter.source), "switch");
}

fn hugging_assertion(emitter: *const Emitter, outer: *const core.Frame, written: u32) ?u32 {
    assert(written < emitter.count);
    assert(outer.open < emitter.count);

    if (!walk.eql(emitter.tokens[written].text(emitter.source), ">")) return null;

    const held = list.opening(emitter, .{ .depth = 1, .position = written }) orelse return null;

    assert(held < written);

    if (held == outer.open) return held;
    if (emitter.tokens[held].is_punctuation(.comma)) return held;
    return null;
}

fn hugging_typed(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.open < bounds.position);
    assert(bounds.position < emitter.count);

    if (list.mapped_name(emitter, bounds.position) != null) return false;
    return !property_parameter(emitter, .{ .open = bounds.open, .position = bounds.position });
}

fn hugging_listed(
    emitter: *const Emitter,
    bounds: struct { before: u32, open: u32, position: u32 },
    asserted: bool,
) bool {
    assert(bounds.open < bounds.before);
    assert(bounds.before < bounds.position);
    assert(emitter.tokens[bounds.before].is_punctuation(.comma));

    const kind = emitter.tokens[bounds.position].kind;
    var concise = false;

    if (emitter.policy.chain_simples) {
        if (kind.eql(.{ .punctuation = .bracket_open })) {
            if (join.closing_of(emitter, bounds.position)) |held| {
                concise = list.numeric(emitter, .{ .close = held, .position = bounds.position });
            }
        }
    }

    if (concise) return false;
    if (asserted) return true;
    if (cast_tailed(emitter, bounds.position)) return !hugging_cast_alike(
        emitter,
        .{ .before = bounds.before, .open = bounds.open, .position = bounds.position },
    );

    if (hugging_hooked_array(
        emitter,
        .{ .before = bounds.before, .open = bounds.open },
        kind,
    )) return false;

    const preceded = key.preceding(emitter, bounds.before) orelse return true;
    return !preceded.eql(kind);
}

fn hugging_hooked_array(
    emitter: *const Emitter,
    bounds: struct { before: u32, open: u32 },
    kind: Token.Kind,
) bool {
    assert(bounds.open < bounds.before);
    assert(bounds.before < emitter.count);

    if (!emitter.policy.arrow_bodies) return false;
    if (!kind.eql(.{ .punctuation = .bracket_open })) return false;
    if (!emitter.tokens[bounds.open].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, bounds.open)) return false;

    const close = join.closing_of(emitter, bounds.open) orelse return false;
    if (wide.element_count(emitter, .{ .close = close, .open = bounds.open }) != 2) return false;

    const head = emit.ahead_of(emitter, bounds.open) orelse return false;
    if (head >= bounds.before) return false;

    const word = if (line.word_is(emitter, head, &.{"async"}))
        emit.ahead_of(emitter, head) orelse return false
    else
        head;

    if (line.word_is(emitter, word, &.{"function"})) return false;
    return call.functioned(emitter, .{ .from = head, .to = bounds.before });
}

fn hugging_cast_alike(
    emitter: *const Emitter,
    bounds: struct { before: u32, open: u32, position: u32 },
) bool {
    assert(bounds.open < bounds.before);
    assert(bounds.before < bounds.position);

    const shut = join.closing_of(emitter, bounds.position) orelse return false;
    const word = emit.ahead_of(emitter, shut) orelse return false;
    const start = call.argument_start(emitter, .{ .open = bounds.open, .position = bounds.before });
    if (start >= bounds.before) return false;

    const held = call.argument_cast(emitter, .{ .from = start, .to = bounds.before }) orelse
        return false;
    return walk.eql(held, emitter.tokens[word].text(emitter.source));
}

fn cast_tailed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const shut = join.closing_of(emitter, position) orelse return false;
    const held = emit.ahead_of(emitter, shut) orelse return false;

    assert(held > shut);

    const text = emitter.tokens[held].text(emitter.source);
    return walk.eql(text, "as") or walk.eql(text, "satisfies");
}

fn property_parameter(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.open < bounds.position);
    assert(bounds.position < emitter.count);

    const start =
        call.argument_start(emitter, .{ .open = bounds.open, .position = bounds.position });
    const text = emitter.tokens[start].text(emitter.source);

    for (property_modifiers) |modifier| {
        if (walk.eql(text, modifier)) return true;
    }

    return false;
}

fn hugging_first(emitter: *const Emitter, outer: *const core.Frame, position: u32) bool {
    assert(position < emitter.count);
    assert(outer.open < emitter.count);

    if (!emitter.policy.body_owns) return false;

    assert(emitter.depth >= 2);

    const frame = emitter.nest[emitter.depth - 2];
    if (parameters_frame(emitter, .{ .frame = &frame, .outer = outer })) return false;
    return call.hugged_first(
        emitter,
        .{ .close = outer.close, .open = outer.open, .position = position },
    );
}

fn parameters_frame(
    emitter: *const Emitter,
    frames: struct { frame: *const core.Frame, outer: *const core.Frame },
) bool {
    assert(frames.frame.close < emitter.count);
    assert(frames.outer.open < emitter.count);

    if (!frames.frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frames.frame.open == frames.outer.open) return false;

    const held = emit.ahead_of(emitter, frames.frame.close) orelse return false;
    const token = emitter.tokens[held];
    if (token.kind == .block_start) return true;
    if (token.is_punctuation(.colon)) return true;
    return walk.eql(token.text(emitter.source), "=>");
}

pub fn ending(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    const next = emit.ahead_of(emitter, cursor.position) orelse return false;
    const open = emitter.brackets.open_of(cursor.position);
    const bodied = if (open) |held| cast_hug_bodied(emitter, held) else false;
    const owned = bodied and emitter.policy.body_owns;
    const word =
        if (owned) paren_closed(emitter, .{ .close = cursor.close, .position = next }) else next;
    const cast = word_listed(&cast_words, emitter.tokens[word].text(emitter.source));
    const from = if (cast) emit.ahead_of(emitter, word) else next;

    return ending_scan(emitter, cursor, from, cast);
}

fn ending_scan(emitter: *const Emitter, cursor: core.Cursor, from: ?u32, cast: bool) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);
    if (from) |held| assert(held < emitter.count);

    var angles: u32 = 0;
    var brackets: u32 = 0;
    var scan = from;

    for (0..emitter.count) |_| {
        const held = scan orelse return false;
        if (held == cursor.close) return true;

        const token = emitter.tokens[held];

        if (emitter.policy.body_owns) {
            if (token.is_punctuation(.paren_close)) {
                scan = emit.ahead_of(emitter, held);

                continue;
            }
        }

        const text = token.text(emitter.source);
        const nested = angles > 0 or brackets > 0;

        if (!nested) {
            if (token.is_punctuation(.comma)) return emit.ahead_of(emitter, held) == cursor.close;
        }

        if (!cast) return false;

        const grouped = token.kind == .block_start or token.is_punctuation(.paren_open);

        if (grouped) {
            const shut = join.closing_of(emitter, held) orelse return false;

            scan = emit.ahead_of(emitter, shut);

            continue;
        }

        if (!ending_typed(token, text, nested)) return false;

        emit.opened_type(text, .{ .angles = &angles, .brackets = &brackets });
        scan = emit.ahead_of(emitter, held);
    }

    return false;
}

fn ending_typed(token: Token, text: []const u8, nested: bool) bool {
    assert(text.len == token.length);
    if (token.kind == .identifier) assert(text.len > 0);

    if (token.kind == .identifier) return true;
    if (token.kind == .keyword) return true;
    if (nested) return true;
    if (token.kind == .number) return true;
    if (token.kind == .string) return true;
    return word_listed(&ending_marks, text);
}

pub fn cast_hug_head(emitter: *const Emitter, curly: u32) ?u32 {
    assert(curly < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!cast_hug_bodied(emitter, curly)) return null;

    const before = emit.back_of(emitter, curly) orelse return null;

    const close = if (walk.eql(emitter.tokens[before].text(emitter.source), "=>"))
        emit.back_of(emitter, before) orelse return null
    else
        before;

    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const parameters = emitter.brackets.open_of(close) orelse return null;
    if (emit.ahead_of(emitter, parameters) == close) return null;
    return parameters;
}

fn cast_hug_seat(emitter: *const Emitter, curly: u32) u32 {
    assert(curly < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return curly;

    const paren = emit.back_of(emitter, curly) orelse return curly;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return curly;

    const arrow = emit.back_of(emitter, paren) orelse return curly;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return curly;

    const shut = emitter.brackets.close_of(curly) orelse return curly;
    const close = emitter.brackets.close_of(paren) orelse return curly;
    return if (emit.ahead_of(emitter, shut) == close) paren else curly;
}

fn cast_hug_bodied(emitter: *const Emitter, curly: u32) bool {
    assert(curly < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const seat = cast_hug_seat(emitter, curly);
    const held = emit.back_of(emitter, seat) orelse return false;
    const arrowed = walk.eql(emitter.tokens[held].text(emitter.source), "=>");
    const functioned = arrowed or emitter.tokens[held].is_punctuation(.paren_close);
    if (!functioned) return false;

    const shut = emitter.brackets.close_of(seat) orelse return false;
    const paren = emit.ahead_of(emitter, shut) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(paren) orelse return false;
    if (list.calling(emitter, open)) return false;

    const word = emit.ahead_of(emitter, paren) orelse return false;
    return word_listed(&cast_words, emitter.tokens[word].text(emitter.source));
}

pub fn bodied_value(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    return bodied_head(emitter, cursor) != null;
}

fn bodied_head(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (!emitter.policy.body_owns) return null;

    var scan = cursor.position + 1;

    for (0..emitter.count) |_| {
        if (scan >= cursor.close) return null;

        const kind = emitter.tokens[scan].kind;

        if (kind.eql(.{ .punctuation = .paren_open })) {
            if (bodied_head_wrapped(emitter, scan)) {
                assert(scan <= emitter.count);

                return scan;
            }
        }

        if (kind == .block_start) {
            if (bodied_head_braced(emitter, scan)) {
                assert(scan <= emitter.count);

                return scan;
            }
        }

        scan += 1;
    }

    return null;
}

fn bodied_head_wrapped(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = join.closing_of(emitter, scan) orelse return false;
    return wrapper_parens(emitter, .{ .close = held, .open = scan });
}

fn bodied_head_braced(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, scan) orelse return body.bodied_brace(emitter, scan);
    if (emitter.tokens[held].kind == .block_end) return false;
    return body.bodied_brace(emitter, scan);
}

fn paren_closed(emitter: *const Emitter, cursor: core.Cursor) u32 {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    var scan = cursor.position;

    while (scan != cursor.close) {
        if (!emitter.tokens[scan].is_punctuation(.paren_close)) break;

        const held = emit.ahead_of(emitter, scan) orelse break;

        assert(held > scan);

        scan = held;
    }

    return scan;
}

fn hug_frame(emitter: *const Emitter) ?core.Frame {
    assert(emitter.depth > 0);
    assert(emitter.depth <= brace.nest_depth_max);

    var held = emitter.depth - 1;

    while (held > 0) {
        held -= 1;

        const frame = emitter.nest[held];

        assert(held < emitter.depth);

        if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;
        if (frame.spread != null) return frame;
        if (!emitter.policy.body_owns) return null;
    }

    return null;
}

pub fn comment_assigned(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.line_first <= emitter.count);

    const prior = emit.back_of(emitter, position) orelse return null;
    const token = emitter.tokens[prior];

    assert(prior < position);

    if (!emitter.policy.assign_groups) return null;
    if (token.kind != .comment) return null;

    const above = split.coded_at(emitter, prior) orelse return null;
    const arrowed = walk.eql(emitter.tokens[above].text(emitter.source), "=>");
    const lined = std.mem.startsWith(u8, token.text(emitter.source), "//");

    if (!lined) {
        if (!body.parts_at(emitter, .{ .position = position, .previous = prior })) return null;
    }

    if (!arrowed) {
        if (!assign_operator(emitter, above)) return null;
        if (!lined) return value_wrapped_level(emitter, above);
    }

    const head = emit.ahead_of(emitter, above) orelse return null;
    if (emitter.line_first == head) return null;
    if (span.line_opened(emitter, head) == head) return null;

    const held = line.at(emitter, above) orelse return null;
    if (arrowed) return held.level;
    if (comment_assigned_wrapped(emitter, above)) return held.level;
    if (walk.eql(emitter.tokens[held.start - 1].text(emitter.source), "|")) return held.level;

    const level = held.level + 1;

    assert(level <= emitter.count);

    return level;
}

fn value_wrapped_level(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.comment_suffix) return null;
    if (emitter.wraps_owed == 0) return null;

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];
    if (wrapped.wrap != .valued) return null;
    if (wrapped.start != equals) return null;

    const held = line.at(emitter, equals) orelse return null;

    return held.level;
}

fn comment_assigned_wrapped(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const owed = emitter.wraps_owed - 1;
    return emitter.wraps_armed[owed] and emitter.wrapped[owed].start == equals;
}

fn value_cast(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emit.ahead_of(emitter, close);

    for (0..cast_trail_max) |_| {
        const held = scan orelse break;

        if (emit.is_dot(emitter, held)) {
            const name = emit.ahead_of(emitter, held) orelse return false;

            scan = emit.ahead_of(emitter, name);

            continue;
        }

        if (walk.eql(emitter.tokens[held].text(emitter.source), "!")) {
            scan = emit.ahead_of(emitter, held);

            continue;
        }

        if (emitter.tokens[held].is_punctuation(.bracket_open)) {
            const shut = join.closing_of(emitter, held) orelse return false;

            scan = emit.ahead_of(emitter, shut);

            continue;
        }

        break;
    }

    const next = scan orelse return false;
    return word_listed(&cast_words, emitter.tokens[next].text(emitter.source));
}

pub fn arrow_typed_ahead(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(walk.is_close(emitter.tokens[close].kind));

    if (!arrow_signed(emitter, close)) return null;

    const angles = emitter.brackets.angles_at(close);
    var depth: u32 = 0;
    var scan = close;

    for (0..core.define_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return null;
        const token = emitter.tokens[held];

        assert(held > scan);

        if (bind.bracket_opens(emitter, held)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (walk.eql(token.text(emitter.source), "=>")) return held;

            const listed = emitter.brackets.angles_at(held) > angles;

            if (!listed) {
                const separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
                if (separated) return null;
            }
        } else {}

        scan = held;
    }

    return null;
}

pub fn arrow_signed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(walk.is_close(emitter.tokens[close].kind));

    const held = line.coding(emitter, close) orelse return false;
    const token = emitter.tokens[held];

    assert(held > close);

    if (token.is_punctuation(.colon)) return tern.return_colon(emitter, held);
    return walk.eql(token.text(emitter.source), "=>");
}

fn arrow_headed(emitter: *const Emitter, bounds: struct { arrow: u32, head: u32 }) ?u32 {
    assert(bounds.head < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    var open = bounds.head;

    if (walk.eql(emitter.tokens[open].text(emitter.source), "async")) {
        open = emit.ahead_of(emitter, open) orelse return null;
    }

    if (walk.eql(emitter.tokens[open].text(emitter.source), "<")) {
        open = arrow_headed_angled(emitter, .{ .arrow = bounds.arrow, .open = open });
    }

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const shut = join.closing_of(emitter, open) orelse return null;
    if (shut >= bounds.arrow) return null;
    return open;
}

fn arrow_headed_angled(emitter: *const Emitter, bounds: struct { arrow: u32, open: u32 }) u32 {
    assert(bounds.open < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    const closed = arrow_headed_closed(emitter, .{ .arrow = bounds.arrow, .open = bounds.open });

    if (closed) |after| {
        if (after < bounds.arrow) return after;
    }

    var scan = bounds.open + 1;

    for (0..emitter.count) |_| {
        if (scan >= bounds.arrow) break;
        if (emitter.brackets.angles_at(scan) == 0) break;

        scan += 1;
    }

    assert(scan <= emitter.count);

    return scan;
}

fn arrow_headed_closed(emitter: *const Emitter, bounds: struct { arrow: u32, open: u32 }) ?u32 {
    assert(bounds.open < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    const close = join.angle_close(emitter, bounds.open) orelse return null;
    return emit.ahead_of(emitter, close);
}

pub fn valued_arrow(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) ?u32 {
    assert(bounds.position < bounds.end);
    assert(bounds.end < emitter.count);

    if (!emitter.policy.arrow_bodies) return null;

    const head = emit.ahead_of(emitter, bounds.position) orelse return null;
    if (head >= bounds.end) return null;
    if (!call.functioned(emitter, .{ .from = head, .to = bounds.end })) return null;

    const angles = emitter.brackets.angles_at(bounds.position);
    var depth: u32 = 0;
    var scan = head;

    for (0..emitter.count) |_| {
        if (scan >= bounds.end) return null;

        const token = emitter.tokens[scan];
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(token.kind) or token.kind == .block_end;
        const level = depth == 0 and emitter.brackets.angles_at(scan) <= angles;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (level) {
            if (walk.eql(token.text(emitter.source), "=>")) {
                return valued_arrow_at(emitter, .{ .end = bounds.end, .head = head, .scan = scan });
            }
        } else {}

        scan += 1;
    }

    return null;
}

fn valued_arrow_at(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, scan: u32 },
) ?u32 {
    assert(bounds.head < bounds.scan);
    assert(bounds.scan < bounds.end);

    const body_start = emit.ahead_of(emitter, bounds.scan) orelse return null;
    if (body_start >= bounds.end) return null;
    if (call.bodied_arrow(emitter, .{ .end = bounds.end, .head = body_start })) return null;
    return arrow_headed(emitter, .{ .arrow = bounds.scan, .head = bounds.head }) orelse bounds.scan;
}

pub fn trailed_comma(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (core.memo_flag(emitter, .trailed_comma, position)) |answer| return answer;

    const held = trailed_comma_scanned(emitter, position);

    core.memo_store_flag(emitter, .trailed_comma, position, held);

    return held;
}

fn trailed_comma_scanned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!emitter.policy.comma_adds) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (walk.substituting(emitter.source, emitter.tokens[frame.open])) return false;
    if (split.headed(emitter, frame.open)) return false;
    if (list.paren_grouped(emitter, .{ .close = frame.close, .open = frame.open })) return false;

    const comment = emit.ahead_of(emitter, position) orelse return false;
    const comment_text = emitter.tokens[comment].text(emitter.source);
    const comment_lined = std.mem.startsWith(u8, comment_text, "//");

    if (emitter.tokens[comment].kind != .comment) return false;

    if (!comment_lined) {
        if (!body.parts_at(emitter, .{ .position = comment, .previous = position })) return false;
    }

    const trail = comment_trail(emitter, comment);
    if (emit.ahead_of(emitter, trail) != frame.close) return false;
    if (!sole.listed(emitter, frame.close)) return false;
    if (span.spread_rest(emitter, frame.close)) return false;
    if (bind.rested_run(emitter, frame.close)) return false;

    if (!list.spreads(emitter)) {
        if (!body.parts_at(
            emitter,
            .{ .position = frame.close, .previous = position },
        )) return false;
    }

    const kind = emitter.tokens[position].kind;
    if (kind.eql(.{ .punctuation = .comma })) return false;
    if (kind.eql(.{ .punctuation = .semicolon })) return false;
    if (kind == .comment) return trailed_comment(emitter, position);
    return !walk.is_open(kind);
}

fn trailed_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    var scan = position;

    for (0..comment_run_max) |_| {
        const token = emitter.tokens[scan];
        const before = emit.back_of(emitter, scan) orelse return false;

        if (!std.mem.startsWith(u8, token.text(emitter.source), "/*")) return false;
        if (body.parts_at(emitter, .{ .position = scan, .previous = before })) return false;

        if (emitter.tokens[before].kind != .comment) {
            const held = emitter.tokens[before].kind;
            if (held.eql(.{ .punctuation = .comma })) return false;
            if (held.eql(.{ .punctuation = .semicolon })) return false;
            return !walk.is_open(held);
        }

        scan = before;
    }

    return false;
}

fn comment_trail(emitter: *const Emitter, comment: u32) u32 {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    var trail = comment;

    for (0..comment_run_max) |_| {
        const held = emit.ahead_of(emitter, trail) orelse break;
        if (emitter.tokens[held].kind != .comment) break;

        trail = held;
    }

    assert(trail >= comment);

    return trail;
}

fn assign_chain(emitter: *const Emitter, prior: u32) ?u32 {
    assert(prior < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.assign_groups) return null;
    if (!emitter.tokens[prior].is_punctuation(.assign)) return null;
    if (!line.statement_level(emitter)) return null;

    const head = assign_chain_head(emitter, prior) orelse return null;
    const end = span.statement_stop(emitter, head) orelse return null;
    if (prior > end) return null;

    const run = assign_chain_scan(emitter, .{ .end = end, .head = head });
    if (run.equals_count < assign_chain_min) return null;

    const bodied = span.spread_breaks(emitter, .{ .from = head, .to = end }) or
        assign_chain_parted(emitter, .{ .end = end, .head = head });

    if (!bodied) {
        const width = assign_chain_seat(emitter, head) * emitter.options.indent_width +
            span.printed_columns(emitter, .{ .from = head, .to = end });

        if (width <= emitter.options.line_width) return null;
    }

    const levels = 1 + @as(u32, @intFromBool(prior == run.equals_trail));

    assert(levels <= run.equals_count);

    return levels;
}

fn assign_chain_parted(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.end);
    assert(bounds.end <= emitter.count);

    for (bounds.head..bounds.end) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (call.object_parted(emitter, scan)) return true;
    }

    return false;
}

fn assign_chain_head(emitter: *const Emitter, prior: u32) ?u32 {
    assert(prior < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var head = edge.statement_head(emitter, prior) orelse return null;

    for (0..emitter.count) |_| {
        if (head >= prior) break;
        if (emitter.tokens[head].kind != .comment) break;

        head = emit.ahead_of(emitter, head) orelse return null;
    }

    return head;
}

fn assign_chain_scan(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) AssignRun {
    assert(bounds.head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var run: AssignRun = .{ .equals_count = 0, .equals_lead = 0, .equals_trail = 0 };
    var depth: u32 = 0;
    var scan = bounds.head;

    for (0..emitter.count) |_| {
        if (scan >= bounds.end) break;

        if (call.spanned_body(emitter, scan)) |held| {
            scan = held + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(kind) or kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            const equals = kind.eql(.{ .punctuation = .assign }) and
                emitter.brackets.angles_at(scan) == 0;

            if (equals) {
                if (run.equals_count == 0) run.equals_lead = scan;

                run.equals_count += 1;
                run.equals_trail = scan;
            }
        } else {}

        scan += 1;
    }

    assert(run.equals_lead <= run.equals_trail);

    return run;
}

fn assign_chain_seat(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.levels <= ir.indent_depth_max);

    const led = link.line_led(emitter, head) orelse return emitter.levels;
    return @max(led, emitter.levels);
}

pub fn assign_chain_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const prior = line.coded(emitter) orelse return null;

    assert(prior < emitter.count);

    const steps = assign_chain(emitter, prior) orelse return null;

    assert(emitter.levels + steps < std.math.maxInt(u32));

    return emitter.levels + steps;
}

pub fn assign_runs(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.tokens[step.position].kind == .comment) return false;

    const steps = assign_chain(emitter, step.prior) orelse return false;
    return steps > 0;
}

pub fn assign_body_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    const token = emitter.tokens[step.prior];

    if (!emitter.policy.assign_groups) return false;
    if (!token.is_punctuation(.assign)) return false;
    if (!walk.eql(token.text(emitter.source), "=")) return false;
    if (assign_runs(emitter, step)) return false;
    if (assign_body_bodied(emitter, step.position)) return true;
    if (assign_call_joined(emitter, .{ .equals = step.prior, .head = step.position })) return true;
    return assign_chain_joined(emitter, .{ .equals = step.prior, .head = step.position });
}

fn assign_body_bodied(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    const opened = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!opened) return false;

    const close = join.closing_of(emitter, position) orelse return false;
    return bodied_value(emitter, .{ .close = close, .position = position });
}

fn assign_chain_joined(emitter: *const Emitter, bounds: struct { equals: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.equals < emitter.count);

    if (span.assign_breaks(emitter, bounds.equals)) return false;
    if (assigning(emitter, bounds.equals) != null) return false;

    const paren = emitter.tokens[bounds.head].is_punctuation(.paren_open);
    const grouped = paren and assign_chain_grouped(emitter, bounds.head);
    var scan = bounds.head;

    for (0..assign_call_scan_max) |_| {
        if (emit.is_dot(emitter, scan)) {
            if (span.chain_parts(emitter, .{ .position = scan, .previous = scan })) {
                return !chain_filled(emitter, if (grouped) bounds.head + 1 else scan);
            }
        }

        const opening = paren and scan == bounds.head;

        if (opening) {
            scan = join.closing_of(emitter, scan) orelse scan;
        } else {
            const token = emitter.tokens[scan];

            const walked = token.kind == .identifier or emit.is_dot(emitter, scan) or
                walk.eql(token.text(emitter.source), "this");

            if (!walked) return false;
        }

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

fn assign_chain_grouped(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.tokens[head].is_punctuation(.paren_open));

    const close = join.closing_of(emitter, head) orelse return false;
    return list.paren_grouped(emitter, .{ .close = close, .open = head });
}

fn assign_call_joined(emitter: *const Emitter, bounds: struct { equals: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.equals < emitter.count);

    const open = assign_call_open(emitter, bounds.head) orelse return false;
    if (open == bounds.head) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (!assign_call_whole(emitter, close)) return false;

    const braced = assign_call_braced(emitter, .{ .close = close, .open = open });

    if (!braced) {
        const from = emitter.tokens[open].end();
        const parted =
            body.parted_by(emitter, .{ .from = from, .to = emitter.tokens[close].offset }) > 0;
        if (!parted) return false;
    }

    if (assign_filled(emitter, .{ .bracket = open, .equals = bounds.equals })) return false;
    return assigning(emitter, bounds.equals) == null;
}

fn assign_call_open(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = head;

    for (0..assign_call_scan_max) |_| {
        const token = emitter.tokens[scan];
        if (token.is_punctuation(.paren_open)) break;

        const text = token.text(emitter.source);
        const dotted = walk.eql(text, ".") or walk.eql(text, "?.");
        const worded = walk.eql(text, "this") or walk.eql(text, "new");
        const walked = token.kind == .identifier or dotted or worded;
        if (!walked) return null;

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return scan;
}

fn assign_call_whole(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, close) orelse return true;
    const kind = emitter.tokens[after].kind;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (walk.is_close(kind)) return true;
    return kind == .block_end;
}

fn assign_call_braced(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (pair.open..pair.close) |index| {
        if (emitter.tokens[index].kind == .block_start) return true;
    }

    return false;
}

fn import_equals(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const name = emit.back_of(emitter, position) orelse return false;
    const held = emit.back_of(emitter, name) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "import");
}

pub fn assign_sourced(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!walk.eql(emitter.tokens[step.prior].text(emitter.source), "=")) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;

    var walked: SourcedWalk = .{ .scan = step.position, .opened = null };
    var stopped = false;

    for (0..assign_source_scan_max) |_| {
        if (walked.scan >= emitter.count) break;

        switch (assign_sourced_step(emitter, step.prior, &walked)) {
            .stepped => {},
            .stopped => {
                stopped = true;

                break;
            },
            .decided => |verdict| return verdict,
        }
    }

    if (walked.opened == null) {
        if (!stopped) return false;
        return assign_sourced_fits(emitter, .{ .end = walked.scan, .prior = step.prior });
    }

    if (chain_poorly(emitter, .{ .end = walked.scan, .head = step.position })) return false;
    return assign_sourced_fits(emitter, .{ .end = walked.opened.?, .prior = step.prior });
}

fn assign_sourced_fits(emitter: *const Emitter, bounds: struct { end: u32, prior: u32 }) bool {
    assert(bounds.prior < bounds.end);
    assert(bounds.end < emitter.count);

    const spread = span.spread_count(emitter) + span.wrap_levels(emitter);
    const level = @max(emitter.printed, emitter.levels) + spread;
    const from = left_start(emitter, .{ .equals = bounds.prior, .level = level });
    const width = span.printed_columns(emitter, .{ .from = from, .to = bounds.end });

    return level * emitter.options.indent_width + width <= emitter.options.line_width;
}

fn assign_sourced_step(emitter: *const Emitter, prior: u32, walked: *SourcedWalk) SourcedStep {
    assert(walked.scan < emitter.count);
    assert(prior < emitter.count);

    const scan = walked.scan;

    if (tmpl.spanned_unit(emitter, scan)) |stop| {
        walked.scan = stop + 1;

        return .stepped;
    }

    const token = emitter.tokens[scan];
    const text = token.text(emitter.source);

    if (walk.eql(text, "<")) {
        if (join.angle_close(emitter, scan)) |shut| {
            walked.scan = shut + 1;

            return .stepped;
        }
    }

    const arrow = walk.eql(text, "=>");

    if (arrow) {
        if (walked.opened == null) walked.opened = arrow_source_stop(emitter, scan);
    }

    const ended = token.kind == .block_end or token.is_punctuation(.semicolon);
    const stops = arrow or walk.is_close(token.kind) or ended;
    if (stops) return .stopped;

    if (walked.opened == null) {
        if (alias_test_joined(
            emitter,
            .{ .equals = prior, .question = scan },
        )) |fits| return .{ .decided = fits };
    }

    if (token.is_punctuation(.comma)) {
        if (bind.declares_item(emitter, scan)) return .stopped;
    }

    const questioned = walk.eql(text, "?") and !tern.optional(emitter, scan);

    const refused = span.binary_rank(emitter, scan) != null or questioned or
        token.is_punctuation(.comma);

    if (refused) return .{ .decided = false };

    const opened = walk.is_open(token.kind) or token.kind == .block_start;

    if (!opened) {
        walked.scan = scan + 1;

        return .stepped;
    }

    return assign_sourced_opened(emitter, walked);
}

fn assign_sourced_opened(emitter: *const Emitter, walked: *SourcedWalk) SourcedStep {
    assert(walked.scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const scan = walked.scan;
    const shut = join.closing_of(emitter, scan) orelse return .{ .decided = false };

    if (walked.opened == null) {
        if (paren_plain(emitter, .{ .close = shut, .open = scan })) {
            walked.scan = scan + 1;

            return .stepped;
        }

        const after = emit.ahead_of(emitter, scan);
        const hollow = after != null and after.? == shut;

        if (!hollow) walked.opened = scan;
    }

    walked.scan = shut + 1;

    return .stepped;
}

fn left_start(emitter: *const Emitter, bounds: struct { equals: u32, level: u32 }) u32 {
    assert(bounds.equals < emitter.count);
    assert(emitter.line_first < emitter.count);
    assert(bounds.level < std.math.maxInt(u32));

    const start = emitter.line_first;
    if (!emitter.tokens[start].is_punctuation(.paren_open)) return start;

    const held = join.closing_of(emitter, start) orelse return start;
    if (held >= bounds.equals) return start;

    const indented = bounds.level * emitter.options.indent_width;
    const columns =
        indented + span.printed_columns(emitter, .{ .from = start, .to = bounds.equals });
    if (columns <= emitter.options.line_width) return start;
    return held;
}

fn arrow_source_stop(emitter: *const Emitter, arrow: u32) u32 {
    assert(arrow < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, arrow) orelse return arrow;
    if (emitter.tokens[held].kind != .block_start) return arrow;
    return held;
}

fn alias_test_joined(emitter: *const Emitter, bounds: struct { equals: u32, question: u32 }) ?bool {
    assert(bounds.equals < emitter.count);
    assert(bounds.question < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.question].text(emitter.source), "?")) return null;
    if (tern.optional(emitter, bounds.question)) return null;
    if (!aliased(emitter, bounds.equals)) return null;
    if (alias_conditional(emitter, bounds.equals) != null) return null;
    return alias_test_fits(emitter, .{ .equals = bounds.equals, .question = bounds.question });
}

pub fn alias_test_parts(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.from);
    var operand = bounds.from;
    var parted: ?u32 = null;
    var scan = bounds.from;

    for (bounds.from..bounds.to) |_| {
        scan = emitter.brackets.code_after(scan) orelse return null;
        if (scan >= bounds.to) return parted;

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        if (opens) {
            scan = emitter.brackets.close_of(scan) orelse return null;
        } else if (emitter.brackets.angles_at(scan) == angles) {
            const text = token.text(emitter.source);

            if (walk.eql(text, "|")) return operand;

            if (walk.eql(text, "&")) {
                parted = parted orelse scan;
            } else if (walk.eql(text, "extends")) {
                if (parted) |found| return found;

                operand = scan;
            } else {}
        } else {}
    }

    return parted;
}

fn alias_test_fits(emitter: *const Emitter, bounds: struct { equals: u32, question: u32 }) bool {
    assert(bounds.equals < emitter.count);
    assert(bounds.question < emitter.count);

    const held = alias_test_parts(emitter, .{ .from = bounds.equals, .to = bounds.question }) orelse
        emit.back_of(emitter, bounds.question) orelse return false;
    if (held <= bounds.equals) return true;

    const spread = span.spread_count(emitter) + span.wrap_levels(emitter);
    const level = @max(emitter.printed, emitter.levels) + spread;
    const from = alias_parted(
        emitter,
        .{ .equals = bounds.equals, .level = level, .opens = emitter.line_first },
    ) orelse emitter.line_first;
    const indented = level * emitter.options.indent_width;

    return indented + span.printed_columns(
        emitter,
        .{ .from = from, .to = held },
    ) <= emitter.options.line_width;
}

fn paren_plain(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, pair.open)) return false;
    if (list.paren_grouped(emitter, pair)) return false;

    const held = emit.ahead_of(emitter, pair.close) orelse return true;
    const token = emitter.tokens[held];
    if (token.is_punctuation(.colon)) return false;
    return !walk.eql(token.text(emitter.source), "=>");
}

pub fn cast_tested(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return false;
    if (!emitter.tokens[equals].is_punctuation(.assign)) return false;

    const comment = emit.ahead_of(emitter, equals) orelse return false;
    if (emitter.tokens[comment].kind != .comment) return false;

    const open = emit.ahead_of(emitter, comment) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!sole.cast_commented(emitter, open)) return false;
    if (body.parts_at(emitter, .{ .position = open, .previous = comment })) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const mark = emit.ahead_of(emitter, close) orelse return false;
    if (!walk.eql(emitter.tokens[mark].text(emitter.source), "?")) return false;
    return !tern.optional(emitter, mark);
}

pub fn assigning(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    if (tmpl.holed(emitter)) return null;
    if (cast_tested(emitter, position)) return null;
    if (merge.value_linked(emitter, position)) return null;

    if (value_parted(emitter, position)) |parted| {
        return if (parted.binary) null else .{ parted.end, parted.end };
    }

    if (value_continued(emitter, position)) |end| return .{ end, end };
    if (value_sequenced(emitter, position)) |end| return .{ end, end };

    const close, const dedent = assigning_value(emitter, position) orelse return null;
    if (unite.intersect_crossed(emitter, .{ .close = close, .equals = position })) return null;

    const linked = assign_link(emitter, position) orelse return .{ close, dedent };
    if (linked >= close) return .{ close, dedent };

    const indented = emitter.printed * emitter.options.indent_width;
    const columns =
        indented + span.printed_columns(emitter, .{ .from = emitter.line_first, .to = linked });
    const fits = columns <= emitter.options.line_width;

    return .{ linked, if (fits) linked else dedent };
}

fn assign_link(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (targets.valued(emitter, position)) return null;

    const head = assign_link_head(emitter, position) orelse return null;
    var scan = head;

    for (0..assign_chain_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const equals = token.is_punctuation(.assign) and walk.eql(text, "=");
        const subscripted = scan > head and token.is_punctuation(.bracket_open);

        if (equals) return if (scan > head) scan else null;

        if (subscripted) {
            const shut = join.closing_of(emitter, scan) orelse return null;

            scan = emit.ahead_of(emitter, shut) orelse return null;

            continue;
        }

        const walked = token.kind == .identifier or walk.eql(text, "this") or
            emit.is_dot(emitter, scan);

        if (scan > head) {
            if (compound_assign(emitter, scan)) return scan;
        }

        if (!walked) return null;

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn assign_link_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emit.ahead_of(emitter, position) orelse return null;
    if (!emitter.tokens[head].is_punctuation(.paren_open)) return head;

    const close = join.closing_of(emitter, head) orelse return null;
    if (!assign_call_whole(emitter, close)) return null;
    return emit.ahead_of(emitter, head);
}

fn fluid_tailed(emitter: *const Emitter, inlined: bool, scan: u32) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!inlined) return null;
    if (jsx.wrapped(emitter, scan) == null) return null;
    return span.jsx_body(emitter, scan);
}

fn assigning_value(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    if (assign_refused(emitter, position)) return null;
    if (curry.arrow_chain_at(emitter, position) != null) return null;
    if (parameter_defaulted(emitter)) return null;
    if (import_equals(emitter, position)) return null;
    if (assigning_refused(emitter, position)) return null;
    if (annotation_complex(emitter, position)) return null;
    if (alias_broken_value(emitter, position)) |end| return .{ end, end };
    if (assigning_jsx(emitter, position)) return null;
    if (alias_arrow_value(emitter, position)) |bounds| return .{ bounds.from, bounds.to };

    const held = emitter.depth > 0 and line.frame(emitter).kind != .block_start;
    const bound = if (held) assign_bound(emitter, position) else null;

    if (held) {
        if (bound == null) return assigning_unbound(emitter, position);
    } else {
        if (!opened_above(emitter, position)) return null;

        if (!opened_statement(emitter, position)) {
            if (!bind.declares_valued(emitter, position)) return null;
        }

        if (assign_paren_chained(emitter, position)) |chained| return chained;
    }

    if (bound orelse call.valued_semicolon(emitter, position)) |end| {
        if (awaited.fit(emitter, .{ .end = end, .equals = position })) |fit| {
            return if (fit == .parted) .{ end, end } else null;
        }

        const chained = awaited.chained_wide(emitter, .{ .end = end, .equals = position });
        if (chained) return .{ end, end };
    }

    if (targets.valued(emitter, position)) {
        const end = bound orelse call.valued_semicolon(emitter, position) orelse return null;
        return .{ end, end };
    }

    if (headline.fit(emitter, position)) |fit| {
        const end = bound orelse call.valued_semicolon(emitter, position) orelse return null;
        return if (fit == .parted) .{ end, end } else null;
    }

    if (assign_arrow(emitter, position)) |arrowed| return .{ arrowed[0], arrowed[1] };

    if (assign_functioned(emitter, position)) |functioned| {
        return .{ functioned[0], functioned[1] };
    }

    if (assigning_ternary(emitter, position)) {
        const ternaried = tern.assign_ternaried(emitter, position) orelse return null;
        return .{ ternaried[0], ternaried[1] };
    }

    const walked = assigning_walk(emitter, position, bound) orelse return null;
    return .{ assign_arrow_returned(emitter, position) orelse walked[0], walked[1] };
}

pub fn noted_chain_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emit.is_dot(emitter, position)) return null;
    if (!emitter.policy.header_parens) return null;

    const head = link.chain_start(emitter, position) orelse return null;
    const equals = emit.back_of(emitter, head) orelse return null;
    if (!assign_noted(emitter, equals)) return null;

    const level = lead.leveled_at(emitter, head) orelse return null;

    assert(level + 1 < std.math.maxInt(u32));

    return level + 1;
}

pub fn assign_noted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.header_parens) return false;
    if (!emitter.tokens[position].is_punctuation(.assign)) return false;

    const head = emit.ahead_of(emitter, position) orelse return false;
    if (emitter.tokens[head].kind == .comment) return false;

    const end = call.valued_semicolon(emitter, position) orelse return false;
    if (head >= end) return false;

    const stop = emit.back_of(emitter, end) orelse return false;
    if (stop <= head) return false;
    if (link.chain_stop(emitter, head) != stop) return false;
    if (!link.chain_noted(emitter, .{ .head = head, .stop = stop })) return false;
    if (link.chain_noted_lined(emitter, .{ .head = head, .stop = stop })) return false;

    const groups = link.chain_groups(
        emitter,
        .{ .head = head, .stop = stop },
        .{ .target = null },
    );

    if (groups.count > 1) return false;
    if (!chain_short(emitter, .{ .head = head, .stop = stop })) return false;
    return chain_poorly(emitter, .{ .end = end, .head = head });
}

fn chain_short(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < extent.stop);
    assert(extent.stop < emitter.count);

    var scan = extent.head;

    while (scan <= extent.stop) {
        assert(scan < emitter.count);

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            const close = join.closing_of(emitter, scan) orelse return false;

            if (emitter.tokens[scan].is_punctuation(.paren_open)) {
                if (!argument_short(emitter, .{ .close = close, .open = scan })) return false;
            }

            scan = close;
        }

        scan += 1;
    }

    return true;
}

fn argument_short(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.ahead_of(emitter, pair.open) orelse return false;
    if (held == pair.close) return true;

    const text = emitter.tokens[held].text(emitter.source);
    const signed = walk.eql(text, "-") or walk.eql(text, "+");

    if (walk.eql(text, "`")) return !tmpl.template_walked(emitter, held);

    if (signed) {
        const number = emit.ahead_of(emitter, held) orelse return false;
        if (emitter.tokens[number].kind != .number) return false;
        return emit.ahead_of(emitter, number) == pair.close;
    }

    if (emitter.tokens[held].kind == .comment) return false;
    return emit.ahead_of(emitter, held) == pair.close;
}

fn assign_arrow_returned(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return null;

    var scan = emitter.brackets.code_after(equals) orelse return null;

    if (line.word_is(emitter, scan, &.{"async"})) {
        scan = emitter.brackets.code_after(scan) orelse return null;
    }

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "<")) {
        const angle = join.angle_close(emitter, scan) orelse return null;

        scan = emitter.brackets.code_after(angle) orelse return null;
    }

    if (!emitter.tokens[scan].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, scan) orelse return null;
    if (emitter.brackets.code_after(scan) != close) return null;

    const colon = emitter.brackets.code_after(close) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const result = emitter.brackets.code_after(colon) orelse return null;
    const closed = emit.back_of(emitter, result) orelse return null;

    assert(closed >= colon);

    if (tern.ternary_tested_by(emitter, result)) |question| {
        if (alias_test_fits(
            emitter,
            .{ .equals = equals, .question = question },
        )) return closed;

        const opened = tern.ternary_headline(emitter, .{ .head = result, .question = question });
        const breaks = opened != null and walk.is_open(emitter.tokens[opened.?].kind);

        return if (breaks) closed else null;
    }

    if (walk.eql(emitter.tokens[result].text(emitter.source), "|")) return closed;
    if (span.union_bars(emitter, result, false) == null) return null;
    return closed;
}

fn assigning_refused(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[position].text(emitter.source);

    if (!walk.eql(text, "=")) {
        const compound = compound_assign(emitter, position);
        if (!compound) return true;
    }

    if (required_value(emitter, position)) return true;
    if (tmpl.template_piece(emitter, position)) return true;
    if (assign_templated(emitter, position)) return true;
    return alias_refused(emitter, position);
}

fn assigning_jsx(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const start = line.coding(emitter, position) orelse return false;
    const head = jsx.operand_head(emitter, start);

    return jsx.wrapped(emitter, head) != null;
}

fn assigning_unbound(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    if (assign_poorly(emitter, position)) |end| return .{ end, end };

    const ternaried = ternary_assigned(emitter, position) orelse return null;
    return .{ ternaried[0], ternaried[1] };
}

fn assigning_ternary(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const start = value_head(emitter, position) orelse return false;
    return tern.ternary_owns(emitter, start);
}

fn assigning_walk(emitter: *const Emitter, position: u32, bound: ?u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    if (bound) |held| assert(held < emitter.count);

    const start = emit.ahead_of(emitter, position);
    const breaks = span.assign_breaks(emitter, position);
    const inlined = start != null and inline_valued(emitter, start.?);

    var walked: AssignWalk = .{
        .position = position,
        .bound = bound,
        .breaks = breaks,
        .fluid_head = null,
        .inlined = inlined,
        .lowered = false,
        .unslight = assign_unslight(emitter, position),
        .close = null,
        .opened = true,
        .prior = null,
        .scan = position + 1,
    };

    for (0..emitter.count) |_| {
        if (walked.scan >= emitter.count) break;

        switch (assigning_step(emitter, &walked)) {
            .stepped => {},
            .refused => return null,
            .found => |pair| return .{ pair[0], pair[1] },
        }
    }

    return null;
}

fn assigning_step(emitter: *const Emitter, walked: *AssignWalk) AssignStep {
    assert(walked.scan < emitter.count);
    assert(walked.scan > walked.position);

    const scan = walked.scan;
    const token = emitter.tokens[scan];
    const blank = token.kind == .newline or token.length == 0;

    if (blank) {
        walked.scan = scan + 1;

        return .stepped;
    }

    const broken = assigning_broken(emitter, walked.prior, scan);

    if (walked.bound) |bound| {
        if (bound == scan) {
            if (broken) {
                const claused = emitter.depth > 0 and line.frame(emitter).spread == .clauses and
                    bound == line.frame(emitter).close;

                if (!claused) return .refused;
            }

            return .{ .found = .{ walked.close orelse scan, scan } };
        }
    }

    if (fluid_tailed(emitter, walked.inlined, scan)) |end| {
        if (walked.close == null) walked.close = jsx.commented_head(emitter, scan);

        walked.prior = end;
        walked.scan = end + 1;

        return .stepped;
    }

    if (walk.is_close(token.kind)) return .refused;

    if (!broken) {
        if (token.is_punctuation(.comma)) {
            if (bind.declares_item(emitter, scan)) {
                return .{ .found = .{ walked.close orelse scan, scan } };
            }
        }

        if (token.is_punctuation(.semicolon)) {
            if (!assigning_alone(emitter, scan)) return .refused;
            return .{ .found = .{ walked.close orelse scan, scan } };
        }
    }

    return assigning_scan(emitter, walked, broken);
}

fn assigning_scan(emitter: *const Emitter, walked: *AssignWalk, broken: bool) AssignStep {
    assert(walked.scan < emitter.count);
    assert(walked.scan > walked.position);

    const scan = walked.scan;
    const unbound = walked.bound == null and walked.close == null;

    if (assigning_chain_parts(emitter, walked, scan)) |step| return step;

    if (emitter.policy.chain_simples) {
        if (unbound) {
            if (assigning_fluid(emitter, walked, scan)) {
                walked.close = emit.back_of(emitter, scan);
            }
        }
    }

    const stopped = assigning_stopped(
        emitter,
        scan,
        .{ .breaks = walked.breaks or walked.lowered, .broken = broken },
    );

    if (stopped) return .refused;

    if (tmpl.template_body(emitter, scan)) |end| {
        if (body.parts_at(emitter, .{ .position = end, .previous = scan })) {
            if (!assign_template_wide(
                emitter,
                .{ .end = end, .equals = walked.position, .open = scan },
            )) return .refused;
        }

        walked.prior = scan;
        walked.scan = end + 1;

        return .stepped;
    }

    if (span.jsx_body(emitter, scan)) |end| {
        if (body.parts_at(emitter, .{ .position = end, .previous = scan })) return .refused;
        if (assigning_arrow_tagged(emitter, scan)) return .refused;

        walked.prior = scan;
        walked.scan = end + 1;

        return .stepped;
    }

    if (walked.close == null) {
        if (cast_parenthesized(emitter, scan)) walked.close = scan;
    }

    return assigning_cast_step(emitter, walked);
}

fn assign_template_wide(
    emitter: *const Emitter,
    bounds: struct { end: u32, equals: u32, open: u32 },
) bool {
    assert(bounds.equals < bounds.open);
    assert(bounds.open < bounds.end);
    assert(bounds.end < emitter.count);

    if (assign_left_rigid(emitter, bounds.equals)) return false;

    const head = emit.ahead_of(emitter, bounds.equals) orelse return false;
    const level = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);
    const prefix = assign_template_prefix(emitter, .{ .equals = bounds.equals, .level = level });

    const tag_width: u32 = if (head < bounds.open) blk: {
        const before = emit.back_of(emitter, bounds.open) orelse break :blk 0;

        break :blk span.printed_columns(emitter, .{ .from = head, .to = before });
    } else 0;

    const width_first = template_first_columns(
        emitter,
        .{ .end = bounds.end, .open = bounds.open },
    );

    return level * emitter.options.indent_width + prefix + tag_width +
        width_first > emitter.options.line_width;
}

fn assign_template_prefix(
    emitter: *const Emitter,
    options: struct { equals: u32, level: u32 },
) u32 {
    assert(options.equals < emitter.count);
    assert(options.level < std.math.maxInt(u32));

    const default = span.printed_columns(
        emitter,
        .{ .from = emitter.line_first, .to = options.equals },
    ) + 1;

    assert(default > 0);

    const before = emit.back_of(emitter, options.equals) orelse return default;
    if (!emitter.tokens[before].is_punctuation(.bracket_close)) return default;

    const open = emitter.brackets.open_of(before) orelse return default;
    if (!list.bracket_lookup(emitter, open)) return default;

    const lhs = span.printed_columns(emitter, .{ .from = emitter.line_first, .to = before });

    if (options.level * emitter.options.indent_width + lhs <= emitter.options.line_width) {
        return default;
    }

    const broken = span.printed_columns(emitter, .{ .from = before, .to = options.equals }) + 1;

    assert(broken > 0);

    return broken;
}

pub fn template_first_columns(
    emitter: *const Emitter,
    bounds: struct { end: u32, open: u32 },
) u32 {
    assert(bounds.open <= bounds.end);
    assert(bounds.end < emitter.count);

    var columns: u32 = 0;
    var prior: ?u32 = null;
    var scan = bounds.open;

    while (scan <= bounds.end) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.kind == .newline) break;
        if (token.length == 0) continue;

        if (prior) |held| {
            if (body.parts_at(emitter, .{ .position = scan, .previous = held })) break;
        }

        const text = token.text(emitter.source);

        if (std.mem.findScalar(u8, text, '\n')) |offset| {
            columns += @intCast(offset);

            break;
        }

        if (prior) |held| {
            const separated = emitter.tokens[held].end() < token.offset;

            if (separated) columns += 1;
        }

        columns += token.length;
        prior = scan;
    }

    assert(columns <= emitter.source.len);

    return columns;
}

fn assign_paren_chained(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "=")) return null;

    const open = emit.ahead_of(emitter, position) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    const after = emit.ahead_of(emitter, close) orelse return null;
    const after_token = emitter.tokens[after];

    const ended = after_token.is_punctuation(.semicolon) or
        (after_token.is_punctuation(.comma) and bind.declares_item(emitter, after));

    if (!ended) return null;

    const target = assign_paren_chained_scan(emitter, .{ .close = close, .open = open }) orelse
        return null;
    const level = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);
    const columns = level * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = emitter.line_first, .to = target });
    const fits = columns <= emitter.options.line_width;

    return .{ target, if (fits) target else after };
}

fn assign_paren_chained_scan(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var inner_eq: ?u32 = null;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return null;

            const equals = token.is_punctuation(.assign) or compound_assign(emitter, scan);

            if (equals) {
                if (inner_eq != null) return null;

                inner_eq = scan;
            }
        } else {}
    }

    const equals_at = inner_eq orelse return null;
    return assign_paren_chained_break(emitter, .{ .equals = equals_at, .open = pair.open });
}

fn assign_paren_chained_break(
    emitter: *const Emitter,
    bounds: struct { equals: u32, open: u32 },
) ?u32 {
    assert(bounds.open < bounds.equals);
    assert(bounds.equals < emitter.count);

    const head = emit.ahead_of(emitter, bounds.open) orelse return null;
    if (head >= bounds.equals) return null;

    var bracket: ?u32 = null;
    var scan = head;

    for (0..assign_chain_max) |_| {
        if (scan == bounds.equals) return bracket orelse bounds.equals;

        const token = emitter.tokens[scan];
        const indexed = scan > head and token.is_punctuation(.bracket_open);

        if (indexed) {
            const shut = join.closing_of(emitter, scan) orelse return null;

            if (bracket == null) {
                if (!assigning_numeric_index(emitter, .{ .close = shut, .open = scan })) {
                    bracket = scan;
                }
            }

            scan = emit.ahead_of(emitter, shut) orelse return null;

            continue;
        }

        const text = token.text(emitter.source);

        const walked = token.kind == .identifier or walk.eql(text, "this") or
            emit.is_dot(emitter, scan) or walk.eql(text, "!");

        if (!walked) return null;

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn assigning_arrow_tagged(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (jsx.wrapped(emitter, scan) == null) return false;

    const before = emit.back_of(emitter, scan) orelse return false;

    assert(before < scan);

    return walk.eql(emitter.tokens[before].text(emitter.source), "=>");
}

fn assigning_cast_step(emitter: *const Emitter, walked: *AssignWalk) AssignStep {
    assert(walked.scan < emitter.count);
    assert(walked.scan > walked.position);

    const scan = walked.scan;

    if (parenthesized(emitter, scan)) |closes| {
        walked.prior = closes;
        walked.scan = closes + 1;

        return .stepped;
    }

    if (walked.close == null) {
        if (assigning_cast(emitter, scan)) walked.close = scan;
    }

    const typed = walked.close != null;

    if (assign_angle_commented(emitter, scan)) return .refused;

    const angled = assign_angled(emitter, scan) orelse assign_cast_type(emitter, scan, typed);

    if (angled) |ends| {
        walked.prior = ends;
        walked.scan = ends + 1;

        return .stepped;
    }

    if (walk.is_open(emitter.tokens[scan].kind)) return assigning_bracket(emitter, walked);

    walked.prior = scan;
    walked.scan = scan + 1;

    return .stepped;
}

fn assigning_chain_parts(
    emitter: *const Emitter,
    walked: *AssignWalk,
    scan: u32,
) ?AssignStep {
    assert(scan < emitter.count);
    assert(scan > walked.position);

    if (walked.breaks) return null;
    if (walked.lowered) return null;
    if (!span.chain_parts(emitter, .{ .position = scan, .previous = scan })) return null;

    if (walked.close) |open| {
        if (!assign_filled(emitter, .{ .bracket = open, .equals = walked.position })) {
            return .refused;
        }
    }

    const branched = walked.bound != null and assigning_branched(emitter, walked.position);
    if (branched) return null;
    if (!chain_filled(emitter, scan)) return .refused;

    if (!link.chain_lowered(emitter, scan)) {
        walked.lowered = true;

        return null;
    }

    if (walked.bound != null) return null;

    const end = call.valued_semicolon(emitter, scan) orelse return .refused;
    return .{ .found = .{ scan, end } };
}

fn assigning_fluid(emitter: *const Emitter, walked: *AssignWalk, scan: u32) bool {
    assert(walked.position < scan);
    assert(scan < emitter.count);

    if (!emit.is_dot(emitter, scan)) return false;

    const fluid = walked.fluid_head orelse blk: {
        const computed = member_fluid_head(emitter, walked.position);

        walked.fluid_head = computed;

        break :blk computed;
    };

    if (!fluid) return false;
    return link.member_grouped(emitter, scan);
}

fn assigning_broken(emitter: *const Emitter, prior: ?u32, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    if (prior) |held| assert(held < emitter.count);

    const held = prior orelse return false;
    if (!body.parts_at(emitter, .{ .position = scan, .previous = held })) return false;
    if (assigning_linked(emitter, .{ .position = scan, .previous = held })) return false;
    if (unite.union_joined_hugged(emitter, scan)) return false;
    if (assigning_intersected(emitter, .{ .position = scan, .previous = held })) return false;
    return !split.semicolon_joined(emitter, .{ .position = scan, .previous = held });
}

fn assigning_intersected(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.typed) return false;
    if (line.word_is(emitter, step.previous, &.{"&"})) return true;
    return line.word_is(emitter, step.position, &.{"&"});
}

fn assigning_linked(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (emit.is_dot(emitter, step.previous)) return true;
    if (emitter.tokens[step.position].is_punctuation(.comma)) return true;
    return emit.is_dot(emitter, step.position);
}

fn assigning_alone(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.tokens[scan].is_punctuation(.semicolon));

    const after = emit.ahead_of(emitter, scan) orelse return true;
    if (body.parts_at(emitter, .{ .position = after, .previous = scan })) return true;
    if (body.ends(emitter, after)) return true;
    if (!edge.inside_a_body(emitter)) return false;
    return body.parted_statement(emitter, scan);
}

fn assigning_stopped(
    emitter: *const Emitter,
    scan: u32,
    flags: struct { breaks: bool, broken: bool },
) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    const text = token.text(emitter.source);

    if (token.kind == .comment) {
        if (std.mem.startsWith(u8, text, "//")) return true;

        const after = emit.ahead_of(emitter, scan) orelse return true;
        if (body.parts_at(emitter, .{ .position = after, .previous = scan })) return true;
    }

    if (flags.broken) {
        if (!value_dotted(emitter, scan)) return true;
    }

    if (std.mem.findScalar(u8, text, '\n') != null) return true;
    if (flags.breaks) return false;
    return span.chain_parts(emitter, .{ .position = scan, .previous = scan });
}

fn assigning_cast(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const satisfied = emitter.policy.decorators and
        line.word_is(emitter, scan, &.{"satisfies"}) and !line.word_named(emitter, scan);

    const casts = satisfied or line.group_word(emitter, scan);

    if (casts) {
        if (cast_union(emitter, scan)) return true;
    }

    if (wrap.cast_wrapped(emitter, scan) != null) return true;
    if (wrap.cast_typed(emitter, scan)) return true;
    return wrap.cast_literal(emitter, scan);
}

fn assigning_bracket(emitter: *const Emitter, walked: *AssignWalk) AssignStep {
    assert(walked.scan < emitter.count);
    assert(walked.scan > walked.position);

    const scan = walked.scan;
    const lead_open = walked.opened;

    walked.opened = false;

    const classed = assign_classed(emitter, walked.position);
    const heads = classed != null and classed.? == scan;

    const bracket: AssignBracket = .{
        .filled = lead_open or heads,
        .indexed = assigning_indexed(emitter, scan),
        .lead = lead_open,
        .poorly = !walked.unslight and list.bracket_poorly(emitter, scan),
    };

    const holds = list.assign_holds(
        emitter,
        scan,
        .{ .breaks = walked.breaks, .counted = walked.close != null },
    );
    const closes = holds orelse return assigning_unheld(emitter, walked, &bracket);

    if (!bracket.poorly) {
        if (bodied_value(emitter, .{ .close = closes, .position = scan })) {
            if (!assigning_overflows(emitter, walked, &bracket)) return .refused;
        }
    }

    const inlined = walked.close != null and assign_inlined(emitter, scan, walked.prior);
    const generic = assigning_generic(emitter, walked, scan);
    const plain = !bracket.indexed and !bracket.poorly and !inlined and !generic;

    if (plain) {
        if (assigning_valued(emitter, walked, .{ .end = closes, .scan = scan })) walked.close =
            scan;
    }

    walked.prior = closes;
    walked.scan = closes + 1;

    return .stepped;
}

fn assigning_generic(emitter: *const Emitter, walked: *const AssignWalk, scan: u32) bool {
    assert(scan < emitter.count);
    assert(walked.position < scan);

    if (!emitter.policy.chain_simples) return false;

    const held = walked.close orelse return false;
    const close = emit.back_of(emitter, scan) orelse return false;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return false;

    const open = tern.angle_opening(emitter, close) orelse return false;
    return emit.ahead_of(emitter, open) == held;
}

fn assigning_unheld(
    emitter: *const Emitter,
    walked: *AssignWalk,
    bracket: *const AssignBracket,
) AssignStep {
    assert(walked.scan < emitter.count);
    assert(walked.scan > walked.position);

    const scan = walked.scan;

    if (!emitter.policy.assign_lines) return .refused;

    const ends = join.closing_of(emitter, scan) orelse return .refused;
    const pair: core.Pair = .{ .close = ends, .open = scan };
    const spread = assigning_braced(emitter, pair) or assigning_parted(emitter, pair);

    if (spread) {
        if (!bracket.poorly) {
            if (!assigning_overflows(emitter, walked, bracket)) return .refused;
        }
    }

    const after = emit.ahead_of(emitter, scan);
    const emptied = after != null and after.? == ends;
    const narrow = emptied or assigning_numeric_index(emitter, .{ .close = ends, .open = scan });

    if (!spread) {
        const kept = narrow or bracket.indexed;
        if (kept) walked.opened = bracket.lead;
    }

    const plain = walked.close == null and !bracket.indexed and !narrow and !bracket.poorly;

    if (plain) {
        if (assigning_valued(emitter, walked, .{ .end = ends, .scan = scan })) walked.close = scan;
    }

    walked.prior = ends;
    walked.scan = ends + 1;

    return .stepped;
}

fn assigning_branched(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        const branched = switch (held.wrap) {
            .guarded, .nested, .ternary => true,
            else => false,
        };

        if (!branched) continue;
        if (held.start < emitter.line_first) continue;

        const holds = held.floor < position and position < held.close;
        if (holds) return true;
    }

    return false;
}

fn assigning_overflows(
    emitter: *const Emitter,
    walked: *const AssignWalk,
    bracket: *const AssignBracket,
) bool {
    assert(walked.scan < emitter.count);
    assert(walked.position < walked.scan);

    if (!bracket.filled) {
        const held = emitter.depth > 0 and line.frame(emitter).kind != .block_start;
        if (held) return false;
        if (assigning_angled(emitter, walked.position)) return false;
    }

    const first = if (bracket.filled) walked.scan else walked.close orelse return false;

    assert(first <= walked.scan);

    return assign_filled(emitter, .{ .bracket = first, .equals = walked.position });
}

fn assigning_angled(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var head = value_head(emitter, equals) orelse return false;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "async")) {
        head = emit.ahead_of(emitter, head) orelse return false;
    }

    return walk.eql(emitter.tokens[head].text(emitter.source), "<");
}

fn assigning_numeric_index(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.bracket_open)) return false;

    const before = emit.back_of(emitter, pair.open) orelse return false;
    if (!emitter.tokens[before].ends_a_value()) return false;

    const inner = emit.ahead_of(emitter, pair.open) orelse return false;
    if (emitter.tokens[inner].kind != .number) return false;
    return emit.ahead_of(emitter, inner) == pair.close;
}

fn assigning_valued(
    emitter: *const Emitter,
    walked: *const AssignWalk,
    bounds: struct { end: u32, scan: u32 },
) bool {
    assert(bounds.scan < bounds.end);
    assert(bounds.end < emitter.count);

    if (value_cast(emitter, bounds.end)) return true;
    if (value_newed(emitter, bounds.scan)) return true;

    if (emit.ahead_of(emitter, bounds.end)) |after| {
        if (emitter.tokens[after].is_punctuation(.assign)) return true;
    }

    if (walked.inlined) return true;
    if (walked.unslight) return true;
    return !list.slight(emitter, .{ .close = bounds.end, .position = bounds.scan });
}

fn assigning_braced(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (pair.open..pair.close) |index| {
        const at: u32 = @intCast(index);
        if (emitter.tokens[at].kind != .block_start) continue;

        const after = emit.ahead_of(emitter, at) orelse return true;
        if (emitter.tokens[after].kind != .block_end) return true;
    }

    return false;
}

fn assigning_parted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const from = emitter.tokens[pair.open].end();
    const to = emitter.tokens[pair.close].offset;
    if (body.parted_by(emitter, .{ .from = from, .to = to }) == 0) return false;
    if (!emitter.policy.chain_simples) return true;

    for (emitter.tokens[pair.open..pair.close]) |token| {
        if (token.kind == .comment) return true;
        if (token.kind == .newline) continue;
        if (std.mem.findScalar(u8, token.text(emitter.source), '\n') != null) return true;
    }

    return false;
}

fn assigning_indexed(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[scan].is_punctuation(.bracket_open)) return false;

    const at = emit.back_of(emitter, scan) orelse return false;
    if (!emitter.tokens[at].ends_a_value()) return false;

    const close = join.closing_of(emitter, scan) orelse return false;
    if (!list.paren_operated(emitter, .{ .close = close, .open = scan })) return false;
    if (!list.bracket_slight(emitter, scan)) return false;
    return !list.lookup_cast(emitter, scan);
}

fn assign_comment_factory(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, head) orelse return false;
    if (!emit.is_dot(emitter, after)) return false;

    const text = emitter.tokens[head].text(emitter.source);
    if (walk.eql(text, "this")) return true;
    return std.ascii.isUpper(text[0]);
}

fn assign_comment_led(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const held = emit.ahead_of(emitter, equals) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/*")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;
    if (body.parts_at(emitter, .{ .position = held, .previous = equals })) return false;

    const head = emit.ahead_of(emitter, held) orelse return false;
    const named = emitter.tokens[head].kind == .identifier or
        walk.eql(emitter.tokens[head].text(emitter.source), "this");

    if (!named) return false;
    if (body.parts_at(emitter, .{ .position = head, .previous = held })) return false;

    const stop = link.chain_stop(emitter, head) orelse return false;
    const links = assign_comment_links(emitter, .{ .head = head, .stop = stop });
    if (links.dots == 0) return false;
    if (links.calls > 1) return true;
    return !assign_comment_factory(emitter, head);
}

fn assign_comment_links(
    emitter: *const Emitter,
    extent: core.Extent,
) struct { calls: u32, dots: u32 } {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const enclosing = emitter.brackets.enclosing_of(extent.head);
    var calls: u32 = 0;
    var dots: u32 = 0;

    for (extent.head..extent.stop) |held| {
        const scan: u32 = @intCast(held);
        if (emitter.brackets.enclosing_of(scan) != enclosing) continue;

        calls += @intFromBool(emitter.tokens[scan].is_punctuation(.paren_open));
        dots += @intFromBool(emit.is_dot(emitter, scan));
    }

    return .{ .calls = calls, .dots = dots };
}

fn assign_unslight(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (assign_comment_led(emitter, equals)) return true;

    const head = value.head_of(emitter, .{ .bound = emitter.count, .position = equals }) orelse
        return false;
    const token = emitter.tokens[head];
    const named = token.kind == .identifier or walk.eql(token.text(emitter.source), "this");
    if (!named) return false;

    const stop = link.chain_stop(emitter, head) orelse return false;
    if (!assign_unslight_whole(emitter, stop)) return false;
    return !access.member_slight(emitter, .{ .head = head, .stop = stop });
}

fn assign_unslight_whole(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, stop) orelse return true;
    const kind = emitter.tokens[after].kind;
    if (kind == .block_end) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (walk.is_close(kind)) return true;
    return body.parts_at(emitter, .{ .position = after, .previous = stop });
}

pub fn template_joined(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.template_spans) return false;

    const text = emitter.tokens[prior].text(emitter.source);
    if (walk.eql(text, "=")) return assign_templated(emitter, prior);
    if (!walk.eql(text, ":")) return false;
    if (emitter.depth == 0) return false;
    if (emitter.typed) return false;
    if (emit.labels_case(emitter, prior)) return false;
    if (tern.ternary(emitter, prior)) return false;

    const held = line.frame(emitter);
    if (held.kind != .block_start) return false;

    const end = value.ended(emitter, .{ .close = held.close, .position = prior }) orelse
        return false;
    const bound = value.valued_bound(emitter, .{ .end = end, .position = prior });
    if (!bind.lone_value(emitter, .{ .end = bound, .position = prior })) return false;
    return !value.key_breaks(emitter, prior);
}

fn assign_templated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.template_spans) return false;

    const head = emit.ahead_of(emitter, position) orelse return false;
    const close = tmpl.template_whole(emitter, head) orelse
        bind.lone_value_tagged(emitter, head) orelse
        return false;
    const after = emit.ahead_of(emitter, close);

    const ended = if (after) |held| blk: {
        const kind = emitter.tokens[held].kind;
        if (kind == .block_end) break :blk true;
        if (emitter.tokens[held].is_punctuation(.comma)) break :blk true;
        if (emitter.tokens[held].is_punctuation(.semicolon)) break :blk true;

        break :blk walk.is_close(kind);
    } else true;

    if (!ended) return false;
    return assign_left_rigid(emitter, position);
}

fn assign_left_rigid(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = equals;

    for (0..assign_left_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return true;

        switch (assign_left_rigid_step(emitter, .{ .before = before, .scan = scan })) {
            .stop => |result| return result,
            .scan => |next| scan = next,
        }
    }

    return false;
}

fn assign_left_rigid_step(
    emitter: *const Emitter,
    bounds: struct { before: u32, scan: u32 },
) LeftRigidStep {
    assert(bounds.before < emitter.count);
    assert(bounds.scan < emitter.count);

    const token = emitter.tokens[bounds.before];
    if (token.kind == .block_start) return .{ .stop = true };
    if (token.is_punctuation(.semicolon)) return .{ .stop = true };

    if (token.kind == .comment) {
        if (body.parts_at(
            emitter,
            .{ .position = bounds.scan, .previous = bounds.before },
        )) return .{ .stop = true };
    } else {
        const worded = token.kind == .identifier or token.kind == .keyword;
        if (worded) return assign_left_rigid_worded(emitter, bounds.before);
        if (token.is_punctuation(.paren_close)) return assign_left_rigid_paren(
            emitter,
            bounds.before,
        );

        if (token.is_punctuation(.bracket_close)) {
            return assign_left_rigid_bracket(emitter, bounds.before);
        }

        if (token.kind == .block_end) return .{ .stop = body.parts_at(
            emitter,
            .{ .position = bounds.scan, .previous = bounds.before },
        ) };
    }

    return assign_left_rigid_wild(emitter, bounds.before);
}

fn assign_left_rigid_worded(emitter: *const Emitter, before: u32) LeftRigidStep {
    assert(before < emitter.count);

    const text = emitter.tokens[before].text(emitter.source);
    if (word_listed(&assign_modifiers, text)) return .{ .stop = false };
    return .{ .scan = before };
}

fn assign_left_rigid_paren(emitter: *const Emitter, before: u32) LeftRigidStep {
    assert(before < emitter.count);

    const open = emitter.brackets.open_of(before) orelse return .{ .stop = false };
    const after = emit.ahead_of(emitter, open) orelse return .{ .stop = false };
    if (after != before) return .{ .stop = false };
    return .{ .scan = open };
}

fn assign_left_rigid_bracket(emitter: *const Emitter, before: u32) LeftRigidStep {
    assert(before < emitter.count);

    const open = emitter.brackets.open_of(before) orelse return .{ .stop = false };

    const literal = blk: {
        const inner = emit.ahead_of(emitter, open) orelse break :blk false;
        if (emitter.tokens[inner].kind != .number) break :blk false;

        const after = emit.ahead_of(emitter, inner) orelse break :blk false;

        break :blk after == before;
    };

    if (!literal) return .{ .stop = false };
    return .{ .scan = open };
}

fn assign_left_rigid_wild(emitter: *const Emitter, before: u32) LeftRigidStep {
    assert(before < emitter.count);

    const text = emitter.tokens[before].text(emitter.source);
    if (walk.eql(text, ">")) return assign_left_rigid_angle(emitter, before);
    if (link.asserted_member(emitter, before)) return .{ .stop = false };

    const marked = emit.is_dot(emitter, before) or
        walk.eql(text, "!") or
        walk.eql(text, "?") or
        walk.eql(text, ":");

    if (marked) return .{ .scan = before };
    return .{ .stop = false };
}

fn assign_left_rigid_angle(emitter: *const Emitter, before: u32) LeftRigidStep {
    assert(before < emitter.count);

    const name = emit.back_of(emitter, before) orelse return .{ .stop = false };
    if (emitter.tokens[name].kind != .identifier) return .{ .stop = false };

    const open = emit.back_of(emitter, name) orelse return .{ .stop = false };

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) {
        return .{ .stop = false };
    }

    return .{ .scan = open };
}

pub fn constructing(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.constructed <= brace.nest_depth_max);

    emitter.glued = false;

    if (emitter.policy.construct_words.len == 0) return;
    if (!line.word_is(emitter, position, emitter.policy.declaration_words)) return;
    if (emitter.constructed == brace.nest_depth_max) return;

    const before = emit.word_previous(emitter, position) orelse return;
    if (!line.word_is(emitter, before, emitter.policy.construct_words)) return;

    const close = bodied_of(emitter, position) orelse return;

    assert(close > position);

    emitter.constructs[emitter.constructed] = close;
    emitter.constructed += 1;

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.opening } });
}

pub fn constructed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.constructed <= brace.nest_depth_max);

    if (emitter.constructed == 0) return;
    if (emitter.constructs[emitter.constructed - 1] != position) return;

    emitter.constructed -= 1;

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.closing } });

    const after = emit.ahead_of(emitter, position);
    const called = if (after) |held| emitter.tokens[held].is_punctuation(.paren_open) else false;

    if (called) {
        emitter.glued = true;
        emitter.suppress_space = true;

        return;
    }

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.opening } });
    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.closing } });
}

fn assign_refused(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    if (assign_chain(emitter, position) != null) return true;
    if (targets.owns(emitter, position)) return true;
    if (!emitter.policy.assign_groups) return true;
    if (span.owned_assign(emitter, position)) return true;
    if (assign_wrap(emitter, position) != null) return true;
    if (emitter.brackets.angles_at(position) > 0) return true;
    if (assign_patterned(emitter, position)) return true;
    return enum_valued(emitter, position);
}

pub fn enum_valued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.assign_groups) return false;
    if (emitter.depth == 0) return false;
    if (!emitter.tokens[position].is_punctuation(.assign)) return false;

    const held = line.frame(emitter);
    if (held.kind != .block_start) return false;

    const name = emit.back_of(emitter, held.open) orelse return false;
    const word = emit.back_of(emitter, name) orelse return false;

    return walk.eql(emitter.tokens[word].text(emitter.source), "enum");
}

pub fn assign_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].is_punctuation(.assign)) return true;
    return compound_assign(emitter, position);
}

pub fn compound_assign(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens.len == emitter.count);

    if (!compound_operator(emitter, position)) return false;

    const held = emit.back_of(emitter, position) orelse return false;

    assert(held < position);

    if (emitter.tokens[held].ends_a_value()) return true;
    return line.nonnull_ended(emitter, held);
}

pub fn compound_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens.len == emitter.count);

    if (emitter.tokens[position].kind != .punctuation) return false;

    const text = emitter.tokens[position].text(emitter.source);
    if (text.len <= 1) return false;
    if (!std.mem.endsWith(u8, text, "=")) return false;
    return !word_listed(&compound_refused, text);
}

pub fn assign_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);

    if (!emitter.policy.assign_lines) return null;
    if (emitter.assigns > 0) return null;

    const assigns = emitter.tokens[position].is_punctuation(.assign) or
        compound_assign(emitter, position);

    if (!assigns) return null;
    if (required_value(emitter, position)) return null;
    if (assign_chain(emitter, position) != null) return null;

    const whole = emitter.depth > 0 and assign_paren_whole(emitter, position);

    if (emitter.depth > 0) {
        const claused = !whole and commenting.header_clauses(emitter, line.frame(emitter).open);
        const blocked = line.frame(emitter).kind == .block_start;
        const refused = !blocked and !whole and !claused;
        if (refused) return null;
    }

    const head = emit.ahead_of(emitter, position) orelse return null;

    const end = if (whole)
        line.frame(emitter).close
    else
        (call.valued_semicolon(emitter, head) orelse return null);

    const stop = emit.back_of(emitter, end) orelse return null;

    assert(position < head);

    if (stop <= head) return null;

    if (value_parted(emitter, position)) |parted| {
        return if (parted.binary) .{ stop, .valued } else null;
    }

    if (!valued_binary(emitter, .{ .head = head, .stop = stop })) return null;
    if (call.binary_inline_pair(emitter, .{ .head = head, .stop = stop })) return null;
    if (cast_valued(emitter, .{ .head = head, .stop = stop })) return null;
    if (call.binary_fluid(emitter, .{ .head = head, .stop = stop })) return .{ stop, .argued };
    return .{ stop, .valued };
}

pub fn value_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);

    if (!emitter.policy.assign_lines) return null;

    const before = emit.back_of(emitter, position) orelse return null;
    const kind = emitter.tokens[before].kind;
    const pushed = value_wrap_pushed(emitter, position);
    const outer = value_wrap_outer(emitter, pushed);
    const paired = value_wrap_paired(emitter, before, outer);
    const valued = kind.eql(.{ .punctuation = .assign }) or compound_assign(emitter, before);
    const returned = value_wrap_returned(emitter, .{ .before = before, .position = position });
    const leading = value_wrap_lead(emitter, .{ .before = before, .position = position });
    const framed: ?core.Frame = if (pushed) outer else line.frame(emitter);
    const looked = value_wrap_looked(emitter, before, framed);
    const returning = value_wrap_returning(emitter, leading, pushed);
    const listing = returning orelse framed;

    const argued = !paired and !valued and
        (returning != null or
            value_wrap_argued(emitter, listing, leading, looked) or
            value_wrap_sequenced(emitter, listing, leading) or
            value_wrap_arrayed(emitter, .{ .leading = leading, .position = position }, listing));

    assert(before < position);

    if (argued) {
        if (value_wrap_refused(emitter, before, listing)) return null;
    }

    const plain = !paired and !valued and !argued;
    const seated = wrap_frame(emitter, position);
    const grouped = plain and value_wrap_grouped(emitter, before, seated);
    const loose = plain and !grouped;
    const branched = loose and value_wrap_branched(emitter, leading, pushed, outer);

    const consequent = loose and !branched and
        walk.eql(emitter.tokens[leading].text(emitter.source), "?") and
        !tern.optional(emitter, leading);

    if (returned) return value_wrap_headed(emitter, position);

    const bodied = plain and walk.eql(emitter.tokens[before].text(emitter.source), "=>") and
        value_wrap_headed_ternary(emitter, position);

    const standalone = loose and !pushed and
        test_stated(emitter, .{ .before = before, .position = position });

    const stands = bodied or standalone;
    if (stands) return value_headed(emitter, position);

    const worded = branched or valued or consequent;

    if (!worded) {
        if (loose) return null;
        if (emitter.depth == 0) return null;
    }

    if (consequent) return tern.value_consequent(emitter, position);

    if (valued) return value_wrap_valued(emitter, position, outer);
    if (branched) return value_branched(emitter, position);
    if (grouped) return value_wrap_group(emitter, position, seated orelse return null);
    return value_wrap_element(emitter, position, &.{
        .argued = argued,
        .listing = listing,
        .outer = outer,
        .paired = paired,
    });
}

fn value_wrap_refused(emitter: *const Emitter, before: u32, listing: ?core.Frame) bool {
    assert(before + 1 < emitter.count);
    if (listing) |frame| assert(frame.open < emitter.count);

    const position = emit.ahead_of(emitter, before) orelse return true;
    if (emitter.tokens[position].kind == .comment) return true;
    if (!emitter.tokens[before].is_punctuation(.comma)) return false;

    const angles = if (listing) |frame| emitter.brackets.angles_at(frame.open) else 0;

    return emitter.brackets.angles_at(before) > angles;
}

fn value_wrap_headed(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.policy.assign_lines);

    const headed = value_headed(emitter, position) orelse return null;
    return .{ headed[0], .argued };
}

fn value_wrap_valued(
    emitter: *const Emitter,
    position: u32,
    outer: ?core.Frame,
) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    if (outer) |frame| assert(frame.open < position);

    if (outer) |frame| {
        const before = emit.back_of(emitter, position) orelse return null;
        if (value_defaulted(emitter, before, &frame)) return value_wrap_element(
            emitter,
            position,
            &.{ .argued = true, .listing = frame, .outer = outer, .paired = false },
        );
    }

    return value_headed(emitter, position);
}

pub fn value_defaulted(emitter: *const Emitter, before: u32, frame: *const core.Frame) bool {
    assert(before < emitter.count);
    assert(frame.close == 0 or frame.close > frame.open);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[before].is_punctuation(.assign)) return false;
    if (emitter.brackets.angles_at(before) > 0) return false;
    if (frame.kind.eql(.{ .punctuation = .bracket_open })) return true;
    if (frame.kind == .block_start) return valued_object_in(emitter, frame);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frame.close <= frame.open) return false;
    if (split.headed(emitter, frame.open)) return false;

    var stop: u32 = 0;

    for (emitter.nest[0..emitter.depth]) |held| {
        if (held.open >= frame.open) break;

        stop = held.open;
    }

    return parameters_followed(emitter, frame, stop);
}

fn value_wrap_pushed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.assign_lines);

    if (!walk.is_open(emitter.tokens[position].kind)) return false;
    return line.frame(emitter).open == position;
}

fn value_wrap_outer(emitter: *const Emitter, pushed: bool) ?core.Frame {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.policy.assign_lines);

    if (!pushed) return line.frame(emitter);
    if (emitter.depth < 2) return null;
    return emitter.nest[emitter.depth - 2];
}

fn value_wrap_paired(emitter: *const Emitter, before: u32, outer: ?core.Frame) bool {
    assert(before < emitter.count);
    assert(emitter.policy.assign_lines);

    if (!emitter.tokens[before].is_punctuation(.colon)) return false;
    if (!emitter.policy.colon_continues) return false;
    if (outer) |held| assert(held.close == 0 or held.close > held.open);

    const frame = outer orelse return false;
    if (frame.kind != .block_start) return false;
    if (tern.ternary_within(emitter, .{ .colon = before, .stop = frame.open })) return false;
    return valued_object_in(emitter, &frame);
}

fn value_wrap_returned(
    emitter: *const Emitter,
    bounds: struct { before: u32, position: u32 },
) bool {
    assert(bounds.before < bounds.position);
    assert(bounds.position < emitter.count);

    const text = emitter.tokens[bounds.before].text(emitter.source);
    const jumps = walk.eql(text, "return") or walk.eql(text, "throw");
    if (!jumps) return false;
    return value_wrap_headed_ternary(emitter, bounds.position);
}

fn value_wrap_headed_ternary(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.assign_lines);

    return tern.ternary_tested_by(emitter, position) != null;
}

fn value_wrap_looked(emitter: *const Emitter, before: u32, framed: ?core.Frame) bool {
    assert(before < emitter.count);
    assert(emitter.policy.assign_lines);
    if (framed) |held| assert(held.close == 0 or held.close > held.open);

    if (!emitter.tokens[before].is_punctuation(.bracket_open)) return false;

    const frame = framed orelse return false;
    if (frame.open != before) return false;
    return list.bracket_lookup(emitter, before);
}

fn value_wrap_lead(emitter: *const Emitter, bounds: struct { before: u32, position: u32 }) u32 {
    assert(bounds.before < bounds.position);
    assert(bounds.position < emitter.count);

    if (emitter.tokens[bounds.before].kind != .comment) return bounds.before;
    return commenting.back(emitter, bounds.position) orelse bounds.before;
}

fn value_wrap_argued(
    emitter: *const Emitter,
    listing: ?core.Frame,
    leading: u32,
    looked: bool,
) bool {
    assert(emitter.policy.assign_lines);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(leading < emitter.count);
    if (listing) |held| assert(held.close == 0 or held.close > held.open);

    const frame = listing orelse return false;
    if (frame.spread == null) return false;

    const led = emitter.tokens[leading].kind;

    const separated = led.eql(.{ .punctuation = .comma }) or
        led.eql(.{ .punctuation = .paren_open });

    const listed = frame.kind.eql(.{ .punctuation = .paren_open });
    const called = separated and listed and list.calling(emitter, frame.open);

    if (!called) {
        if (!looked) return false;
    }

    return !argued_commented(emitter, &frame);
}

fn value_wrap_arrayed(
    emitter: *const Emitter,
    bounds: struct { leading: u32, position: u32 },
    listing: ?core.Frame,
) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.policy.assign_lines);
    assert(bounds.leading < bounds.position);
    if (listing) |held| assert(held.close == 0 or held.close > held.open);

    const frame = listing orelse return false;
    if (frame.spread == null) return false;
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;

    const led = emitter.tokens[bounds.leading].kind;

    const separated = led.eql(.{ .punctuation = .comma }) or
        led.eql(.{ .punctuation = .bracket_open });

    if (!separated) return false;

    if (emit.back_of(emitter, frame.open)) |before| {
        if (walk.ends_operand(emitter.tokens[before].kind)) return false;
    }

    return !argued_commented(emitter, &frame);
}

fn value_wrap_returning(emitter: *const Emitter, leading: u32, pushed: bool) ?core.Frame {
    assert(leading < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.wraps_owed == 0) return null;

    const held = emitter.wrapped[wrap.run_top(emitter)];
    if (held.wrap != .parens) return null;
    if (held.depth + @intFromBool(pushed) != emitter.depth) return null;

    const separated = leading == held.start or emitter.tokens[leading].is_punctuation(.comma);
    if (!separated) return null;

    const head = emit.ahead_of(emitter, held.start) orelse return null;
    if (!span.wrapping_sequence(emitter, head)) return null;

    var returned = core.Frame.empty;

    returned.close = emit.ahead_of(emitter, held.close) orelse return null;
    returned.open = held.start;

    if (argued_commented(emitter, &returned)) return null;
    return returned;
}

fn value_wrap_sequenced(emitter: *const Emitter, listing: ?core.Frame, leading: u32) bool {
    assert(leading < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    if (listing) |held| assert(held.close == 0 or held.close > held.open);

    if (!emitter.policy.chain_simples) return false;

    const frame = listing orelse return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;

    const token = emitter.tokens[leading];
    const separated = token.is_punctuation(.comma) or leading == frame.open;
    if (!separated) return false;
    if (!bind.sequence_spread(emitter, frame.open)) return false;
    return !argued_commented(emitter, &frame);
}

fn value_wrap_grouped(emitter: *const Emitter, before: u32, seated: ?core.Frame) bool {
    assert(before < emitter.count);
    assert(emitter.policy.assign_lines);

    if (!emitter.policy.spread_values) return false;
    if (seated) |held| assert(held.close == 0 or held.close > held.open);

    const held = seated orelse return false;
    if (held.open != before) return false;

    if (walk.substituting(emitter.source, emitter.tokens[before])) {
        return tmpl.hole_indents(emitter, .{ .close = held.close, .open = held.open });
    }

    if (!emitter.tokens[before].is_punctuation(.paren_open)) return false;
    if (!held.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (list.calling(emitter, before)) return false;
    if (split.headed(emitter, before)) return false;
    if (unite.hole_operand(emitter, before) != null) return false;
    if (lambda_paren(emitter, before)) return false;

    const ahead = emit.back_of(emitter, before) orelse return true;
    const text = emitter.tokens[ahead].text(emitter.source);
    const jumps = walk.eql(text, "return") or walk.eql(text, "throw");
    if (!jumps) return true;
    return !value_returned(emitter, before);
}

fn value_wrap_branched(
    emitter: *const Emitter,
    coloned: u32,
    pushed: bool,
    outer: ?core.Frame,
) bool {
    assert(coloned < emitter.count);
    assert(emitter.policy.assign_lines);

    if (!emitter.tokens[coloned].is_punctuation(.colon)) return false;
    if (outer) |held| assert(held.close == 0 or held.close > held.open);

    if (pushed) {
        const open = if (outer) |frame| frame.open else 0;
        return tern.ternary_within(emitter, .{ .colon = coloned, .stop = open });
    }

    return tern.ternary(emitter, coloned);
}

fn value_wrap_group(
    emitter: *const Emitter,
    position: u32,
    held: core.Frame,
) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(held.open < held.close);

    if (walk.substituting(emitter.source, emitter.tokens[held.open])) {
        return value_grouped(emitter, .{ .close = held.close, .position = position }, true);
    }

    const operand = value_wrap_operand(emitter, held.close);

    if (operand) {
        if (tern.ternary_tested_by(emitter, position)) |question| {
            if (question < held.close) return value_headed(emitter, position);
        }
    }

    return value_grouped(
        emitter,
        .{ .close = held.close, .position = position },
        held.spread != null,
    );
}

fn value_wrap_operand(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.policy.assign_lines);

    const after = emit.ahead_of(emitter, close) orelse return true;
    const token = emitter.tokens[after];
    if (walk.is_open(token.kind)) return false;
    if (emit.is_dot(emitter, after)) return false;
    return !walk.eql(token.text(emitter.source), "`");
}

fn value_wrap_close(emitter: *const Emitter, wrapping: *const ValueWrap) u32 {
    assert(wrapping.paired or wrapping.argued);
    assert(emitter.policy.assign_lines);
    if (wrapping.outer) |held| assert(held.close == 0 or held.close > held.open);
    if (wrapping.listing) |held| assert(held.close == 0 or held.close > held.open);

    if (wrapping.paired) {
        if (wrapping.outer) |frame| return frame.close;
    }

    if (wrapping.argued) {
        if (wrapping.listing) |frame| return frame.close;
    }

    return line.frame(emitter).close;
}

fn value_wrap_element(
    emitter: *const Emitter,
    position: u32,
    wrapping: *const ValueWrap,
) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(wrapping.paired or wrapping.argued);
    if (wrapping.outer) |held| assert(held.close == 0 or held.close > held.open);
    if (wrapping.listing) |held| assert(held.close == 0 or held.close > held.open);

    const close = value_wrap_close(emitter, wrapping);
    const end = valued_element_in(emitter, .{ .close = close, .head = position }) orelse
        return null;
    const stop = emit.back_of(emitter, end) orelse return null;
    if (stop <= position) return null;

    if (valued_question(emitter, .{ .head = position, .stop = stop })) |question| {
        const held = emit.back_of(emitter, question) orelse return null;
        if (held <= position) return null;
        if (!valued_binary(emitter, .{ .head = position, .stop = held })) return null;
        return .{ held, .paired };
    }

    if (!valued_binary(emitter, .{ .head = position, .stop = stop })) return null;
    if (call.binary_inline_pair(emitter, .{ .head = position, .stop = stop })) return null;
    if (wrapping.argued) return .{ stop, .argued };
    if (call.binary_fluid(emitter, .{ .head = position, .stop = stop })) return .{ stop, .argued };
    return .{ stop, .paired };
}

pub fn lambda_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    const text = emitter.tokens[after].text(emitter.source);

    assert(after > close);

    if (walk.eql(text, "=>")) return true;
    if (!walk.eql(text, ":")) return false;
    if (tern.ternary(emitter, after)) return false;
    return arrow_typed_ahead(emitter, close) != null;
}

fn branch_parenthesized(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = emit.back_of(emitter, open) orelse return false;

    if (!branch_parenthesized_whole(emitter, open)) return false;

    const stop = branch_parenthesized_stop(emitter, open);
    const question = branch_parenthesized_question(emitter, .{ .held = held, .stop = stop }) orelse
        return false;
    const tested = tern.ternary_head(emitter, question) orelse return false;
    const seat = emit.back_of(emitter, tested) orelse return true;
    const token = emitter.tokens[seat];
    const word = token.text(emitter.source);
    if (walk.eql(word, "return")) return false;
    if (walk.eql(word, "throw")) return false;
    if (token.is_punctuation(.comma)) return branch_parenthesized_listed(emitter, seat);
    if (!token.is_punctuation(.paren_open)) return true;
    return !list.calling(emitter, seat);
}

fn branch_parenthesized_listed(emitter: *const Emitter, comma: u32) bool {
    assert(comma < emitter.count);
    assert(emitter.tokens[comma].is_punctuation(.comma));

    if (!emitter.policy.chain_simples) return false;

    const open = bind.enclosing_open(emitter, comma) orelse return false;
    return emitter.tokens[open].is_punctuation(.bracket_open);
}

fn branch_parenthesized_whole(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return true;
    const after = emit.ahead_of(emitter, close) orelse return true;
    const token = emitter.tokens[after];

    assert(after > close);

    if (walk.is_close(token.kind)) return true;
    if (token.kind == .block_end) return true;
    if (token.is_punctuation(.colon)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn branch_parenthesized_stop(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    for (0..emitter.depth) |offset| {
        const at = emitter.depth - 1 - @as(u32, @intCast(offset));
        if (emitter.nest[at].open != open) continue;
        if (at == 0) return 0;
        assert(emitter.nest[at - 1].open < std.math.maxInt(u32));

        return emitter.nest[at - 1].open;
    }

    return 0;
}

fn branch_parenthesized_question(
    emitter: *const Emitter,
    bounds: struct { held: u32, stop: u32 },
) ?u32 {
    assert(bounds.held < emitter.count);
    assert(bounds.stop < emitter.count);

    const text = emitter.tokens[bounds.held].text(emitter.source);

    if (walk.eql(text, "?")) {
        if (tern.optional(emitter, bounds.held)) return null;
        return bounds.held;
    }

    if (!walk.eql(text, ":")) return null;
    return tern.ternary_question(emitter, .{ .colon = bounds.held, .stop = bounds.stop });
}

fn value_returned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return true;
    const held = emit.ahead_of(emitter, close) orelse return true;

    assert(held > close);

    return emitter.tokens[held].is_punctuation(.semicolon);
}

fn wrap_frame(emitter: *const Emitter, position: u32) ?core.Frame {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const opened: u32 = @intFromBool(walk.is_open(emitter.tokens[position].kind));
    if (emitter.depth < 1 + opened) return null;
    return emitter.nest[emitter.depth - 1 - opened];
}

fn test_stated_before(
    emitter: *const Emitter,
    bounds: struct { before: u32, position: u32 },
) u32 {
    assert(bounds.before < bounds.position);
    assert(bounds.position < emitter.count);

    if (!split.unsourced(emitter)) return bounds.before;
    if (emitter.tokens[bounds.position].kind == .comment) return bounds.before;
    return emitter.brackets.code_before(bounds.position) orelse bounds.before;
}

fn test_stated(emitter: *const Emitter, bounds: struct { before: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.before < emitter.count);

    const before = test_stated_before(
        emitter,
        .{ .before = bounds.before, .position = bounds.position },
    );
    const placed = if (edge.inside_a_body(emitter))
        test_stated_body(emitter, before)
    else
        test_stated_frame(emitter, before);

    if (!placed) return false;

    return tern.ternary_tested_by(emitter, bounds.position) != null;
}

fn test_stated_body(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[before];
    if (token.kind == .block_start) return true;
    if (token.kind == .block_end) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn test_stated_frame(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (bind.sequence_grouped(emitter)) {
        if (test_stated_sequence(emitter, before)) return true;
    }

    if (emitter.depth == 0) return false;
    if (before != line.frame(emitter).open) return false;
    return split.headed(emitter, before);
}

fn test_stated_sequence(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.depth > 0);

    if (emitter.tokens[before].is_punctuation(.comma)) return true;
    return before == line.frame(emitter).open;
}

fn value_headed(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const end = value_branch(emitter, position) orelse return null;
    const held = emit.back_of(emitter, end) orelse return null;
    const found = tern.value_tested(emitter, .{ .end = held, .position = position }) orelse
        return null;

    assert(held < end);

    if (found[0] >= held) return null;
    return found;
}

fn value_branched(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const end = value_branch(emitter, position) orelse return null;
    const tail = emit.back_of(emitter, end) orelse return null;
    const found = tern.value_tested(emitter, .{ .end = tail, .position = position }) orelse
        return null;
    const colon = commenting.back(emitter, position) orelse return null;

    assert(tail < end);

    const enclosing = bind.enclosing_open(emitter, colon) orelse 0;
    const question = tern.ternary_question(emitter, .{ .colon = colon, .stop = enclosing }) orelse
        return found;

    return tern.branch_wrap(emitter, .{ .end = tail, .question = question }, found);
}

pub fn binary_stop_at(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    for (binary_stops) |word| {
        if (walk.eql(text, word)) return true;
    }

    return false;
}

pub fn binary_run(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(position);
    const top = core.memo_top(emitter);
    var head: u32 = 0;
    var stop: u32 = 0;

    if (binary_run_cached(emitter, .{ .angles = angles, .position = position, .top = top })) |hit| {
        head = hit[0];
        stop = hit[1];
    } else {
        const left = binary_run_head(emitter, position) orelse return null;
        const right = binary_run_stop(emitter, position) orelse return null;

        head = left.edge;
        stop = right.edge;
        binary_run_store(emitter, &.{
            .angles = angles,
            .cacheable = left.cacheable and right.cacheable,
            .has_jumps = left.has_jumps or right.has_jumps,
            .head = head,
            .position = position,
            .stop = stop,
            .top = top,
        });
    }

    for (0..emitter.count) |_| {
        if (stop <= position) break;
        if (!emit.comment_ended(emitter, stop)) break;

        stop = emit.back_of(emitter, stop) orelse return null;
    }

    if (head >= position) return null;
    if (stop <= position) return null;
    return .{ head, stop };
}

fn binary_run_store(
    emitter: *const Emitter,
    bounds: *const struct {
        angles: u32,
        cacheable: bool,
        has_jumps: bool,
        head: u32,
        position: u32,
        stop: u32,
        top: u32,
    },
) void {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!bounds.cacheable) return;
    if (bounds.head >= bounds.stop) return;

    if (bounds.top != core.memo_none) {
        if (bounds.position <= bounds.top) return;
        if (bounds.head <= bounds.top) return;
    }

    const token = emitter.tokens[bounds.position];
    if (walk.is_open(token.kind)) return;
    if (walk.is_close(token.kind)) return;
    if (binary_stop_at(token.text(emitter.source))) return;

    emitter.memos.binary_run = .{
        .angles = bounds.angles,
        .depth = emitter.depth,
        .has_jumps = bounds.has_jumps,
        .head = bounds.head,
        .stop = bounds.stop,
        .top = bounds.top,
        .valid = true,
    };
}

fn binary_run_cached(
    emitter: *const Emitter,
    bounds: struct { angles: u32, position: u32, top: u32 },
) ?struct { u32, u32 } {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const cache = &emitter.memos.binary_run;
    if (!cache.valid) return null;
    if (cache.angles != bounds.angles) return null;
    if (cache.depth != emitter.depth) return null;
    if (cache.top != bounds.top) return null;
    if (bounds.position <= cache.head) return null;
    if (bounds.position >= cache.stop) return null;

    if (cache.has_jumps) {
        if (!core.at_frontier(emitter, bounds.position)) return null;
    }

    const token = emitter.tokens[bounds.position];
    if (walk.is_open(token.kind)) return null;
    if (walk.is_close(token.kind)) return null;
    if (binary_stop_at(token.text(emitter.source))) return null;
    return .{ cache.head, cache.stop };
}

fn binary_run_angled(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.position < emitter.count);

    return emitter.brackets.angles_at(bounds.held) > emitter.brackets.angles_at(bounds.position);
}

fn binary_run_head(emitter: *const Emitter, position: u32) ?BinaryRunEdge {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var cacheable = false;
    var has_jumps = false;
    var head = position;

    for (0..emitter.count) |_| {
        const before = emit.back_of(emitter, head) orelse {
            cacheable = true;

            break;
        };
        const token = emitter.tokens[before];
        const closes = walk.is_close(token.kind);

        if (walk.is_open(token.kind)) {
            cacheable = true;

            break;
        }

        if (binary_run_angled(emitter, .{ .held = before, .position = position })) {
            if (!closes) {
                has_jumps = true;
                head = before;

                continue;
            }
        }

        if (closes) {
            has_jumps = true;
            head = emitter.brackets.open_of(before) orelse return null;

            continue;
        }

        const stopped = token.kind != .string and binary_stop_at(token.text(emitter.source));
        const stop_here = walk.substituting(emitter.source, token) or stopped;

        if (stop_here) {
            cacheable = true;

            break;
        }

        head = before;
    }

    return .{ .cacheable = cacheable, .edge = head, .has_jumps = has_jumps };
}

fn binary_run_stop(emitter: *const Emitter, position: u32) ?BinaryRunEdge {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var cacheable = false;
    var has_jumps = false;
    var skipped_unit = false;
    var stop = position;

    for (0..emitter.count) |_| {
        const after = emit.ahead_of(emitter, stop) orelse {
            cacheable = true;

            break;
        };

        const token = emitter.tokens[after];

        if (tmpl.spanned_unit(emitter, after)) |end| {
            if (token.kind != .string) skipped_unit = true;

            has_jumps = true;
            stop = end;

            continue;
        }

        if (walk.is_open(token.kind)) {
            has_jumps = true;
            stop = join.closing_of(emitter, after) orelse return null;

            continue;
        }

        if (walk.is_close(token.kind)) {
            cacheable = true;

            break;
        }

        if (binary_run_angled(emitter, .{ .held = after, .position = position })) {
            has_jumps = true;
        } else if (binary_stop_at(token.text(emitter.source))) {
            cacheable = true;

            break;
        } else {}

        stop = after;
    }

    return .{
        .cacheable = cacheable and !skipped_unit,
        .edge = stop,
        .has_jumps = has_jumps,
    };
}

pub fn value_branch(emitter: *const Emitter, position: u32) ?u32 {
    assert(position <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const top = core.memo_top(emitter);
    const cache = &emitter.memos.value_branch;

    if (value_branch_hit(emitter, cache, .{ .position = position, .top = top })) {
        return cache.result;
    }

    const scanned = value_branch_scan(emitter, position);

    value_branch_store(emitter, &.{
        .end = scanned.end,
        .has_jumps = scanned.has_jumps,
        .owed_max = scanned.owed_max,
        .position = position,
        .result = scanned.result,
        .top = top,
    });

    return scanned.result;
}

fn value_branch_scan(emitter: *const Emitter, position: u32) ValueBranchScan {
    assert(position <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var has_jumps = false;
    var owed: u32 = 0;
    var owed_max: u32 = 0;
    var result: ?u32 = null;
    var scan = position;

    while (scan < emitter.count) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            has_jumps = true;
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            has_jumps = true;
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) {
                result = scan;

                break;
            }

            depth -= 1;
        } else if (depth == 0) {
            const stopped = emitter.tokens[scan].is_punctuation(.comma) or
                emitter.tokens[scan].is_punctuation(.semicolon);

            if (stopped) {
                result = scan;

                break;
            }

            owed = value_branch_owed(emitter, .{ .owed = owed, .scan = scan }) orelse {
                result = scan;

                break;
            };
            owed_max = @max(owed_max, owed);
        } else {}

        scan += 1;
    }

    return .{ .end = scan, .has_jumps = has_jumps, .owed_max = owed_max, .result = result };
}

fn value_branch_store(
    emitter: *const Emitter,
    bounds: *const struct {
        end: u32,
        has_jumps: bool,
        owed_max: u32,
        position: u32,
        result: ?u32,
        top: u32,
    },
) void {
    assert(bounds.position <= bounds.end);
    assert(bounds.end <= emitter.count);

    if (bounds.owed_max > 1) return;
    if (bounds.end <= bounds.position) return;
    if (bounds.position >= emitter.count) return;

    if (bounds.top != core.memo_none) {
        if (bounds.position <= bounds.top) return;
    }

    const kind = emitter.tokens[bounds.position].kind;
    if (walk.is_open(kind)) return;
    if (kind == .block_start) return;

    emitter.memos.value_branch = .{
        .depth = emitter.depth,
        .end = bounds.end,
        .has_jumps = bounds.has_jumps,
        .owed_max = bounds.owed_max,
        .result = bounds.result,
        .start = bounds.position,
        .top = bounds.top,
        .valid = true,
    };
}

fn value_branch_hit(
    emitter: *const Emitter,
    cache: *const core.ValueBranchCache,
    bounds: struct { position: u32, top: u32 },
) bool {
    assert(bounds.position <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!cache.valid) return false;
    if (cache.depth != emitter.depth) return false;
    if (cache.top != bounds.top) return false;
    if (bounds.position < cache.start) return false;
    if (bounds.position >= cache.end) return false;

    if (cache.has_jumps) {
        if (bounds.position < emitter.count) {
            if (!core.at_frontier(emitter, bounds.position)) return false;
        }
    }

    if (cache.owed_max == 0) return true;
    if (bounds.position >= emitter.count) return false;

    const previous = commenting.back(emitter, bounds.position) orelse return false;
    if (!emitter.tokens[previous].is_punctuation(.colon)) return false;
    return tern.ternary(emitter, previous);
}

fn value_branch_owed(emitter: *const Emitter, bounds: struct { owed: u32, scan: u32 }) ?u32 {
    assert(bounds.scan < emitter.count);
    assert(bounds.owed <= emitter.count);

    const token = emitter.tokens[bounds.scan];

    if (walk.eql(token.text(emitter.source), "?")) {
        if (tern.optional(emitter, bounds.scan)) return bounds.owed;
        assert(bounds.owed + 1 < std.math.maxInt(u32));

        return bounds.owed + 1;
    }

    if (!token.is_punctuation(.colon)) return bounds.owed;
    if (emit.labels_case(emitter, bounds.scan)) return null;
    if (!tern.ternary(emitter, bounds.scan)) return bounds.owed;
    if (bounds.owed == 0) return null;
    assert(bounds.owed - 1 < std.math.maxInt(u32));

    return bounds.owed - 1;
}

fn argued_commented(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open <= frame.close);
    assert(frame.close < emitter.count);

    const pair: core.Pair = .{ .close = frame.close, .open = frame.open };
    if (!frame_commented(emitter, pair)) return false;
    if (core.memo_pair_flag(emitter, .argued_commented, pair)) |answer| return answer;

    const commented = argued_commented_scanned(emitter, frame);

    core.memo_store_pair_flag(emitter, .argued_commented, pair, commented);

    return commented;
}

fn frame_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open <= pair.close);
    assert(pair.close < emitter.count);

    if (core.memo_pair_flag(emitter, .frame_commented, pair)) |answer| return answer;

    const commented =
        measure.commented_between(emitter, .{ .from = pair.open, .to = pair.close });

    core.memo_store_pair_flag(emitter, .frame_commented, pair, commented);

    return commented;
}

fn argued_commented_scanned(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open <= frame.close);
    assert(frame.close < emitter.count);

    for (frame.open..frame.close) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .comment) continue;
        if (operator_trailed(emitter, scan)) continue;
        if (comment_inline(emitter, scan)) continue;
        if (operator_led_comment(emitter, scan)) continue;
        if (argument_led_comment(emitter, scan, frame)) continue;
        if (argument_nested_comment(emitter, scan, frame)) continue;
        return true;
    }

    return false;
}

fn argument_nested_comment(
    emitter: *const Emitter,
    comment: u32,
    frame: *const core.Frame,
) bool {
    assert(frame.open < comment);
    assert(comment < frame.close);

    const before = emitter.brackets.code_before(comment) orelse return false;
    if (before <= frame.open) return false;
    if (walk.eql(emitter.tokens[before].text(emitter.source), "=>")) return false;

    const after = emitter.brackets.code_after(comment) orelse return false;
    return after < frame.close;
}

pub fn comment_inline(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    const text = emitter.tokens[comment].text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/*")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    const before = emit.back_of(emitter, comment) orelse return false;
    if (body.parts_at(emitter, .{ .position = comment, .previous = before })) return false;

    const after = emit.ahead_of(emitter, comment) orelse return false;
    return !body.parts_at(emitter, .{ .position = after, .previous = comment });
}

fn operator_trailed(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    const led = if (line.coding(emitter, comment)) |ahead|
        span.wrapping_operator(emitter, ahead)
    else
        false;

    if (led) return false;
    if (operator_standing(emitter, comment)) return true;
    if (!std.mem.startsWith(u8, emitter.tokens[comment].text(emitter.source), "//")) return false;

    const held = emit.back_of(emitter, comment) orelse return false;
    const kind = emitter.tokens[held].kind;

    assert(held < comment);

    if (kind == .comment) return false;
    if (walk.is_open(kind)) return false;
    return !body.parts_at(emitter, .{ .position = comment, .previous = held });
}

fn operator_standing(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    if (!list.comment_standing(emitter, comment)) return false;

    const operator = join.coded_before(emitter, comment) orelse return false;

    assert(operator < comment);

    return span.wrapping_operator(emitter, operator);
}

pub fn value_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.assign_lines) return false;

    const assigned = emitter.tokens[step.prior].is_punctuation(.assign) or
        compound_assign(emitter, step.prior);

    if (!assigned) return false;
    if (emitter.line_first > step.prior) return false;

    if (emitter.tokens[step.position].kind == .comment) {
        if (body.parts_at(
            emitter,
            .{ .position = step.position, .previous = step.prior },
        )) return false;
    }

    const tail = value_lead(emitter, step.position) orelse return false;
    const width = span.printed_columns(emitter, .{ .from = emitter.line_first, .to = tail });

    assert(tail >= step.position);

    return emitter.printed * emitter.options.indent_width + width <= emitter.options.line_width;
}

fn value_lead(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const end = call.valued_semicolon(emitter, position) orelse return null;
    const stop = emit.back_of(emitter, end) orelse return null;
    const question = valued_question(emitter, .{ .head = position, .stop = stop }) orelse
        return null;
    const tail = emit.back_of(emitter, question) orelse return null;
    if (tail < position) return null;
    if (valued_binary(emitter, .{ .head = position, .stop = tail })) return null;

    for (position..question) |index| {
        const scan: u32 = @intCast(index);
        if (!walk.is_open(emitter.tokens[scan].kind)) continue;
        if (value_lead_empty(emitter, scan)) continue;
        assert(scan <= emitter.count);

        return scan;
    }

    return tail;
}

fn value_lead_empty(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(walk.is_open(emitter.tokens[open].kind));

    const after = emit.ahead_of(emitter, open);
    const close = join.closing_of(emitter, open);
    const held = after orelse return close == null;
    const shut = close orelse return false;

    return held == shut;
}

fn valued_question(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(extent.head < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (valued_spanned(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (valued_questioned(emitter, scan)) return scan;
        } else {}

        scan += 1;
    }

    return null;
}

fn valued_questioned(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "?")) return false;
    return !tern.optional(emitter, scan);
}

fn valued_spanned(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (call.spanned_body(emitter, scan)) |end| return end;
    return tmpl.spanned_unit(emitter, scan);
}

fn valued_object_in(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(frame.open <= frame.close);

    if (frame.kind != .block_start) return false;

    const before = emitter.brackets.code_before(frame.open) orelse return false;

    assert(before < frame.open);

    return wide.objected(emitter, before, emitter.tokens[before]);
}

fn valued_element_in(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) ?u32 {
    assert(bounds.close < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.head < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.close) {
        if (emit.quiet_at(emitter, scan)) {
            scan = emit.quiet_past(emitter, .{ .close = bounds.close, .position = scan });

            continue;
        }

        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.comma)) return scan;
        } else {}

        scan += 1;
    }

    if (bounds.close > bounds.head) return bounds.close;
    return null;
}

fn word_listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len > 0);

    for (words) |listed| {
        if (walk.eql(listed, word)) return true;
    }

    return false;
}

pub fn operator_led_comment(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line_comment(emitter, comment)) return false;

    const before = comment_run_end(emitter, comment, false) orelse return false;
    const after = comment_run_end(emitter, comment, true);

    if (!span.wrapping_operator(emitter, before)) return false;

    const held = after orelse return false;
    return emitter.tokens[held].kind != .comment;
}

fn argument_led_comment(emitter: *const Emitter, comment: u32, frame: *const core.Frame) bool {
    assert(comment < emitter.count);
    assert(frame.open <= comment);

    if (!line_comment(emitter, comment)) return false;

    const before = comment_run_end(emitter, comment, false) orelse return false;
    if (before != frame.open) return false;

    const after = comment_run_end(emitter, comment, true) orelse return false;
    return after < frame.close;
}

pub fn line_comment(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[comment];
    if (token.kind != .comment) return false;
    return std.mem.startsWith(u8, token.text(emitter.source), "//");
}

fn comment_run_end(emitter: *const Emitter, comment: u32, forward: bool) ?u32 {
    assert(comment < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = if (forward) emit.ahead_of(emitter, comment) else emit.back_of(emitter, comment);

    for (0..comment_run_max) |_| {
        const held = scan orelse break;
        if (!line_comment(emitter, held)) break;

        scan = if (forward) emit.ahead_of(emitter, held) else emit.back_of(emitter, held);
    }

    return scan;
}

fn operator_trailed_comment(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    if (!std.mem.startsWith(u8, emitter.tokens[comment].text(emitter.source), "/*")) return false;

    const before = emit.back_of(emitter, comment) orelse return false;
    if (emitter.tokens[before].kind == .comment) return false;
    if (body.parts_at(emitter, .{ .position = comment, .previous = before })) return false;

    const after = emit.ahead_of(emitter, comment) orelse return false;
    if (!span.wrapping_operator(emitter, after)) return false;
    return !body.parts_at(emitter, .{ .position = after, .previous = comment });
}

fn cast_led_comment(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.count);
    assert(emitter.tokens[comment].kind == .comment);

    const after = emit.ahead_of(emitter, comment) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.paren_open)) return false;
    if (body.parts_at(emitter, .{ .position = after, .previous = comment })) return false;
    return sole.cast_commented(emitter, after);
}

fn value_grouped(
    emitter: *const Emitter,
    cursor: core.Cursor,
    spread: bool,
) ?struct { u32, core.Wrap } {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    const stop = emit.back_of(emitter, cursor.close) orelse return null;
    if (stop <= cursor.position) return null;
    if (!valued_binary(emitter, .{ .head = cursor.position, .stop = stop })) return null;

    for (cursor.position..stop + 1) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .comment) continue;
        if (operator_led_comment(emitter, scan)) continue;
        if (operator_trailed_comment(emitter, scan)) continue;
        if (operator_standing(emitter, scan)) continue;
        if (cast_led_comment(emitter, scan)) continue;
        return null;
    }

    const branched = if (emit.back_of(emitter, cursor.position)) |open|
        branch_parenthesized(emitter, open)
    else
        false;

    const tested = value_grouped_tested(emitter, cursor);

    if (spread) return .{ stop, .paired };
    if (branched) return .{ stop, .paired };
    if (tested) return .{ stop, .paired };
    return .{ stop, .argued };
}

fn value_grouped_tested(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const question = emit.ahead_of(emitter, cursor.close) orelse return false;
    if (!walk.eql(emitter.tokens[question].text(emitter.source), "?")) return false;
    if (tern.optional(emitter, question)) return false;

    const head = tern.ternary_head(emitter, question);
    const before = emit.back_of(emitter, cursor.position);

    if (head) |held| {
        const seat = before orelse return false;
        if (held != seat) return false;
    } else {
        if (before != null) return false;
    }

    return !tern.ternary_indents(emitter, question);
}

pub fn grouped_flat(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.spread_values) return false;
    if (emitter.depth == 0) return false;

    const nested = line.frame(emitter).open == position;
    if (emitter.depth == @intFromBool(nested)) return false;

    const frame = emitter.nest[emitter.depth - 1 - @intFromBool(nested)];
    if (frame.spread == null) return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (emit.back_of(emitter, position) != frame.open) return false;
    if (list.calling(emitter, frame.open)) return false;
    if (split.headed(emitter, frame.open)) return false;

    const unary = grouped_flat_unary(emitter, frame.open);

    if (!unary) {
        const membered = if (emit.ahead_of(emitter, frame.close)) |held|
            grouped_flat_membered(emitter, held)
        else
            false;

        if (!membered) return false;
    }

    const stop = emit.back_of(emitter, frame.close) orelse return false;
    return !run_soled(emitter, .{ .head = position, .stop = stop });
}

pub fn unary_grouped(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.spread_values) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    return grouped_flat_unary(emitter, frame.open);
}

fn grouped_flat_unary(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, open) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (word_listed(&flat_unaries, text)) return true;

    const signed = walk.eql(text, "-") or walk.eql(text, "+");
    if (!signed) return false;

    const before = emit.back_of(emitter, held) orelse return true;
    return !emitter.tokens[before].ends_a_value();
}

fn grouped_flat_membered(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emit.is_dot(emitter, held)) return true;
    if (emitter.tokens[held].is_punctuation(.bracket_open)) return true;
    return emitter.tokens[held].is_punctuation(.paren_open);
}

fn run_soled(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (extent.head > extent.stop) return false;

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const ranked = span.operand_ranked(emitter, extent, &ranks) orelse return false;

    assert(ranked <= binary_operator_max);

    if (ranked == 0) return false;

    var floor: u32 = std.math.maxInt(u32);

    for (ranks[0..ranked]) |rank| floor = @min(floor, rank[1]);

    var floored: u32 = 0;
    var operator: u32 = 0;

    for (ranks[0..ranked]) |rank| {
        if (rank[1] != floor) continue;

        if (floored == 0) operator = rank[0];

        floored += 1;
    }

    if (floored != 1) return false;

    const logical = floor <= logical_level_max;

    for (ranks[0..ranked]) |rank| {
        if (rank[0] == operator) continue;
        if ((rank[1] <= logical_level_max) == logical) return false;
    }

    if (wrap.operand_side_run(
        emitter,
        .{ .from = extent.head, .to = operator },
        logical,
    )) return false;
    return !wrap.operand_side_run(emitter, .{ .from = operator, .to = extent.stop + 1 }, logical);
}

pub fn value_owned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.spread_values) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, pair.open)) return false;
    if (split.headed(emitter, pair.open)) return false;

    const given = if (emit.back_of(emitter, pair.open)) |before|
        !value_owned_jumped(emitter, before)
    else
        true;

    const leading = emit.ahead_of(emitter, pair.open) orelse return false;
    if (leading >= pair.close) return false;

    const stop = emit.back_of(emitter, pair.close) orelse return false;

    if (!given) return false;
    if (stop <= leading) return false;
    return valued_binary(emitter, .{ .head = leading, .stop = stop });
}

fn value_owned_jumped(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[before].kind == .string) return false;

    const text = emitter.tokens[before].text(emitter.source);
    if (walk.eql(text, "return")) return true;
    return walk.eql(text, "throw");
}

pub fn parenthesized(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.arrow_parens) return null;
    if (!emitter.tokens[position].is_punctuation(.paren_open)) return null;
    if (unite.arrow_valued(emitter, position)) return null;

    const held = emit.ahead_of(emitter, position) orelse return null;
    if (emitter.tokens[held].kind != .identifier) return null;

    var close = emit.ahead_of(emitter, held) orelse return null;

    if (emitter.tokens[close].is_punctuation(.comma)) {
        close = emit.ahead_of(emitter, close) orelse return null;
    }

    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const arrow = emit.ahead_of(emitter, close) orelse return null;

    assert(arrow > close);

    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;
    return close;
}

pub fn trailed_already(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const comment_at = emit.word_before(emitter, close) orelse return false;
    if (emitter.tokens[comment_at].kind != .comment) return false;
    if (jsx.comment_held(emitter, comment_at)) return false;

    const held = commenting.back(emitter, comment_at) orelse return false;
    const head = comment_head(emitter, comment_at);
    if (body.parts_at(emitter, .{ .position = head, .previous = held })) return true;
    if (trailed_comma(emitter, held)) return true;
    if (emitter.tokens[held].is_punctuation(.comma)) return true;
    if (emitter.tokens[held].is_punctuation(.semicolon)) {
        return split.dropped_ahead(emitter, held) != close;
    }

    for (head..comment_at) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .comment) continue;
        if (trailed_comma(emitter, scan)) return true;
    }

    return false;
}

pub fn trailed_standing(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const comment_at = emit.word_before(emitter, close) orelse return false;
    if (emitter.tokens[comment_at].kind != .comment) return false;

    const held = commenting.back(emitter, comment_at) orelse return false;
    var previous = held;

    for (held + 1..comment_at + 1) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .comment) continue;
        if (body.parts_at(emitter, .{ .position = scan, .previous = previous })) return true;

        previous = scan;
    }

    return false;
}

fn comment_head(emitter: *const Emitter, comment_at: u32) u32 {
    assert(comment_at < emitter.count);
    assert(emitter.tokens[comment_at].kind == .comment);

    var head = comment_at;

    while (emit.word_before(emitter, head)) |above| {
        assert(above < head);

        if (emitter.tokens[above].kind != .comment) break;

        head = above;
    }

    assert(emitter.tokens[head].kind == .comment);

    return head;
}

pub fn bodied_of(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var angles: u32 = 0;
    var depth: u32 = 0;

    for (position + 1..emitter.count) |index| {
        const scan: u32 = @intCast(index);
        const token = emitter.tokens[scan];
        const settled = depth == 0 and angles == 0;

        if (token.kind == .block_start) {
            if (settled) return emit.closing(emitter, scan);
        }

        if (depth == 0) {
            const text = token.text(emitter.source);

            if (walk.eql(text, "<")) {
                angles += 1;
            } else if (angles > 0) {
                if (all_greater(text)) angles -|= @intCast(text.len);
            } else {}
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (token.is_punctuation(.semicolon)) {
            if (settled) return null;
        } else {}
    }

    return null;
}

pub fn alias_refused(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!aliased(emitter, equals)) return false;
    if (!alias_complex_parameters(emitter, equals)) return false;
    return alias_broken_value(emitter, equals) == null;
}

pub fn alias_conditional(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emit.ahead_of(emitter, equals) orelse return null;
    const end = call.valued_semicolon(emitter, head) orelse return null;
    const angles = emitter.brackets.angles_at(head);

    assert(end < emitter.count);

    var depth: u32 = 0;
    var extended: ?u32 = null;
    var scan = head;

    while (scan < end) : (scan += 1) {
        const token = emitter.tokens[scan];
        const argued = emitter.brackets.angles_at(scan) > angles;
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(token.kind) or token.kind == .block_end;
        const nested = depth > 0 or argued;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (nested) {} else {
            const text = token.text(emitter.source);
            const questioned = walk.eql(text, "?") and !tern.optional(emitter, scan);

            if (walk.eql(text, "extends")) extended = extended orelse scan;
            if (questioned) return alias_conditional_end(
                emitter,
                .{ .end = end, .head = head, .question = scan },
                extended,
            );
        }
    }

    return null;
}

fn alias_conditional_end(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, question: u32 },
    extended: ?u32,
) ?u32 {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < bounds.end);
    if (extended) |held| assert(held < emitter.count);

    const extends = extended orelse return null;

    assert(extends < bounds.question);

    if (extends <= bounds.head) return null;

    const after = emit.ahead_of(emitter, extends) orelse return null;

    const generic = alias_generic(emitter, .{ .start = bounds.head, .stop = extends }) or
        alias_generic(emitter, .{ .start = after, .stop = bounds.question });

    if (!generic) return null;
    return bounds.end;
}

fn alias_generic(emitter: *const Emitter, bounds: struct { start: u32, stop: u32 }) bool {
    assert(bounds.start <= bounds.stop);
    assert(bounds.stop < emitter.count);

    var from = bounds.start;
    var to = bounds.stop;

    for (0..alias_paren_max) |_| {
        if (from >= to) return false;
        if (!emitter.tokens[from].is_punctuation(.paren_open)) break;

        const close = join.closing_of(emitter, from) orelse return false;
        const after = emit.ahead_of(emitter, close) orelse return false;
        if (after != to) break;

        from = emit.ahead_of(emitter, from) orelse return false;
        to = close;
    }

    if (from >= to) return false;
    if (walk.eql(emitter.tokens[from].text(emitter.source), "<")) return true;
    return join.generic_reference(emitter, .{ .start = from, .stop = to });
}

const Alias = struct {
    equals: u32,
    level: u32,
    opens: u32,
};

pub fn alias_parted(emitter: *const Emitter, bounds: Alias) ?u32 {
    assert(bounds.equals < emitter.count);
    assert(bounds.opens < emitter.count);

    if (alias_wide(emitter, bounds)) |close| return close;
    if (annotation_pair(emitter, bounds.equals) != null) return null;

    const close = alias_angle(emitter, bounds.equals) orelse return null;
    if (alias_complex_parameters(emitter, bounds.equals)) return close;
    return null;
}

pub fn alias_wide(emitter: *const Emitter, bounds: Alias) ?u32 {
    assert(bounds.equals < emitter.count);
    assert(bounds.opens < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.equals].text(emitter.source), "=")) return null;
    assert(bounds.level < std.math.maxInt(u32));

    if (annotation_pair(emitter, bounds.equals)) |pair| {
        if (pair.open < bounds.opens) return null;
        if (annotation_parted(emitter, pair)) return pair.close;

        const width = span.printed_columns(
            emitter,
            .{ .from = bounds.opens, .to = bounds.equals },
        ) + bounds.level * emitter.options.indent_width;

        if (width > emitter.options.line_width) return pair.close;
        return null;
    }

    const close = alias_angle(emitter, bounds.equals) orelse return null;
    const indented = bounds.level * emitter.options.indent_width;
    const columns =
        indented + span.printed_columns(emitter, .{ .from = bounds.opens, .to = bounds.equals });
    if (columns > emitter.options.line_width) return close;
    return null;
}

pub fn alias_opened(
    emitter: *const Emitter,
    bounds: struct { equals: u32, opens: u32 },
) ?u32 {
    assert(bounds.equals < emitter.count);
    assert(bounds.opens < emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const close = alias_angle(emitter, bounds.equals) orelse return null;
    const open = join.angle_head(emitter, close) orelse return null;
    if (bounds.opens <= open) return null;
    if (bounds.opens >= close) return null;
    return close;
}

fn alias_angle(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[equals].text(emitter.source), "=")) return null;

    const close = emit.back_of(emitter, equals) orelse return null;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return null;

    const open = join.angle_head(emitter, close) orelse return null;
    const name = emit.back_of(emitter, open) orelse return null;
    const word = emit.word_before(emitter, name) orelse return null;
    if (!line.word_is(emitter, word, &.{"type"})) return null;
    return close;
}

fn annotation_complex(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const colon = annotation_colon(emitter, equals) orelse return false;

    assert(colon < equals);

    if (!annotation_declared(emitter, colon)) return false;

    var head = emit.ahead_of(emitter, colon);

    for (0..emitter.count) |_| {
        const at = head orelse break;
        const dotted = emitter.tokens[at].kind == .identifier or emit.is_dot(emitter, at);
        if (!dotted) break;

        head = emit.ahead_of(emitter, at);
    }

    const open = head orelse return false;
    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    if (join.angle_close(emitter, open)) |close| {
        if (emit.ahead_of(emitter, close) == equals) {
            if (annotated_arrow_rhs(emitter, equals)) return true;
        }
    }

    return annotation_arguments_complex(emitter, .{ .equals = equals, .open = open });
}

pub fn annotated_arrow_angle(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.arrow_bodies) return false;

    const equals = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[equals].is_punctuation(.assign)) return false;
    if (!walk.eql(emitter.tokens[equals].text(emitter.source), "=")) return false;

    const open = annotation_angle_open(emitter, equals) orelse return false;
    if (join.angle_close(emitter, open) != close) return false;
    if (angle_objected(emitter, .{ .close = close, .open = open })) return false;
    return annotated_arrow_rhs(emitter, equals);
}

fn angle_objected(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (emitter.tokens[head].kind != .block_start) return false;

    const end = join.closing_of(emitter, head) orelse return false;
    return emit.ahead_of(emitter, end) == pair.close;
}

fn annotation_angle_open(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const colon = annotation_colon(emitter, equals) orelse return null;

    assert(colon < equals);

    if (!annotation_declared(emitter, colon)) return null;

    var head = emit.ahead_of(emitter, colon);

    for (0..annotation_scan_max) |_| {
        const at = head orelse break;
        const dotted = emitter.tokens[at].kind == .identifier or emit.is_dot(emitter, at);
        if (!dotted) break;

        head = emit.ahead_of(emitter, at);
    }

    const open = head orelse return null;
    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return null;
    return open;
}

fn annotated_arrow_rhs(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.arrow_bodies) return false;

    const head = emit.ahead_of(emitter, equals) orelse return false;
    const end = call.valued_semicolon(emitter, head) orelse emitter.count;
    if (head >= end) return false;

    var check = head;

    if (walk.eql(emitter.tokens[check].text(emitter.source), "async")) {
        check = emit.ahead_of(emitter, check) orelse return false;
        if (check >= end) return false;
    }

    if (walk.eql(emitter.tokens[check].text(emitter.source), "function")) return false;
    return call.functioned(emitter, .{ .from = head, .to = end });
}

fn assign_narrow_grouped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, pair.open)) return false;

    const inner = emitter.brackets.code_after(pair.open) orelse return false;
    if (walk.eql(emitter.tokens[inner].text(emitter.source), "<")) return true;

    const after = emitter.brackets.code_after(pair.close) orelse return false;
    return walk.eql(emitter.tokens[after].text(emitter.source), "!");
}

pub fn assign_narrow_step(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];
    const closed = token.is_punctuation(.paren_close) or token.is_punctuation(.bracket_close);

    if (closed) {
        const open = emitter.brackets.open_of(held) orelse return null;

        assert(open < held);

        const inner = emit.ahead_of(emitter, open) orelse return null;
        if (inner == held) return open;
        if (assign_narrow_grouped(emitter, .{ .close = held, .open = open })) return open;
        if (!token.is_punctuation(.bracket_close)) return null;
        if (emitter.tokens[inner].kind != .number) return null;
        if (emit.ahead_of(emitter, inner) != held) return null;
        return open;
    }

    if (!walk.eql(token.text(emitter.source), ">")) return null;

    const open = join.angle_head(emitter, held) orelse return null;
    const first = emit.ahead_of(emitter, open) orelse return null;
    if (first >= held) return null;
    if (!join.angle_hugged(emitter, .{ .close = held, .head = first })) return null;
    return open;
}

fn annotation_pair(emitter: *const Emitter, equals: u32) ?core.Pair {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var found: ?core.Pair = null;
    var scan = equals;

    for (0..annotation_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        const angled = walk.eql(text, ">");
        const shut = angled or walk.is_close(token.kind) or token.kind == .block_end;

        if (token.is_punctuation(.colon)) return found;

        if (shut) {
            const open = if (angled)
                join.angle_head(emitter, held)
            else
                emitter.brackets.open_of(held);

            const from = open orelse return null;
            const hollow = emit.ahead_of(emitter, from) == held;

            if (!hollow) found = .{ .close = held, .open = from };

            scan = from;
        } else {
            const typed = token.kind == .identifier or token.kind == .keyword or
                token.kind == .string or walk.eql(text, "=>") or emit.is_dot(emitter, held);

            if (!typed) return null;

            scan = held;
        }
    }

    return null;
}

fn annotation_parted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emitter.tokens[pair.open].kind == .block_start) {
        if (call.object_parted(emitter, pair.open)) return true;
    }

    return list.spread_commented(emitter, pair);
}

fn annotation_declared(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    const name = emit.back_of(emitter, colon) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const word = emit.back_of(emitter, name) orelse return false;
    const text = emitter.tokens[word].text(emitter.source);
    if (walk.eql(text, "const")) return true;
    if (walk.eql(text, "let")) return true;
    return walk.eql(text, "var");
}

fn annotation_colon(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = equals;
    var angles: u32 = 0;

    for (0..annotation_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);

        if (all_greater(text)) {
            angles += @intCast(text.len);
        } else if (walk.eql(text, "<")) {
            angles -|= 1;
        } else if (angles == 0) {
            const stopped = token.is_punctuation(.semicolon) or token.is_punctuation(.comma) or
                token.kind == .block_start or token.kind == .block_end;

            if (token.is_punctuation(.colon)) return held;
            if (stopped) return null;
        } else {}

        scan = held;
    }

    return null;
}

fn annotation_arguments_complex(
    emitter: *const Emitter,
    bounds: struct { equals: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.equals);
    assert(bounds.equals < emitter.count);

    var held: AnnotationScan = .{
        .argument = .fresh,
        .arguments = 1,
        .brackets = 0,
        .complex = false,
        .depth = 1,
        .start = emit.ahead_of(emitter, bounds.open),
    };

    var scan = bounds.open;

    for (0..annotation_scan_max) |_| {
        const at = emit.ahead_of(emitter, scan) orelse return false;
        if (at >= bounds.equals) return false;

        const token = emitter.tokens[at];
        const opened = walk.is_open(token.kind) or token.kind == .block_start;
        const closed = walk.is_close(token.kind) or token.kind == .block_end;
        const level = held.depth == 1 and held.brackets == 0;
        const level_named = level and held.argument == .named;

        if (level_named) {
            const text = token.text(emitter.source);
            const separated = token.is_punctuation(.comma) or all_greater(text);

            if (!separated) held.argument = .mixed;
        }

        if (opened) {
            held.brackets += 1;
        } else if (closed) {
            held.brackets -|= 1;
        } else if (held.brackets == 0) {
            if (annotation_arguments_step(
                emitter,
                &held,
                .{ .at = at, .equals = bounds.equals },
            )) |complex| return complex;
        } else {}

        scan = at;
    }

    return false;
}

fn annotation_arguments_step(
    emitter: *const Emitter,
    held: *AnnotationScan,
    bounds: struct { at: u32, equals: u32 },
) ?bool {
    assert(bounds.at < bounds.equals);
    assert(held.brackets == 0);

    const token = emitter.tokens[bounds.at];
    const text = token.text(emitter.source);

    if (walk.eql(text, "<")) {
        const started = held.depth == 1 and held.start != null;

        if (started) {
            if (annotation_named(
                emitter,
                .{ .angle = bounds.at, .start = held.start.? },
            )) held.argument = .opening;
        }

        held.depth += 1;
    } else if (all_greater(text)) {
        const shut: u32 = @intCast(text.len);

        if (shut >= held.depth) {
            const after = emit.ahead_of(emitter, bounds.at);
            const named = held.argument == .named or held.argument == .opening;
            const ended = after != null and after.? == bounds.equals;
            return held.arguments >= 2 and (held.complex or named) and ended;
        }

        held.depth -= shut;

        if (held.depth == 1) {
            if (held.argument == .opening) held.argument = .named;
        }
    } else if (held.depth == 1) {
        if (token.is_punctuation(.comma)) {
            held.complex = held.complex or held.argument == .named;
            held.arguments += 1;
            held.argument = .fresh;
            held.start = emit.ahead_of(emitter, bounds.at);
        }

        if (walk.eql(text, "extends")) held.complex = true;
    } else {}

    return null;
}

fn annotation_named(emitter: *const Emitter, bounds: struct { angle: u32, start: u32 }) bool {
    assert(bounds.start <= bounds.angle);
    assert(bounds.angle < emitter.count);

    if (emitter.tokens[bounds.start].kind != .identifier) return false;

    for (bounds.start..bounds.angle) |index| {
        const held: u32 = @intCast(index);
        const kind = emitter.tokens[held].kind;
        const named = kind == .identifier or kind == .newline or emit.is_dot(emitter, held);
        if (!named) return false;
    }

    return true;
}

fn alias_complex_parameters(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = emit.back_of(emitter, equals) orelse return false;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return false;

    const open = join.angle_head(emitter, close) orelse return false;

    assert(open < close);

    var commas: u32 = 0;
    var complex = false;
    var depth: u32 = 0;

    for (open + 1..close) |index| {
        const token = emitter.tokens[index];
        const text = token.text(emitter.source);
        const angled = walk.eql(text, "<");
        const opened = bind.bracket_opens(emitter, @intCast(index)) or angled;
        const closed = walk.is_close(token.kind) or token.kind == .block_end;
        const shut: u32 = if (closed) 1 else if (all_greater(text)) @intCast(text.len) else 0;

        if (opened) {
            depth += 1;
        } else if (shut > 0) {
            depth -|= shut;
        } else if (depth == 0) {
            const extended = walk.eql(text, "extends") or walk.eql(text, "=");

            if (token.is_punctuation(.comma)) commas += 1;
            if (extended) complex = true;
        } else {}
    }

    return commas > 0 and complex;
}

fn alias_arrow_value(emitter: *const Emitter, equals: u32) ?core.Bounds {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return null;
    if (!aliased(emitter, equals)) return null;

    const arrow = alias_arrow(emitter, equals) orelse return null;
    const result = emitter.brackets.code_after(arrow) orelse return null;
    const end = call.valued_semicolon(emitter, result) orelse return null;
    const bounds: ArrowBounds = .{ .arrow = arrow, .end = end, .equals = equals };
    const closed = alias_arrow_closed(emitter, bounds) orelse return null;

    return .{ .from = closed, .to = end };
}

const ArrowBounds = struct { arrow: u32, end: u32, equals: u32 };

fn alias_arrow_closed(emitter: *const Emitter, bounds: ArrowBounds) ?u32 {
    assert(bounds.equals < bounds.arrow);
    assert(bounds.arrow < bounds.end);

    const result = emitter.brackets.code_after(bounds.arrow) orelse return null;
    const closed = emit.back_of(emitter, result) orelse return null;

    assert(closed >= bounds.arrow);

    if (tern.ternary_tested_by(emitter, result)) |question| {
        const fits =
            alias_test_fits(emitter, .{ .equals = bounds.equals, .question = question });

        const opened = tern.ternary_headline(emitter, .{ .head = result, .question = question });
        const breaks = if (opened) |held| walk.is_open(emitter.tokens[held].kind) else false;
        const settled = fits or breaks;

        return if (settled) closed else bounds.end;
    }

    if (walk.eql(emitter.tokens[result].text(emitter.source), "|")) return closed;
    if (span.union_bars(emitter, result, false) == null) return null;
    return closed;
}

fn alias_arrowed(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emitter.brackets.code_after(equals) orelse return false;

    for (0..alias_paren_max) |_| {
        if (!line.word_is(emitter, scan, &.{ "abstract", "new" })) break;

        scan = emitter.brackets.code_after(scan) orelse return false;
    }

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "<")) {
        const shut = join.angle_close(emitter, scan) orelse return false;

        scan = emitter.brackets.code_after(shut) orelse return false;
    }

    if (!emitter.tokens[scan].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, scan) orelse return false;
    const after = emitter.brackets.code_after(close) orelse return false;

    return walk.eql(emitter.tokens[after].text(emitter.source), "=>");
}

fn alias_arrow(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var arrow: ?u32 = null;
    var scan = equals;

    for (0..alias_paren_max) |_| {
        scan = emitter.brackets.code_after(scan) orelse return null;

        const modified = line.word_is(emitter, scan, &.{ "abstract", "new" });
        if (modified) continue;

        if (walk.eql(emitter.tokens[scan].text(emitter.source), "<")) {
            const shut = join.angle_close(emitter, scan) orelse return null;

            scan = emitter.brackets.code_after(shut) orelse return null;
        }

        if (!emitter.tokens[scan].is_punctuation(.paren_open)) return arrow;

        const close = join.closing_of(emitter, scan) orelse return null;
        const after = emitter.brackets.code_after(close) orelse return null;
        if (!walk.eql(emitter.tokens[after].text(emitter.source), "=>")) return arrow;
        if (emitter.brackets.code_after(scan) != close) return null;

        arrow = after;
        scan = after;
    }

    return arrow;
}

fn alias_broken_value(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!aliased(emitter, position)) return null;
    if (alias_arrowed(emitter, position)) return null;
    return alias_conditional(emitter, position) orelse alias_commented_union(emitter, position);
}

pub fn literal_headed(emitter: *const Emitter, bounds: struct { dot: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.dot < emitter.count);

    const head = emit.ahead_of(emitter, bounds.position) orelse return null;
    const token = emitter.tokens[head];
    const literal = token.kind == .block_start or token.is_punctuation(.bracket_open);
    if (!literal) return null;

    const close = join.closing_of(emitter, head) orelse return null;
    const after = emit.ahead_of(emitter, close) orelse return null;

    assert(after > close);

    if (after != bounds.dot) return null;
    return head;
}

pub fn valued_flat(emitter: *const Emitter, bounds: struct { colon: u32, end: u32 }) bool {
    assert(bounds.colon < emitter.count);
    assert(bounds.end < emitter.count);

    const head = emit.ahead_of(emitter, bounds.colon) orelse return false;
    const stop = emit.back_of(emitter, bounds.end) orelse return false;
    const question = valued_question(emitter, .{ .head = head, .stop = stop }) orelse return false;

    assert(question <= stop);

    return !tern.ternary_binary(emitter, .{ .head = head, .question = question });
}

pub fn chain_tailed(emitter: *const Emitter, position: u32, form: core.Wrap) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (form != .bodied) return false;
    if (emitter.arrow_chain.end == std.math.maxInt(u32)) return false;
    return emitter.arrow_chain.tail == position;
}

fn assign_inlined(emitter: *const Emitter, open: u32, previous: ?u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.binary_parts) return false;
    if (previous) |held| assert(held < emitter.count);

    const kind = emitter.tokens[open].kind;
    const braced = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!braced) return false;

    const operator = previous orelse return false;
    return call.logical_operator(emitter, operator);
}

fn assign_classed(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const word = emit.ahead_of(emitter, equals) orelse return null;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "new")) return null;

    var scan = emit.ahead_of(emitter, word) orelse return null;

    if (emitter.tokens[scan].is_punctuation(.paren_open)) {
        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "class")) return null;

    assert(scan < emitter.count);

    var depth: u32 = 0;

    while (scan < emitter.count) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (kind == .block_start) {
            if (depth == 0) return scan;
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else {}
    }

    return null;
}

fn value_newed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    var scan = value_angled(emitter, open) orelse open;

    for (0..core.define_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        if (walk.eql(text, "new")) return true;

        if (value_newed_chained(emitter, token, held)) |next| {
            scan = next;

            continue;
        }

        const worded = token.kind == .identifier;

        if (!worded) {
            const pathed = walk.eql(text, ".") or walk.eql(text, "?.");
            if (!pathed) return false;
        }

        scan = held;
    }

    return false;
}

fn value_newed_chained(emitter: *const Emitter, token: Token, held: u32) ?u32 {
    assert(held < emitter.count);

    if (!token.is_punctuation(.paren_close)) return null;

    const inner = emitter.brackets.open_of(held) orelse return null;
    if (!list.calling(emitter, inner)) return null;
    return value_angled(emitter, inner) orelse inner;
}

fn value_angled(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = emit.back_of(emitter, open) orelse return null;
    const text = emitter.tokens[close].text(emitter.source);
    if (!all_greater(text)) return null;

    const outer = emitter.brackets.angles_at(open);
    var held = close;

    for (0..core.define_scan_max) |_| {
        const before = emit.back_of(emitter, held) orelse return null;

        held = blk: {
            if (walk.is_close(emitter.tokens[before].kind)) {
                break :blk emitter.brackets.open_of(before) orelse return null;
            }

            break :blk before;
        };

        if (emitter.brackets.angles_at(held) == outer) {
            if (walk.eql(emitter.tokens[held].text(emitter.source), "<")) return held;
        }
    }

    return null;
}

fn all_greater(text: []const u8) bool {
    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    return true;
}

fn value_dotted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emit.is_dot(emitter, position)) return false;

    const held = emit.back_of(emitter, position) orelse return false;
    const kind = emitter.tokens[held].kind;
    if (kind.eql(.{ .punctuation = .bracket_close })) return true;
    return !walk.is_close(kind);
}

fn chain_filled(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const last = emit.back_of(emitter, dot) orelse return false;
    const seat, const level = chain_filled_seat(emitter, dot);
    const from = chain_filled_from(emitter, .{ .dot = dot, .level = level, .start = seat });
    const width = span.printed_columns(emitter, .{ .from = from, .to = last });

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn chain_filled_from(
    emitter: *const Emitter,
    bounds: struct { dot: u32, level: u32, start: u32 },
) u32 {
    assert(bounds.dot < emitter.count);
    assert(bounds.start <= bounds.dot);

    const head = link.chain_start(emitter, bounds.dot) orelse return bounds.start;
    const led = link.chain_led(emitter, head);
    const equals = emit.back_of(emitter, led) orelse return bounds.start;

    return destructure.pattern_parted(
        emitter,
        .{ .equals = equals, .level = bounds.level, .start = bounds.start },
    ) orelse bounds.start;
}

fn chain_filled_seat(emitter: *const Emitter, dot: u32) struct { u32, u32 } {
    assert(dot < emitter.count);
    assert(emitter.line_first <= dot);

    const start = jsx.hole_line(emitter);
    const outer = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);

    if (start > emitter.line_first) return .{ start, outer };

    const from, const level = lead.spread(emitter, dot) orelse return .{ start, outer };
    return .{ from, level + lead.spread_levels(emitter) + lead.chain_levels(emitter) };
}

fn parameter_brace(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (!list.parameter_hugs(emitter, .{ .close = close, .open = open })) return null;
    if (arrow_typed_ahead(emitter, close) == null) return null;

    assert(open < close);

    var at = open + 1;

    while (at < close) : (at += 1) {
        const kind = emitter.tokens[at].kind;

        if (kind == .block_start) {
            assert(at <= emitter.count);

            return at;
        }

        if (kind.eql(.{ .punctuation = .bracket_open })) {
            assert(at <= emitter.count);

            return at;
        }
    }

    return null;
}

pub fn assigned_filled(emitter: *const Emitter, bounds: struct { close: u32, equals: u32 }) bool {
    assert(bounds.equals < emitter.count);
    assert(bounds.close <= emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (bounds.close >= emitter.count) return false;
    return assign_filled(emitter, .{ .bracket = bounds.close, .equals = bounds.equals });
}

fn assign_filled(emitter: *const Emitter, bounds: struct { bracket: u32, equals: u32 }) bool {
    assert(bounds.equals < emitter.count);
    assert(bounds.bracket < emitter.count);

    const open = assign_classed(emitter, bounds.equals) orelse bounds.bracket;
    const reach = parameter_brace(emitter, open) orelse open;
    const after = emit.ahead_of(emitter, bounds.equals);
    const headed = if (after) |held| held > open else true;
    if (headed) return false;

    const classed_new =
        assign_filled_parenthesized(emitter, .{ .equals = bounds.equals, .open = open });

    const held = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);

    const level = @max(held, link.led_level(emitter));
    const start = jsx.hole_line(emitter);

    const from = destructure.pattern_parted(
        emitter,
        .{ .equals = bounds.equals, .level = level, .start = start },
    ) orelse start;

    const width = span.printed_columns(emitter, .{ .from = from, .to = reach }) +
        @as(u32, @intFromBool(classed_new));

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn assign_filled_parenthesized(
    emitter: *const Emitter,
    bounds: struct { equals: u32, open: u32 },
) bool {
    assert(bounds.equals < emitter.count);
    assert(bounds.open < emitter.count);

    const classed = assign_classed(emitter, bounds.equals) orelse return false;
    if (classed != bounds.open) return false;

    const word = emit.ahead_of(emitter, bounds.equals) orelse return false;
    const held = emit.ahead_of(emitter, word) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "class");
}

fn assign_functioned(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.assign_lines) return null;

    const last = assign_chained(emitter, position) orelse position;
    const head = emit.ahead_of(emitter, last) orelse return null;
    const async_word = walk.eql(emitter.tokens[head].text(emitter.source), "async");
    const word = if (async_word) emit.ahead_of(emitter, head) orelse return null else head;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "function")) return null;

    var named = emit.ahead_of(emitter, word) orelse return null;

    if (walk.eql(emitter.tokens[named].text(emitter.source), "*")) {
        named = emit.ahead_of(emitter, named) orelse return null;
    }

    var open = if (emitter.tokens[named].kind == .identifier)
        emit.ahead_of(emitter, named) orelse return null
    else
        named;

    if (walk.eql(emitter.tokens[open].text(emitter.source), "<")) {
        const ends = join.angle_close(emitter, open) orelse return null;

        open = emit.ahead_of(emitter, ends) orelse return null;
    }

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const brace_at = join.signature_brace(emitter, open) orelse return null;
    if (emitter.tokens[brace_at].kind != .block_start) return null;
    return assign_functioned_tail(emitter, .{ .brace_at = brace_at, .open = open, .word = word });
}

fn assign_functioned_tail(
    emitter: *const Emitter,
    bounds: struct { brace_at: u32, open: u32, word: u32 },
) ?struct { u32, u32 } {
    assert(bounds.word < emitter.count);
    assert(bounds.open < emitter.count);
    assert(bounds.brace_at < emitter.count);

    const shut = join.closing_of(emitter, bounds.brace_at) orelse return null;
    const stop = emit.ahead_of(emitter, shut) orelse return null;
    const membered = emit.is_dot(emitter, stop);

    const level = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);

    const broken = @max(level, link.led_level(emitter)) * emitter.options.indent_width +
        span.printed_columns(
            emitter,
            .{ .from = emitter.line_first, .to = bounds.open },
        ) > emitter.options.line_width;

    const dedent = if (broken) shut else bounds.word;

    if (!membered) {
        const parened = emitter.policy.chain_simples and grouping_close(emitter, stop);
        const ended = parened or emitter.tokens[stop].is_punctuation(.semicolon);
        if (!ended) return null;
    }

    return .{ bounds.word, dedent };
}

fn assign_angled(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return null;
    if (!join.angle_generic(emitter, open)) return null;

    const ends = join.angle_close(emitter, open) orelse return null;
    const head = emit.ahead_of(emitter, open) orelse return null;
    if (head >= ends) return null;
    if (join.angle_hugged(emitter, .{ .close = ends, .head = head })) return null;
    return ends;
}

fn assign_angle_commented(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const ends = assign_angled(emitter, open) orelse return false;
    return unite.angle_comments(emitter, .{ .close = ends, .open = open });
}

fn assign_cast_type(emitter: *const Emitter, brace_at: u32, closed: bool) ?u32 {
    assert(brace_at < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!closed) return null;

    const cast = blk: {
        const word = emit.back_of(emitter, brace_at) orelse break :blk false;
        const text = emitter.tokens[word].text(emitter.source);

        break :blk walk.eql(text, "as") or walk.eql(text, "satisfies");
    };

    if (!cast) return null;
    if (emitter.tokens[brace_at].kind != .block_start) return null;
    return join.closing_of(emitter, brace_at);
}

fn assign_chained(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var held: ?u32 = null;
    var scan = emit.ahead_of(emitter, position) orelse return null;

    for (0..assign_chain_max) |_| {
        const token = emitter.tokens[scan];

        const assign = token.is_punctuation(.assign) and
            walk.eql(token.text(emitter.source), "=");

        if (assign) {
            held = scan;
            scan = emit.ahead_of(emitter, scan) orelse return null;

            continue;
        }

        if (token.kind != .identifier) {
            if (!emit.is_dot(emitter, scan)) break;
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return held;
}

fn assign_arrow(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.assign_lines) return null;
    if (emitter.typed) return null;
    if (tern.typed_frame(emitter)) return null;
    if (aliased(emitter, position)) return null;

    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < emitter.count) {
        const spanned = tmpl.template_body(emitter, scan) orelse span.jsx_body(emitter, scan);

        if (spanned) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opening = walk.is_open(kind) or kind == .block_start;
        const shut = walk.is_close(kind) or kind == .block_end;

        if (opening) {
            depth += 1;

            scan += 1;

            continue;
        }

        if (shut) {
            if (depth == 0) return assign_arrow_closed(
                emitter,
                .{ .position = position, .scan = scan },
            );

            depth -= 1;

            scan += 1;

            continue;
        }

        if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.semicolon)) {
                const arrow = valued_arrow(emitter, .{ .end = scan, .position = position }) orelse
                    return null;
                return .{ arrow, scan };
            }
        }

        scan += 1;
    }

    return null;
}

fn assign_arrow_closed(
    emitter: *const Emitter,
    bounds: struct { position: u32, scan: u32 },
) ?struct { u32, u32 } {
    assert(bounds.position < emitter.count);
    assert(bounds.scan < emitter.count);

    if (!grouping_close(emitter, bounds.scan)) return null;

    const arrow = valued_arrow(emitter, .{ .end = bounds.scan, .position = bounds.position }) orelse
        return null;
    return .{ arrow, bounds.scan };
}

pub fn grouping_close(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const held = line.frame(emitter);
    if (held.close != close) return false;
    if (!held.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (list.calling(emitter, held.open)) return false;
    return !split.headed(emitter, held.open);
}

pub fn aliased(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.typed) return true;
    if (emitter.depth == 0) return false;
    if (line.frame(emitter).kind != .block_start) return false;
    return emit.typing(emitter, span.union_head(emitter, position));
}

pub fn required_value(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const head = emit.ahead_of(emitter, position) orelse return false;
    if (!walk.eql(emitter.tokens[head].text(emitter.source), "require")) return false;

    const open = emit.ahead_of(emitter, head) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    return required_whole(emitter, open);
}

fn required_whole(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return false;
    const next = emit.ahead_of(emitter, close) orelse return true;
    const token = emitter.tokens[next];
    if (token.kind == .block_end) return true;
    if (token.is_punctuation(.semicolon)) return true;
    if (token.is_punctuation(.comma)) return true;
    if (walk.is_close(token.kind)) return true;
    if (!body.parts_at(emitter, .{ .position = next, .previous = close })) return false;

    const worded = token.kind == .identifier or token.kind == .keyword;
    if (!worded) return false;
    return !word_listed(&required_whole_refused, token.text(emitter.source));
}

fn ternary_assigned(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const start = emit.ahead_of(emitter, position) orelse return null;
    if (!tern.ternary_owns(emitter, start)) return null;
    return tern.assign_ternaried(emitter, position);
}

fn member_fluid_head(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emit.ahead_of(emitter, equals) orelse return false;
    if (walk.eql(emitter.tokens[head].text(emitter.source), "new")) return true;
    if (member_fluid_head_cast(emitter, head)) return true;
    if (link.member_call_chain(emitter, head)) return true;
    return inline_valued(emitter, head);
}

fn member_fluid_head_cast(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const stop = link.chain_stop(emitter, head) orelse return false;
    return link.member_cast(emitter, .{ .head = head, .stop = stop }) != null;
}

pub fn member_fluid_tail(
    emitter: *const Emitter,
    bounds: struct { head: u32, tail: u32 },
) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.tail < emitter.count);

    if (!emitter.policy.chain_simples) return null;

    for (bounds.head..@max(bounds.head, bounds.tail)) |index| {
        const scan: u32 = @intCast(index);

        if (!emit.is_dot(emitter, scan)) continue;
        if (link.member_grouped(emitter, scan)) return emit.back_of(emitter, scan);
    }

    return null;
}

fn inline_valued(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const end = call.valued_semicolon(emitter, head) orelse return false;
    const stop = emit.back_of(emitter, end) orelse return false;
    if (stop <= head) return false;
    if (!valued_binary(emitter, .{ .head = head, .stop = stop })) return false;
    if (call.binary_floor(
        emitter,
        .{ .close = stop, .head = head },
    ) > logical_level_max) return false;
    return span.binary_inlined(emitter, stop);
}

fn assign_paren_whole(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const frame = line.frame(emitter);
    if (!assign_paren_whole_frame(emitter, &frame)) return false;

    if (emit.ahead_of(emitter, frame.close)) |held| {
        if (line.word_is(emitter, held, &.{"=>"})) return false;
    }

    const head = emit.ahead_of(emitter, position) orelse return false;

    if (!assign_paren_whole_led(emitter, &frame, position)) return false;
    return assign_paren_whole_valued(emitter, &frame, head);
}

fn assign_paren_whole_frame(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(frame.close < emitter.count);

    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (wide.defined(emitter, frame.open)) return false;
    if (split.headed(emitter, frame.open)) return false;
    return !list.calling(emitter, frame.open);
}

fn assign_paren_whole_led(emitter: *const Emitter, frame: *const core.Frame, position: u32) bool {
    assert(frame.open < emitter.count);
    assert(position < emitter.count);

    const last = emit.back_of(emitter, position);
    const expected =
        if (last) |held| assign_left_head(emitter, .{ .last = held, .open = frame.open }) else null;

    return emit.ahead_of(emitter, frame.open) == expected;
}

fn assign_paren_whole_valued(emitter: *const Emitter, frame: *const core.Frame, head: u32) bool {
    assert(head < emitter.count);
    assert(frame.close < emitter.count);

    const end = valued_element(emitter, head) orelse return false;
    if (end == frame.close) return true;
    return emit.ahead_of(emitter, end) == frame.close;
}

fn assign_poorly(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;

    const head = emit.ahead_of(emitter, position) orelse return null;
    const end = valued_element(emitter, head) orelse return null;

    if (!assign_poorly_operand(emitter, &frame)) {
        if (!assign_poorly_wrapped(
            emitter,
            &frame,
            .{ .end = end, .position = position },
        )) return null;
    }

    if (!chain_poorly(emitter, .{ .end = end, .head = head })) return null;
    return end;
}

fn assign_poorly_operand(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(frame.close < emitter.count);

    if (emit.back_of(emitter, frame.open)) |held| {
        if (span.wrapping_operator(emitter, held)) return true;
    }

    if (emit.ahead_of(emitter, frame.close)) |held| {
        return span.wrapping_operator(emitter, held);
    }

    return false;
}

fn assign_poorly_wrapped(
    emitter: *const Emitter,
    frame: *const core.Frame,
    bounds: struct { end: u32, position: u32 },
) bool {
    assert(frame.open < emitter.count);
    assert(bounds.position < emitter.count);
    assert(bounds.end <= emitter.count);

    const last = emit.back_of(emitter, bounds.position);
    const expected =
        if (last) |held| assign_left_head(emitter, .{ .last = held, .open = frame.open }) else null;
    if (emit.ahead_of(emitter, frame.open) != expected) return false;

    if (bounds.end != frame.close) {
        if (emit.ahead_of(emitter, bounds.end) != frame.close) return false;
    }

    if (wide.defined(emitter, frame.open)) return false;
    if (split.headed(emitter, frame.open)) return false;
    return !list.calling(emitter, frame.open);
}

fn assign_left_head(emitter: *const Emitter, bounds: struct { last: u32, open: u32 }) ?u32 {
    assert(bounds.open < bounds.last);
    assert(bounds.last < emitter.count);

    var scan = bounds.last;

    for (0..assign_chain_max) |_| {
        const token = emitter.tokens[scan];

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(scan) orelse return null;
        } else {
            if (!assign_left_head_word(emitter, token, scan)) return null;
        }

        const before = emit.back_of(emitter, scan) orelse return null;
        if (before == bounds.open) return scan;

        scan = before;
    }

    return null;
}

fn assign_left_head_word(emitter: *const Emitter, token: Token, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (token.kind == .identifier) return true;
    if (walk.eql(token.text(emitter.source), "this")) return true;
    return emit.is_dot(emitter, scan);
}

fn chain_poorly(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head < bounds.end);
    assert(bounds.end < emitter.count);

    return chain_poorly_at(emitter, .{ .end = bounds.end, .head = bounds.head }) != null;
}

fn chain_poorly_at(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) ?u32 {
    assert(bounds.head < bounds.end);
    assert(bounds.end < emitter.count);

    if (emitter.tokens[bounds.head].kind != .identifier) {
        const text = emitter.tokens[bounds.head].text(emitter.source);
        if (!walk.eql(text, "this")) return null;
    }

    const threshold = @divTrunc(emitter.options.line_width, 4);
    var chained = false;
    var scan = bounds.head;

    for (0..emitter.count) |_| {
        if (scan >= bounds.end) break;

        const step = chain_poorly_step(
            emitter,
            .{ .end = bounds.end, .scan = scan, .threshold = threshold },
        ) orelse return null;

        if (step.chained) chained = true;

        scan = step.scan;
    }

    if (!chained) return null;
    if (span.chain_valued(emitter, bounds.head) != null) return null;
    return bounds.end;
}

fn chain_poorly_step(
    emitter: *const Emitter,
    bounds: struct { end: u32, scan: u32, threshold: u32 },
) ?ChainPoorlyStep {
    assert(bounds.scan < bounds.end);
    assert(bounds.end < emitter.count);
    assert(bounds.threshold < std.math.maxInt(u32));

    const token = emitter.tokens[bounds.scan];
    const kind = token.kind;
    if (kind == .comment) return .{ .scan = bounds.scan + 1, .chained = false };

    if (kind.eql(.{ .punctuation = .paren_open })) {
        return chain_poorly_parenthesized(
            emitter,
            .{ .end = bounds.end, .scan = bounds.scan, .threshold = bounds.threshold },
        );
    }

    if (kind.eql(.{ .punctuation = .bracket_open })) {
        const close = join.closing_of(emitter, bounds.scan) orelse return null;
        if (close >= bounds.end) return null;
        return .{ .scan = close + 1, .chained = true };
    }

    const text = token.text(emitter.source);

    if (emit.is_dot(emitter, bounds.scan)) return .{ .scan = bounds.scan + 1, .chained = true };
    if (walk.eql(text, "!")) return .{ .scan = bounds.scan + 1, .chained = false };

    if (walk.eql(text, "<")) {
        return chain_poorly_angled(emitter, .{ .end = bounds.end, .scan = bounds.scan });
    }

    if (kind != .identifier) {
        if (kind != .keyword) return null;
    }

    return .{ .scan = bounds.scan + 1, .chained = false };
}

fn chain_poorly_parenthesized(
    emitter: *const Emitter,
    bounds: struct { end: u32, scan: u32, threshold: u32 },
) ?ChainPoorlyStep {
    assert(bounds.scan < bounds.end);
    assert(bounds.end < emitter.count);
    assert(bounds.threshold < std.math.maxInt(u32));

    const close = join.closing_of(emitter, bounds.scan) orelse return null;
    if (close >= bounds.end) return null;

    const first = emit.ahead_of(emitter, bounds.scan) orelse return null;

    if (first != close) {
        if (chain_poorly_wide(
            emitter,
            .{ .close = close, .first = first, .scan = bounds.scan, .threshold = bounds.threshold },
        )) return null;
    }

    return .{ .scan = close + 1, .chained = true };
}

fn chain_poorly_wide(
    emitter: *const Emitter,
    bounds: struct { close: u32, first: u32, scan: u32, threshold: u32 },
) bool {
    assert(bounds.scan < bounds.close);
    assert(bounds.first <= bounds.close);

    if (wide.element_count(
        emitter,
        .{ .close = bounds.close, .open = bounds.scan },
    ) > 1) return true;
    return span.printed_columns(
        emitter,
        .{ .from = bounds.first, .to = bounds.close - 1 },
    ) > bounds.threshold;
}

fn chain_poorly_angled(
    emitter: *const Emitter,
    bounds: struct { end: u32, scan: u32 },
) ?ChainPoorlyStep {
    assert(bounds.scan < bounds.end);
    assert(bounds.end < emitter.count);

    const close = join.angle_close(emitter, bounds.scan) orelse return null;
    if (close >= bounds.end) return null;
    if (!type_arguments_simple(emitter, .{ .close = close, .open = bounds.scan })) return null;
    return .{ .scan = close + 1, .chained = false };
}

fn type_arguments_simple(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const after = emit.ahead_of(emitter, pair.close) orelse return false;
    const called = emitter.tokens[after].is_punctuation(.paren_open);
    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (head >= pair.close) return false;
    if (!called) return false;
    if (emitter.tokens[head].kind == .block_start) return false;

    var depth: u32 = 0;

    for (head..pair.close) |index| {
        const token = emitter.tokens[index];
        const spelled_text = token.text(emitter.source);
        const opening = bind.bracket_opens(emitter, @intCast(index)) or walk.eql(spelled_text, "<");
        const closing = walk.is_close(token.kind) or walk.eql(spelled_text, ">");

        if (opening) {
            depth += 1;
        } else if (closing) {
            depth -|= 1;
        } else if (depth == 0) {
            const separated = walk.eql(spelled_text, "|") or
                walk.eql(spelled_text, "&") or token.is_punctuation(.comma);

            if (separated) return false;
        } else {}
    }

    assert(depth <= pair.close - head);

    return true;
}

fn cast_valued(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(kind) or kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            if (line.group_word(emitter, scan)) {
                if (cast_union(emitter, scan)) return true;
            }
        } else {}
    }

    return false;
}

fn cast_union(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(position);
    var depth: u32 = 0;
    var scan = position;

    for (0..core.define_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return false;

        const token = emitter.tokens[scan];
        const opened = bind.bracket_opens(emitter, scan);
        const closed = walk.is_close(token.kind) or token.kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            const separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);

            if (emitter.brackets.angles_at(scan) > angles) continue;
            if (walk.eql(token.text(emitter.source), "|")) return true;
            if (separated) return false;
        } else {}
    }

    return false;
}

fn assign_patterned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = emit.back_of(emitter, position) orelse return false;
    if (emitter.tokens[close].kind != .block_end) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    return bind.pattern_complex(emitter, .{ .close = close, .open = open }, true);
}

fn assign_bound(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const found = assign_bound_at(emitter, position) orelse return null;
    if (!bind.lone_value(emitter, .{ .end = found, .position = position })) return found;
    if (!emitter.policy.chain_simples) return null;
    return if (span.assign_narrow(emitter, position)) null else found;
}

fn assign_bound_at(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const frame = line.frame(emitter);
    if (assign_paren_whole(emitter, position)) return frame.close;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;
    if (wide.defined(emitter, frame.open)) return null;
    if (split.headed(emitter, frame.open)) {
        if (!list.claused_header(emitter, .{ .close = frame.close, .position = frame.open })) {
            return null;
        }

        const head = emit.ahead_of(emitter, position) orelse return null;
        const end = clause_element_in(emitter, .{ .close = frame.close, .head = head }) orelse
            return null;
        if (end <= head) return null;
        return end;
    }
    if (assign_bound_parameters(emitter, frame.close)) return null;
    if (assign_bound_operand(emitter, &frame)) return null;

    const head = emit.ahead_of(emitter, position) orelse return null;
    const end = valued_element(emitter, head) orelse return null;
    if (end <= head) return null;
    if (assign_bound_bracketed(emitter, .{ .end = end, .head = head })) return null;
    return end;
}

fn assign_bound_parameters(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, close) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (walk.eql(text, "{")) return true;
    if (walk.eql(text, ":")) return true;
    return walk.eql(text, "=>");
}

fn assign_bound_operand(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(frame.close < emitter.count);

    if (emit.back_of(emitter, frame.open)) |held| {
        if (span.wrapping_operator(emitter, held)) return true;
    }

    const held = emit.ahead_of(emitter, frame.close) orelse return false;
    return span.wrapping_operator(emitter, held);
}

fn assign_bound_bracketed(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head < bounds.end);
    assert(bounds.end < emitter.count);

    for (bounds.head..bounds.end) |index| {
        const scan: u32 = @intCast(index);
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const angled = walk.eql(text, "<");
        const shut = walk.eql(text, ">");
        const angle = angled or shut;

        if (angled) {
            if (assign_bound_hugged(emitter, scan)) continue;
        }

        if (angle) {
            if (!shut) return true;
            if (!assign_bound_shut(emitter, scan)) return true;

            continue;
        }

        const opened = walk.is_open(token.kind) or token.kind == .block_start;
        if (!opened) continue;
        if (join.closing_of(emitter, scan) != emit.ahead_of(emitter, scan)) return true;
    }

    return false;
}

fn assign_bound_hugged(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!join.angle_generic(emitter, open)) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    const held = emit.ahead_of(emitter, open) orelse return false;
    if (held >= close) return false;
    return join.angle_hugged(emitter, .{ .close = close, .head = held });
}

fn assign_bound_shut(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = join.angle_head(emitter, close) orelse return false;
    const held = emit.ahead_of(emitter, open) orelse return false;
    if (held >= close) return false;
    return join.angle_hugged(emitter, .{ .close = close, .head = held });
}

fn cast_parenthesized(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const held = emit.ahead_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "<")) return false;

    const close = join.angle_close(emitter, held) orelse return false;
    return wrap.cast_wrapped(emitter, close) != null;
}

fn valued_element(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    return valued_element_in(emitter, .{ .close = line.frame(emitter).close, .head = head });
}

fn clause_element_in(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.close <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.close) {
        if (call.spanned_body(emitter, scan)) |held| {
            scan = held + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return scan;
            if (token.is_punctuation(.semicolon)) return scan;
        } else {}

        scan += 1;
    }

    if (bounds.close > bounds.head) return bounds.close;
    return null;
}

pub fn valued_binary(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const base = emitter.brackets.angles_at(extent.head);
    var depth: u32 = 0;
    var found = false;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (valued_spanned(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const level = depth == 0 and emitter.brackets.angles_at(scan) <= base;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (level) {
            if (valued_binary_refused(emitter, scan)) return false;

            if (span.wrapping_operator(emitter, scan)) found = true;
        } else {}

        scan += 1;
    }

    return found;
}

fn valued_binary_refused(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[scan].text(emitter.source);

    if (walk.eql(text, "?")) {
        if (!tern.optional(emitter, scan)) return true;
    }

    if (walk.eql(text, "=>")) return true;
    if (walk.eql(text, ",")) return true;
    return walk.eql(text, "=");
}

pub fn parameter_defaulted(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frame.close <= frame.open) return false;
    if (split.headed(emitter, frame.open)) return false;

    const stop = if (emitter.depth > 1) emitter.nest[emitter.depth - 2].open else 0;
    return parameters_followed(emitter, &frame, stop);
}

fn parameters_followed(emitter: *const Emitter, frame: *const core.Frame, stop: u32) bool {
    assert(frame.open < frame.close);
    assert(frame.close < emitter.count);
    assert(stop <= frame.open);

    const after = line.coding(emitter, frame.close) orelse return false;
    const token = emitter.tokens[after];
    if (walk.eql(token.text(emitter.source), "=>")) return true;
    if (token.kind == .block_start) return true;
    if (!token.is_punctuation(.colon)) return false;
    return !tern.ternary_within(emitter, .{ .colon = after, .stop = stop });
}

fn opened_statement(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;

    for (0..position) |offset| {
        const scan = position - 1 - @as(u32, @intCast(offset));
        const token = emitter.tokens[scan];

        if (depth == 0) {
            if (opened_statement_ended(emitter, scan)) return true;
        }

        if (walk.is_close(token.kind)) {
            depth += 1;

            continue;
        }

        const opening = walk.is_open(token.kind) or walk.substituting(emitter.source, token);

        if (opening) {
            if (depth == 0) return true;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (emitter.brackets.angles_at(scan) > 0) continue;
        if (token.is_punctuation(.comma)) return false;
        if (token.kind == .block_end) return true;
        if (token.kind == .comment) return true;
        if (token.is_punctuation(.semicolon)) return true;
    }

    return true;
}

fn opened_statement_ended(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[scan].kind != .block_end) return false;

    const held = emit.ahead_of(emitter, scan) orelse return false;
    return line.word_is(emitter, held, &statement_words);
}

fn opened_above(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    for (emitter.nest[0..emitter.depth]) |frame| {
        if (body.parts_at(emitter, .{ .position = position, .previous = frame.open })) continue;
        if (body.parting(emitter, .{ .from = frame.open, .to = position })) continue;
        return false;
    }

    return true;
}

pub fn tail_called(emitter: *const Emitter, bounds: struct { close: u32, value_at: u32 }) bool {
    assert(bounds.value_at < emitter.count);
    assert(bounds.close < emitter.count);

    const tail = emit.back_of(emitter, bounds.close) orelse return false;
    if (!emitter.tokens[tail].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(tail) orelse return false;

    assert(open < tail);

    if (!list.calling(emitter, open)) return false;
    return chain_poorly_at(emitter, .{ .end = bounds.close, .head = bounds.value_at }) == null;
}

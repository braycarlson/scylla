const std = @import("std");
const assert = std.debug.assert;
const Break = @import("text.zig").Break;
const Builder = @import("text.zig").Builder;
const Classes = @import("classes.zig").Classes;
const Config = @import("shape.zig").Config;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Item = @import("list.zig").Item;
const LineClasses = @import("classes.zig").LineClasses;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const body_parsed = @import("snippet.zig").body_parsed;
const comments_resized = @import("classes.zig").comments_resized;
const ends_in_line_comment = @import("classes.zig").ends_in_line_comment;
const fits = @import("classes.zig").fits;
const gaps_fill = @import("list.zig").gaps_fill;
const has_comment = @import("classes.zig").has_comment;
const indents_next = @import("classes.zig").indents_next;
const is_blank = @import("text.zig").is_blank;
const is_single_line = @import("text.zig").is_single_line;
const newline_count = @import("text.zig").newline_count;
const outdented = @import("text.zig").outdented;
const prefix_of = @import("text.zig").prefix_of;
const trim = @import("text.zig").trim;
const trim_end = @import("text.zig").trim_end;
const visibility = @import("header.zig").visibility;
const visibility_last = @import("header.zig").visibility_last;
const whitespace_at = @import("text.zig").whitespace_at;

const Body = struct {
    before: Break,
    config: Config,
    lines: Lines,
    text: []const u8,
};

const Definition = struct {
    close: u32,
    end: u32,
    name: u32,
    node: u32,
    open: u32,
    rules: bool,

    fn of(unit: *const Unit, node: u32) Definition {
        assert(node < unit.nodes.len);

        const held = unit.child_of(node, .macro).?;
        const last = unit.last(held);
        const after = unit.next(last);
        const ends = unit.raw[last] != .brace_close and unit.kind_at(after) == .semicolon;
        const name = unit.child_of(held, .ident).?;

        assert(unit.kind(node).is_node());

        return .{
            .close = last,
            .end = unit.end_of(if (ends) after else last),
            .name = name,
            .node = node,
            .open = unit.next(unit.last(name)),
            .rules = unit.raw[unit.first(held)] != .macro_keyword,
        };
    }

    fn is_plain(definition: *const Definition, unit: *const Unit) bool {
        assert(definition.open < definition.close);

        return !definition.rules and unit.raw[definition.open] == .paren_open;
    }

    fn rules_of(definition: *const Definition, unit: *const Unit) Rules {
        const plain = definition.is_plain(unit);

        assert(definition.open < definition.close);

        return .{
            .close = if (plain) definition.close + 1 else definition.close,
            .plain = plain,
            .position = if (plain) definition.open else unit.next(definition.open),
            .unit = unit,
        };
    }
};

const Gap = struct {
    after: u32,
    before: u32,
};

const Rule = struct {
    close: u32,
    end: u32,
    first: u32,
    last: u32,
    open: u32,

    fn body(rule: *const Rule, unit: *const Unit) []const u8 {
        assert(rule.open < rule.close);

        return trim(unit.slice(.{
            .end = unit.offset_of(rule.close),
            .start = unit.end_of(rule.open),
        }));
    }
};

const Rules = struct {
    close: u32,
    failed: bool = false,
    plain: bool,
    position: u32,
    unit: *const Unit,

    fn close_of(rules: *const Rules, open: u32) ?u32 {
        const unit = rules.unit;
        var depth: u32 = 0;

        assert(open <= rules.close);

        return for (open..rules.close) |at| {
            switch (unit.raw[at]) {
                .brace_open, .bracket_open, .paren_open => depth += 1,
                .brace_close, .bracket_close, .paren_close => {
                    if (depth <= 1) break @intCast(at);

                    depth -= 1;
                },
                else => {},
            }
        } else null;
    }

    fn next(rules: *Rules) ?Rule {
        if (rules.failed) return null;
        if (rules.position >= rules.close) return null;

        assert(rules.position < rules.unit.raw.len);

        const rule = rules.rule_at() orelse {
            rules.failed = true;

            return null;
        };

        rules.position = rules.unit.next(rule.end);

        return rule;
    }

    fn opens(rules: *const Rules, position: u32) bool {
        if (position >= rules.close) return false;

        assert(position < rules.unit.raw.len);

        return switch (rules.unit.raw[position]) {
            .brace_open, .bracket_open, .paren_open => true,
            else => false,
        };
    }

    fn rule_at(rules: *const Rules) ?Rule {
        const unit = rules.unit;
        const first = rules.position;
        if (!rules.opens(first)) return null;

        const last = rules.close_of(first) orelse return null;
        const arrow = unit.next(last);
        const arrowed = arrow < rules.close and unit.raw[arrow] == .fat_arrow;
        const complete = arrowed or rules.plain;
        if (!complete) return null;

        const open = if (rules.plain) arrow else unit.next(arrow);
        if (!rules.opens(open)) return null;

        const close = rules.close_of(open) orelse return null;
        const after = unit.next(close);
        const ends = after < rules.close and unit.raw[after] == .semicolon;

        assert(first < open);

        return .{
            .close = close,
            .end = if (ends) after else close,
            .first = first,
            .last = last,
            .open = open,
        };
    }
};

const Replacing = struct {
    context: *const Context,
    dollared: bool,
    name: Builder,
    out: Builder,
    parted: bool,

    fn comment_push(replacing: *Replacing, byte: u8) Failure!void {
        assert(replacing.dollared or replacing.name.length == 0);
        assert(replacing.dollared or !replacing.parted);

        replacing.parted = replacing.parted or replacing.name.length > 0;

        try replacing.out.push_byte(byte);
    }

    fn done(replacing: *Replacing) Failure![]const u8 {
        const started = replacing.name.length > 0;

        assert(replacing.dollared or !started);

        if (started) try replacing.name_push();
        if (replacing.dollared) return error.Unfit;

        return replacing.out.done();
    }

    fn literal_push(replacing: *Replacing, byte: u8) Failure!void {
        assert(replacing.dollared or replacing.name.length == 0);
        assert(replacing.dollared or !replacing.parted);

        if (replacing.dollared) return error.Unfit;

        try replacing.out.push_byte(byte);
    }

    fn name_push(replacing: *Replacing) Failure!void {
        const name = replacing.name.done();

        assert(name.len > 0);
        assert(replacing.dollared);

        try replacing.out.push_byte('z');
        try replacing.out.push(name);

        replacing.dollared = false;

        const context = replacing.context;

        replacing.name = context.builder();
        replacing.parted = false;

        const names: Names = .{ .items = context.items_from(0) };
        const at = std.sort.lowerBound(Item, names.items, name, Names.order);
        const known = at < names.items.len and std.mem.eql(u8, names.items[at].text.?, name);
        if (known) return;

        const item: Item = .{ .text = name };

        try context.items_push(item);

        const items = context.items_from(@intCast(at));

        @memmove(items[1..], items[0 .. items.len - 1]);
        items[0] = item;
    }

    fn push(replacing: *Replacing, byte: u8) Failure!void {
        const started = replacing.name.length > 0;
        const alphanumeric = std.ascii.isAlphanumeric(byte) or byte >= 0x80;
        const continues = alphanumeric or (byte == '_' and !started);

        assert(replacing.dollared or !started);

        if (byte == '$') {
            if (started) return error.Unfit;
            if (replacing.dollared) try replacing.out.push_byte(byte);

            replacing.dollared = true;
        } else if (!replacing.dollared) {
            try replacing.out.push_byte(byte);
        } else if (continues) {
            if (replacing.parted) return error.Unfit;

            try replacing.name.push_byte(byte);
        } else {
            try replacing.push_after(byte);
        }
    }

    fn push_after(replacing: *Replacing, byte: u8) Failure!void {
        assert(replacing.dollared);

        if (replacing.name.length > 0) {
            try replacing.name_push();
            try replacing.out.push_byte(byte);
        } else if (std.ascii.isWhitespace(byte)) {
            assert(replacing.name.length == 0);
        } else {
            return error.Unfit;
        }
    }
};

const Names = struct {
    items: []const Item,

    fn at(names: *const Names, text: []const u8) ?[]const u8 {
        assert(text.len > 0);

        var wanted = text[1..];

        return for (0..text.len) |_| {
            const above = std.sort.upperBound(Item, names.items, wanted, order);
            if (above == 0) break null;

            const name = names.items[above - 1].text.?;
            const shared = std.mem.findDiff(u8, name, wanted) orelse name.len;
            if (shared == name.len) break name;

            assert(shared < wanted.len);

            wanted = wanted[0..shared];
        } else null;
    }

    fn is_clashing(names: *const Names, text: []const u8) bool {
        assert(text.len <= std.math.maxInt(u32));

        var at_byte: u32 = 0;

        return for (0..text.len + 1) |_| {
            const found = std.mem.findScalarPos(u8, text, at_byte, 'z') orelse break false;
            if (names.at(text[found..]) != null) break true;

            at_byte = @intCast(found + 1);
        } else false;
    }

    fn order(name: []const u8, item: Item) std.math.Order {
        assert(item.text != null);

        return std.mem.order(u8, name, item.text.?);
    }

    fn restored(
        names: *const Names,
        context: *const Context,
        text: []const u8,
    ) error{Exhausted}![]const u8 {
        assert(text.len <= std.math.maxInt(u32));

        var out = context.builder();
        var from: usize = 0;
        var search: u32 = 0;

        if (names.items.len == 0) return text;

        for (0..text.len + 1) |_| {
            const found = std.mem.findScalarPos(u8, text, search, 'z') orelse break;

            search = @intCast(found + 1);

            const name = names.at(text[found..]) orelse continue;

            try out.push_all(&.{ text[from..found], "$", name });
            from = found + 1 + name.len;
            search = @intCast(from);
        }

        assert(from <= text.len);

        try out.push(text[from..]);

        return out.done();
    }
};

const Lines = struct {
    at: usize,
    items: []const Item,
    number: u32,

    fn of(context: *const Context, index: u32) Failure!Lines {
        assert(index < context.engine.units.count());

        const engine = context.engine;
        const mark = context.items_mark();
        const unit = &engine.units.const_slice()[index];
        var last = unit.refusal;

        for (0..engine.refusals.count()) |_| {
            const refusal = engine.refusals.get(last orelse break);

            try context.items_push(.{ .range = refusal.range, .text = null });
            last = refusal.before;
        }

        const items = context.items_from(mark);

        std.sort.pdq(Item, items, {}, precedes);

        var line: u32 = 1;
        var offset: u32 = 0;

        for (items) |*item| {
            const range = item.range;

            line += newline_count(unit.slice(.{ .end = range.start, .start = offset }));
            offset = range.start;
            item.range = .{ .end = line + newline_count(unit.slice(range)), .start = line };
        }

        return .{ .at = 0, .items = items, .number = 1 };
    }

    fn next(lines: *Lines) bool {
        const number = lines.number;

        assert(lines.at <= lines.items.len);

        lines.number += 1;

        return for (lines.items[lines.at..]) |*item| {
            if (item.range.end >= number) break item.range.start <= number;

            lines.at += 1;
        } else false;
    }

    fn precedes(_: void, left: Item, right: Item) bool {
        assert(left.range.start <= left.range.end);
        assert(right.range.start <= right.range.end);

        return left.range.start < right.range.start;
    }
};

const main_prefix = "fn main() {";

fn attempt_rewrite(
    context: *const Context,
    options: struct { node: u32, value: u32 },
    text: []const u8,
    config: *const Config,
) Failure!Body {
    assert(options.node < context.unit.nodes.len);
    assert(text.len <= std.math.maxInt(u32));

    if (std.mem.find(u8, text, Break.skipped.text()) != null) return error.Unfit;

    const engine = context.engine;

    const parsed = try body_parsed(
        context,
        .{ .node = options.node, .value = options.value },
        text,
        config,
    );

    const index = parsed.unit orelse return error.Unfit;

    assert(config.valid());

    const result = try engine.ask(&.{
        .flags = .{ .definition = true },
        .node = 0,
        .shape = .legacy(config.width_max, .empty),
        .task = .file,
        .unit = index,
        .value = 0,
    });

    const unit = &engine.units.const_slice()[index];

    if (unit.failed) return error.Unfit;

    const lines: Lines = try .of(context, index);
    if (is_trailed(result, &lines)) return error.Unfit;

    const bare = std.mem.cutPrefix(u8, result, Break.bare.text());

    return .{
        .before = if (bare == null) .plain else .bare,
        .config = config.*,
        .lines = lines,
        .text = bare orelse result,
    };
}

fn body_fits(body: *const Body, shape: Shape) bool {
    assert(body.config.valid());
    assert(shape.valid());

    return fits(body.text, &.{
        .width_max = body.config.width_max,
        .shape = shape,
        .tab_spaces = body.config.tab_spaces,
    });
}

fn body_indented(
    context: *const Context,
    body: *const Body,
    indent: Indent,
) error{Exhausted}![]const u8 {
    const config = &body.config;
    const nested = context.unit.definition;
    const text = trim_end(body.text);
    var before = body.before;
    var indents = true;
    var kept = body.lines;
    var lines: LineClasses = .init(text);
    var margin: ?u32 = null;
    var out = context.builder();

    assert(indent.valid());

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;
        const written_before = before == .written;
        const placed = !kept.next() and (before == .plain or written_before);
        const indented = indents and placed and !is_blank(line.text);

        margin = if (written_before)
            margin orelse margin_of(&lines, &line, indents, config)
        else
            null;

        if (indented) try out.push_indent(config, indent);

        before = line.ending;
        indents = indents_next(line.class);

        try out.push(if (indented)
            outdented(line.text, .{ .tab_spaces = config.tab_spaces, .width = margin orelse 0 })
        else
            line.text);

        try out.push(if (nested) before.outer().text() else "\n");
    }

    return out.done();
}

fn body_rewrite(
    context: *const Context,
    options: struct { node: u32, value: u32 },
    text: []const u8,
    config: *const Config,
) Failure!Body {
    assert(options.node < context.unit.nodes.len);
    assert(options.value < std.math.maxInt(u32) / 2);
    assert(text.len <= std.math.maxInt(u32));
    assert(config.valid());

    const result = attempt_rewrite(
        context,
        .{ .node = options.node, .value = options.value * 2 },
        text,
        config,
    );

    const first = result catch |failure| switch (failure) {
        error.Exhausted, error.Pending => |other| return other,
        error.Unfit => {
            const wide = config.resized(config.width_max + config.tab_spaces);
            const wrapped = try enclosed(context, text, &wide);

            const held = try attempt_rewrite(
                context,
                .{ .node = options.node, .value = options.value * 2 + 1 },
                wrapped,
                &wide,
            );

            return unwrapped(context, &held);
        },
    };

    return first;
}

fn empty_rewrite(
    context: *const Context,
    definition: *const Definition,
    header: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const source = unit.slice(.{ .end = definition.end, .start = unit.offset_of(definition.open) });
    if (has_comment(source)) return written(context, .{
        .end = definition.end,
        .start = unit.offset_start(definition.node),
    });

    return context.joined(&.{ header, " {}" });
}

fn enclosed(
    context: *const Context,
    text: []const u8,
    config: *const Config,
) error{Exhausted}![]const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const indent: Indent = .of_width(config, config.tab_spaces);
    var indents = true;
    var lines: LineClasses = .init(text);
    var out = context.builder();

    assert(config.valid());

    try out.push_all(&.{ main_prefix, "\n" });

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;

        if (indents) try out.push_indent(config, indent);

        try out.push(line.text);
        try out.push_byte('\n');
        indents = indents_next(line.class);
    }

    try out.push_byte('}');

    return out.done();
}

fn gap_between(context: *const Context, gap: Gap, indent: Indent) Failure![]const u8 {
    const unit = context.unit;

    assert(gap.before < gap.after);
    assert(gap.after < unit.raw.len);
    assert(indent.valid());

    const source = unit.slice(.{
        .end = unit.offset_of(gap.after),
        .start = unit.end_of(gap.before),
    });

    if (!has_comment(source)) return " ";

    const drifts = unit.definition and !is_single_line(source);
    if (!drifts) return source;

    const comment = try context.copied(trim(source), indent);
    const breaks = ends_in_line_comment(comment);

    return context.joined(&.{ " ", comment, if (breaks) try context.line(indent) else " " });
}

fn header_rewrite(
    context: *const Context,
    definition: *const Definition,
    indent: Indent,
) Failure![]const u8 {
    assert(definition.node < context.unit.nodes.len);
    assert(indent.valid());

    const unit = context.unit;
    const first = unit.first(unit.child_of(definition.node, .macro).?);
    const last = if (definition.rules) unit.next(first) else first;
    const before = visibility_last(unit, definition.node);
    const name = unit.first(definition.name);
    const visible = try visibility(context, definition.node);

    return context.joined(&.{
        std.mem.trimEnd(u8, visible, " "),
        if (before) |held|
            try gap_between(context, .{ .after = first, .before = held }, indent)
        else
            "",
        if (definition.rules) "macro_rules!" else "macro",
        try gap_between(context, .{ .after = name, .before = last }, indent),
        unit.text(definition.name),
    });
}

fn is_comment_cut(context: *const Context, items: []const Item) Failure!bool {
    const unit = context.unit;

    assert(items.len > 0);
    assert(items[items.len - 1].range.end <= unit.source.len);

    for (items[0 .. items.len - 1], items[1..]) |*item, *next| {
        const gap: Range = .{ .end = next.range.start, .start = item.range.end };
        if (!unit.comment_in(gap)) continue;

        const trailing = item.trailing orelse "";
        const text = try context.joined(&.{ trailing, "\n", next.leading orelse "" });
        if (comments_resized(&.{ .after = text, .before = unit.slice(gap) })) return true;
    }

    return false;
}

fn is_trailed(text: []const u8, lines: *const Lines) bool {
    var before: Break = .plain;
    var from: usize = 0;
    var kept = lines.*;

    assert(text.len > 0);

    return for (0..text.len) |_| {
        const end = std.mem.findScalarPos(u8, text, from, '\n') orelse break false;
        const line = text[from..end];
        const ending: Break = .of(line);
        const width = line.len - ending.returns();
        const checked = !kept.next() and (before == .plain or before == .written);
        const trailed = checked and trim_end(line).len < width;
        if (trailed) break true;

        before = ending;
        from = end + 1;
    } else false;
}

fn list_rewrite(
    context: *const Context,
    definition: *const Definition,
    shape: Shape,
    many: bool,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    var pending = false;
    var rules = definition.rules_of(unit);

    for (0..unit.raw.len) |_| {
        const rule = rules.next() orelse break;

        const text = context.ask(.rule, definition.node, shape, .{
            .value = rule.first * 2 + @intFromBool(many),
        }) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        try context.items_push(.{
            .range = .{ .end = unit.end_of(rule.end), .start = unit.offset_of(rule.first) },
            .text = text,
        });
    }

    if (pending) return error.Pending;

    const items = context.items_from(mark);

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = definition.end,
        .separator = ";",
        .source = unit.source,
        .start = @min(unit.end_of(definition.open), items[0].range.start),
        .terminator = "}",
    });

    if (try is_comment_cut(context, items)) {
        context.refused();

        return error.Unfit;
    }

    return context.listed(items, &.{
        .preserves_newline = true,
        .separator = if (definition.rules) ";" else "",
        .shape = shape,
        .tactic = .vertical,
        .trailing = .always,
    });
}

fn margin_of(
    rest: *const LineClasses,
    first: *const LineClasses.Line,
    indented: bool,
    config: *const Config,
) u32 {
    var indents = indented;
    var line = first.*;
    var lines = rest.*;
    var margin = config.margin;

    for (0..lines.classes.text.len + 1) |_| {
        const counts = indents and !is_blank(line.text);
        if (counts) margin = @min(margin, prefix_of(line.text, config.tab_spaces).width);
        if (line.ending != .written) break;

        indents = indents_next(line.class);
        line = lines.next() orelse break;
    }

    assert(margin <= config.margin);

    return margin;
}

fn names_replaced(context: *const Context, text: []const u8) Failure![]const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var classes: Classes = .init(text);

    var replacing: Replacing = .{
        .context = context,
        .dollared = false,
        .name = context.builder(),
        .out = context.builder(),
        .parted = false,
    };

    assert(context.items_mark() == 0);

    for (text) |byte| {
        const class = classes.next().?.class;

        if (class == .normal) {
            try replacing.push(byte);
        } else if (class.is_comment()) {
            try replacing.comment_push(byte);
        } else {
            try replacing.literal_push(byte);
        }
    }

    return replacing.done();
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const config = context.config();
    const definition: Definition = .of(unit, node);
    const range: Range = .{ .end = definition.end, .start = unit.offset_start(node) };
    if (std.mem.endsWith(u8, unit.slice(range), ";")) return written(context, range);

    var rules = definition.rules_of(unit);
    var count: u32 = 0;

    for (0..unit.raw.len) |_| {
        _ = rules.next() orelse break;
        count += 1;
    }

    if (rules.failed) return written(context, range);

    const header = try header_rewrite(context, &definition, shape.indent);
    if (count == 0) return empty_rewrite(context, &definition, header, shape);

    const many = definition.rules or count != 1;
    const nested = shape.block_indent(context.tab()).with_width_max(config);
    const inner = if (many) nested else shape;

    const list = list_rewrite(context, &definition, inner, many) catch |failure| switch (failure) {
        error.Exhausted, error.Pending => |other| return other,
        error.Unfit => return written(context, range),
    };

    if (!many) return context.joined(&.{ header, list });

    return context.joined(&.{
        header,
        " {",
        try context.line(inner.indent),
        list,
        try context.line(shape.indent),
        "}",
    });
}

pub fn rule_rewrite(
    context: *const Context,
    shape: Shape,
    options: struct { node: u32, value: u32 },
) Failure![]const u8 {
    assert(options.node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const config = context.config();
    const definition: Definition = .of(unit, options.node);
    var rules = definition.rules_of(unit);

    rules.position = options.value / 2;

    const rule = rules.next().?;
    if (unit.raw[rule.first] != .paren_open) return error.Unfit;

    const source = rule.body(unit);
    const block = std.mem.startsWith(u8, source, "{");

    _ = try shape.sub_width(if (block) 6 else 5);

    const indent = if (block) shape.indent else shape.indent.deeper(config);
    if (indent.width() >= config.width_max) return error.Unfit;

    const text = try names_replaced(context, source);
    const names: Names = .{ .items = context.items_from(0) };
    if (names.is_clashing(source)) return error.Unfit;

    var narrow = config.resized(config.width_max - indent.width());

    narrow.margin = config.margin + indent.width();

    const body = try body_rewrite(
        context,
        .{ .node = options.node, .value = rule.first },
        text,
        &narrow,
    );

    if (!body_fits(&body, shape)) return error.Unfit;

    const held = try names.restored(context, try body_indented(context, &body, indent));

    const matcher = try context.verbatim(.{
        .end = unit.end_of(rule.last),
        .start = unit.offset_of(rule.first),
    });

    const arrow: []const u8 = if (options.value % 2 == 1) " =>" else "";

    if (block) {
        const inner = trim(held);
        if (ends_in_line_comment(inner)) return error.Unfit;

        return context.joined(&.{ matcher, arrow, " {", inner, "}" });
    }

    if (held.len == 0) return context.joined(&.{ matcher, arrow, " {}" });

    return context.joined(&.{
        matcher,
        arrow,
        " {\n",
        held,
        try context.indented(shape.indent),
        "}",
    });
}

fn unwrapped(context: *const Context, body: *const Body) Failure!Body {
    const config = &body.config;
    const text = body.text;
    const end = std.mem.findScalarLast(u8, text, '}') orelse text.len;
    const joins = std.mem.startsWith(u8, text, main_prefix);
    const from = if (joins) std.mem.findScalar(u8, text[0..end], '\n') else main_prefix.len;
    const head = @min(from orelse end, end);
    const start = @min(head + 1, end);
    const tab = try context.indented(.of_width(config, config.tab_spaces));
    var indented = true;
    var line_break: []const u8 = "";
    var lines: LineClasses = .init(text[start..end]);
    var out = context.builder();

    assert(start <= end);

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;

        try out.push(line_break);
        line_break = line.ending.text();

        if (indented) {
            if (line.text.len > config.width_max) return error.Unfit;

            const moves = line.text.len > tab.len and std.mem.startsWith(u8, line.text, tab);

            try out.push(if (moves) line.text[tab.len..] else line.text);
        } else {
            try out.push(line.text);
        }

        indented = indents_next(line.class);
    }

    var kept = body.lines;

    kept.number += 1;

    return .{
        .before = .of(text[0..head]),
        .config = config.*,
        .lines = kept,
        .text = out.done(),
    };
}

fn without_trailing(context: *const Context, text: []const u8) error{Exhausted}![]const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var classes: Classes = .init(text);
    var out = context.builder();
    var space: ?usize = null;
    var end: u32 = 0;

    for (0..text.len + 1) |_| {
        const item = classes.next() orelse break;
        if (item.at < end) continue;

        const width = whitespace_at(text, item.at);

        if (text[item.at] == '\n') {
            const from = if (item.class == .string) space orelse item.at else item.at;

            try out.push(text[from .. item.at + 1]);
            space = null;
        } else if (width > 0) {
            space = space orelse item.at;
            end = @intCast(item.at + width);
        } else {
            try out.push(text[space orelse item.at .. item.at + 1]);
            space = null;
        }
    }

    return out.done();
}

fn written(context: *const Context, range: Range) error{Exhausted}![]const u8 {
    assert(range.start < range.end);
    assert(range.end <= context.unit.source.len);

    const text = try without_trailing(context, context.unit.slice(range));

    return context.lines_kept(text, .written);
}

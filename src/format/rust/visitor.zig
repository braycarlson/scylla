const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Attributes = @import("unit.zig").Attributes;
const Break = @import("text.zig").Break;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Kind = @import("unit.zig").Kind;
const Last = @import("missing.zig").Last;
const Missing = @import("missing.zig").Missing;
const Position = @import("macro.zig").Position;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Slices = @import("classes.zig").Slices;
const Statement = @import("block.zig").Statement;
const Statements = @import("block.zig").Statements;
const Stop = @import("engine.zig").Stop;
const Task = @import("engine.zig").Task;
const Unit = @import("unit.zig").Unit;
const abi_text = @import("types.zig").abi_text;
const attributes_rewrite = @import("attribute.zig").rewrite;
const beside_push = @import("missing.zig").beside_push;
const digest_of = @import("digest.zig").digest_of;
const group = @import("group.zig");
const has_comment = @import("classes.zig").has_comment;
const has_skip = @import("attribute.zig").has_skip;
const has_skip_any = @import("attribute.zig").has_skip_any;
const is_blank = @import("text.zig").is_blank;
const is_single_line = @import("text.zig").is_single_line;
const line_last = @import("text.zig").line_last;
const line_last_width = @import("text.zig").line_last_width;
const matches = @import("snippet.zig").matches;
const newline_count = @import("text.zig").newline_count;
const qualifiers_first = @import("header.zig").qualifiers_first;
const rewritten = @import("missing.zig").rewritten;
const starts_with_newline = @import("text.zig").starts_with_newline;
const statement_rewrite = @import("block.zig").statement_rewrite;
const trim = @import("text.zig").trim;
const trim_end = @import("text.zig").trim_end;
const visibility = @import("header.zig").visibility;

const Visitor = struct {
    context: *const Context,
    guarded: bool = false,
    indent: Indent,
    last: u32,
    out: Builder,
    pending: bool = false,
    statement: ?Statement = null,

    fn init(context: *const Context, indent: Indent, last: u32) Visitor {
        assert(indent.valid());
        assert(last <= context.unit.source.len);

        return .{
            .context = context,
            .indent = indent,
            .last = last,
            .out = context.builder(),
        };
    }

    fn asked(visitor: *Visitor, result: *const Failure![]const u8) error{Exhausted}!Attempt {
        const text = result.* catch |failure| switch (failure) {
            error.Exhausted => return error.Exhausted,
            error.Pending => {
                visitor.pending = true;

                return .{ .text = "" };
            },
            error.Unfit => return .{ .text = null },
        };

        return .{ .text = text };
    }

    fn attributes_push(
        visitor: *Visitor,
        attributes: Attributes,
        owner: u32,
    ) Failure!void {
        assert(owner < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;
        var held = attributes;
        const first = held.next() orelse return;
        var last = first;

        for (0..unit.raw.len) |_| last = held.next() orelse break;

        assert(first.first <= last.last);

        const result = attributes_rewrite(context, attributes, owner, visitor.shape());

        try visitor.rewrite_push(
            .{ .end = unit.end_of(last.last), .start = unit.offset_of(first.first) },
            try visitor.asked(&result),
        );
    }

    fn brace_skip(visitor: *Visitor, end: u32) void {
        const unit = visitor.context.unit;

        assert(visitor.last <= end);

        const text = unit.slice(.{ .end = end, .start = visitor.last });
        var slices: Slices = .init(text);
        const slice = slices.next() orelse return;
        const at = std.mem.findScalarLast(u8, slice.text, '\n') orelse return;

        assert(!slice.comment);

        visitor.last += @intCast(at);
    }

    fn break_bare(visitor: *Visitor) error{Exhausted}!void {
        const out = &visitor.out;
        const line = line_last(out.done());

        assert(is_blank(line));

        out.truncate(out.length - @as(u32, @intCast(line.len)));

        if (out.length == 0) {
            try out.push(Break.bare.text());
        } else {
            try out.break_set(.bare);
        }

        try out.push_indent(visitor.context.config(), visitor.indent);
    }

    fn close_push(visitor: *Visitor, end: u32, unindents: bool) Failure!void {
        const context = visitor.context;
        const config = context.config();

        assert(visitor.last <= end);

        const text = context.unit.slice(.{ .end = end, .start = visitor.last });
        const moves = unindents and has_comment(text) and !is_right(text, context.tab());
        var closer: Closer = .{ .end = 0, .ended = false, .extra = false, .text = text };
        var indent = visitor.indent;
        var slices: Slices = .init(text);

        for (0..text.len + 1) |_| {
            const slice = slices.next() orelse break;

            if (slice.comment) {
                if (moves) indent = visitor.indent.shallower(config);

                try closer.comment_push(visitor, slice.text, indent);
            } else if (is_hollow(slice.text)) {
                closer.extra = closer.ended and newline_count(slice.text) > 0;
                continue;
            } else {
                try visitor.out.push_line(config, indent);
                try visitor.out.push(trim(slice.text));
            }

            closer.end = slice.start + slice.text.len;
            closer.ended = std.mem.endsWith(u8, slice.text, "\n");
            closer.extra = false;
        }

        visitor.indent = visitor.indent.shallower(config);
        try visitor.out.push_line(config, visitor.indent);
        try visitor.out.push_byte('}');
        visitor.last = end;
    }

    fn done(visitor: *const Visitor) Failure![]const u8 {
        assert(visitor.last <= visitor.context.unit.source.len);

        if (visitor.pending) return error.Pending;

        return visitor.out.done();
    }

    fn empty_push(visitor: *Visitor, range: Range, includes: bool) Failure!void {
        const unit = visitor.context.unit;

        assert(visitor.last <= range.start);

        const source = unit.slice(.{ .end = range.start, .start = visitor.last });
        const text = trim(source);

        if (text.len == 0) {
            if (includes) try visitor.out.push_byte(';');
        } else if (includes) {
            try visitor.missing_push(range.end, .whole);
        } else {
            const breaks = starts_with_newline(std.mem.trimStart(u8, source, " "));

            if (breaks) try visitor.out.push_byte('\n');

            try visitor.out.push_indent(visitor.context.config(), visitor.indent);
            try visitor.out.push(text);
        }

        visitor.last = range.end;
    }

    fn function_push(visitor: *Visitor, node: u32) Failure!void {
        assert(node < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;
        const inner = unit.child_of(node, .block).?;
        const wide = visitor.shape();
        const header = try visitor.asked(&context.ask(.signature, node, wide, .none));

        const held = try visitor.asked(&context.ask(
            .block,
            inner,
            .{ .indent = wide.indent, .offset = 0, .width = 0 },
            .{ .value = 1 },
        ));

        const start = unit.offset_start(inner);

        assert(start <= unit.offset_end(node));

        if (header.text) |text| {
            try visitor.missing_push(unit.offset_start(node), .indented);
            try visitor.out.push(text);

            if (std.mem.endsWith(u8, text, "{}")) {
                visitor.last = unit.offset_end(node);

                return;
            }
        } else {
            try visitor.missing_push(start, .whole);
        }

        try visitor.out.push(held.text orelse try context.verbatim(unit.range(inner)));
        visitor.last = unit.offset_end(node);
    }

    fn group_push(visitor: *Visitor, options: struct { count: u32, first: u32 }) Failure!void {
        assert(options.first < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;
        var last = options.first;

        assert(options.count > 0);

        for (1..options.count) |_| last = unit.part_after(last).?;

        const result = context.ask(.group, options.first, visitor.shape(), .{
            .value = options.count,
        });

        try visitor.rewrite_push(
            .{ .end = unit.offset_end(last), .start = unit.outer_start(options.first) },
            try visitor.asked(&result),
        );
    }

    fn group_run(visitor: *Visitor, options: struct { count: u32, first: u32 }) Failure!void {
        assert(options.first < visitor.context.unit.nodes.len);
        assert(options.count > 0);

        const unit = visitor.context.unit;
        var held: ?u32 = options.first;
        var left = options.count;

        for (0..options.count) |_| {
            if (left == 0) break;

            const part = held.?;
            const size = group.count_of(unit, .{ .first = part, .limit = left });

            if (size == 0) {
                try visitor.item_push(part);
            } else {
                try visitor.group_push(.{ .count = size, .first = part });
            }

            for (0..@max(size, 1)) |_| {
                held = unit.part_after(held.?);
                left -= 1;
            }
        }
    }

    fn import_push(visitor: *Visitor, node: u32) Failure!void {
        assert(node < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;
        const start = unit.outer_start(node);
        const result = context.ask(.use_tree, node, visitor.shape(), .none);
        const held = try visitor.asked(&result);

        assert(visitor.last <= start);

        const text = held.text orelse {
            try visitor.missing_push(start, .indented);
            try visitor.missing_push(unit.offset_end(node), .whole);

            return;
        };

        if (text.len > 0) {
            try visitor.missing_push(start, .indented);
            try visitor.out.push(text);
        } else {
            const before = trim_end(unit.slice(.{ .end = start, .start = visitor.last }));

            try visitor.missing_push(visitor.last + @as(u32, @intCast(before.len)), .whole);

            if (visitor.out.ends_with("\n")) visitor.out.truncate(visitor.out.length - 1);
        }

        visitor.last = unit.offset_end(node);
    }

    fn item_push(visitor: *Visitor, node: u32) Failure!void {
        assert(node < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;
        const kind = unit.kind(node);

        assert(kind.is_node());

        switch (kind) {
            .foreign_item_fn,
            .foreign_item_macro,
            .foreign_item_static,
            .foreign_item_type,
            => return visitor.whole_push(node),
            else => {},
        }

        if (is_declaration_skipped(unit, node)) return;

        if (has_skip_any(unit, node)) {
            return visitor.skipped_push(.{ .end = item_end(unit, node), .node = node }, true);
        }

        switch (kind) {
            .item_extern_crate => return visitor.whole_push(node),
            .item_use => return visitor.import_push(node),
            else => {},
        }

        const attributes = unit.attributes_of(node);

        try visitor.attributes_push(attributes, node);

        if (is_delegated(unit, node)) return visitor.rewrite_push(unit.range(node), .refused);

        switch (kind) {
            .impl_item_macro, .item_macro, .trait_item_macro => try visitor.macro_item_push(node),
            .impl_item_fn, .item_fn, .trait_item_fn => {
                if (unit.child_of(node, .block) != null) return visitor.function_push(node);

                try visitor.text_push(node, .signature);
            },
            .item_foreign_mod, .item_mod => {
                const held = context.unnested();
                const result = held.ask(.visit, node, visitor.shape(), .none);
                const text = try visitor.asked(&result);

                try visitor.missing_push(unit.offset_start(node), .indented);
                try visitor.out.push(text.text orelse try context.verbatim(unit.range(node)));
                visitor.last = unit.offset_end(node);
            },
            else => try visitor.text_push(node, .item),
        }
    }

    fn items_push(visitor: *Visitor, bounds: struct { node: u32, open: u32 }) Failure!void {
        assert(bounds.node < visitor.context.unit.nodes.len);

        const unit = visitor.context.unit;
        var parts = unit.parts(bounds.node);
        var held = parts.next();

        assert(bounds.node < unit.nodes.len);

        for (0..unit.nodes.len) |_| {
            const part = held orelse break;

            if (unit.first(part) < bounds.open) {
                held = parts.next();
                continue;
            }

            const count = group.count_of(unit, .{
                .first = part,
                .limit = @intCast(unit.nodes.len),
            });

            const last = visitor.last;
            const length = visitor.out.length;

            if (count == 0) {
                try visitor.item_push(part);
            } else {
                try visitor.group_push(.{ .count = count, .first = part });
            }

            if (visitor.guarded) try visitor.restore(.{ .length = length, .start = last });

            for (0..@max(count, 1)) |_| held = parts.next();
        }
    }

    fn macro_item_push(visitor: *Visitor, node: u32) Failure!void {
        assert(node < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;
        const held = unit.child_of(node, .macro).?;
        const end = item_end(unit, node);

        if (is_definition(unit, held)) {
            const bare = context.unnested();
            const result = bare.ask(.definition, node, visitor.shape(), .none);

            try visitor.rewrite_push(
                .{ .end = end, .start = unit.offset_start(node) },
                try visitor.asked(&result),
            );

            return;
        }

        try visitor.macro_push(.{ .end = end, .node = held }, .item);
    }

    fn macro_push(
        visitor: *Visitor,
        bounds: struct { end: u32, node: u32 },
        position: Position,
    ) Failure!void {
        assert(bounds.end <= visitor.context.unit.source.len);

        const context = visitor.context.unnested();
        const unit = context.unit;
        const narrow = visitor.shape().sub_width_most(1);

        assert(unit.kind(bounds.node) == .macro);

        var attempt = try visitor.asked(&context.ask(.macro, bounds.node, narrow, .{
            .value = @backingInt(position),
        }));

        const last = unit.last(bounds.node);
        const braces = unit.raw[last] == .brace_close;
        const ends = position == .item and !braces;

        if (attempt.text) |text| {
            const unended = ends and !std.mem.endsWith(u8, text, ";");
            const turned = braces and std.mem.endsWith(u8, text, "]");
            const unclosed = turned and !is_closed(unit, last, position);
            if (unended) attempt.text = try context.joined(&.{ text, ";" });
            if (unclosed) attempt = .refused;
        }

        try visitor.rewrite_push(
            .{
                .end = if (ends) bounds.end else unit.offset_end(bounds.node),
                .start = unit.offset_start(bounds.node),
            },
            attempt,
        );
    }

    fn missing_push(visitor: *Visitor, end: u32, last: Last) Failure!void {
        const unit = visitor.context.unit;

        assert(visitor.last <= end);

        const start = visitor.last;

        visitor.last = end;

        const gap = unit.slice(.{ .end = end, .start = start });
        const leads = start == 0 and unit.origin == null and is_blank(gap);
        const ends = last == .whole and std.mem.eql(u8, trim(gap), ";");
        if (leads) return;
        if (ends) return visitor.out.push_byte(';');

        const held: Missing = .{
            .context = visitor.context,
            .end = end,
            .indent = visitor.indent,
            .last = last,
            .out = &visitor.out,
            .start = start,
        };

        try held.push();
    }

    fn restore(visitor: *Visitor, bounds: struct { length: u32, start: u32 }) Stop!void {
        assert(visitor.guarded);
        assert(bounds.length <= visitor.out.length);
        assert(bounds.start <= visitor.last);

        if (visitor.pending) return;

        const context = visitor.context;
        const unit = context.unit;
        const first = unit.position_at(bounds.start);
        const end = unit.position_at(visitor.last);
        const digest = digest_of(unit.source, unit.tokens[first..end], unit.raw[first..end]);
        const text = visitor.out.done()[bounds.length..];
        if (try matches(context.engine, text, digest)) return;

        visitor.out.truncate(bounds.length);
        try visitor.out.push(unit.slice(.{ .end = visitor.last, .start = bounds.start }));
    }

    fn rewrite_push(visitor: *Visitor, range: Range, attempt: Attempt) Failure!void {
        assert(range.start <= range.end);
        assert(attempt.text == null or attempt.text.?.len <= std.math.maxInt(u32));

        const context = visitor.context;

        const text = if (attempt.text) |held|
            try context.spared(held, range)
        else
            try context.verbatim(range);

        try visitor.missing_push(range.start, .indented);
        try visitor.out.push(text);
        visitor.last = range.end;
    }

    fn shape(visitor: *const Visitor) Shape {
        const held: Shape = .indented(visitor.indent, visitor.context.config());

        assert(held.valid());

        return held;
    }

    fn skipped_push(
        visitor: *Visitor,
        bounds: struct { end: u32, node: u32 },
        whole: bool,
    ) Failure!void {
        assert(bounds.node < visitor.context.unit.nodes.len);

        const context = visitor.context;
        const unit = context.unit;

        const start = if (is_member(unit.kind(bounds.node)))
            unit.offset_start(bounds.node)
        else
            unit.outer_start(bounds.node);

        assert(start <= bounds.end);

        const beside = is_single_line(
            unit.slice(.{ .end = unit.offset_start(bounds.node), .start = start }),
        );

        const counted = context.flags.definition;
        const bare = counted and (whole or beside);
        const text = trim(unit.slice(.{ .end = bounds.end, .start = start }));

        try visitor.missing_push(start, .indented);

        if (bare) try visitor.break_bare();

        try visitor.out.push(try context.lines_kept(text, if (counted) .skipped else .written));
        visitor.last = bounds.end;
    }

    fn statement_push(
        visitor: *Visitor,
        statement: *const Statement,
        options: struct { includes: bool, last: bool },
    ) Failure!void {
        const context = visitor.context;
        const unit = context.unit;
        const range = statement.range(unit);

        switch (statement.kind) {
            .empty => return visitor.empty_push(range, options.includes),
            .item => {
                if (is_declaration_skipped(unit, statement.node)) {
                    return visitor.skipped_push(
                        .{ .end = range.end, .node = statement.node },
                        true,
                    );
                }

                try visitor.item_push(statement.node);
                visitor.last = @max(visitor.last, range.end);
            },
            .expression, .local, .semicolon => {
                if (has_skip_any(unit, statement.node)) {
                    return visitor.skipped_push(
                        .{ .end = range.end, .node = statement.node },
                        false,
                    );
                }

                const bare = context.unnested();
                const result = statement_rewrite(&bare, statement, options.last, visitor.shape());

                try visitor.rewrite_push(range, try visitor.asked(&result));
            },
            .macro => {
                const node = statement.node;

                if (has_skip(unit, unit.attributes_of(node))) {
                    try visitor.skipped_push(.{ .end = range.end, .node = node }, false);
                } else {
                    const held = unit.child_of(node, .macro).?;

                    try visitor.attributes_push(unit.attributes_of(node), node);

                    try visitor.macro_push(
                        .{ .end = unit.offset_end(held), .node = held },
                        .statement,
                    );
                }

                try visitor.missing_push(range.end, .whole);
            },
        }
    }

    fn statements_push(visitor: *Visitor, node: u32) Failure!void {
        assert(visitor.context.unit.kind(node) == .block);

        const unit = visitor.context.unit;
        var includes = false;
        var statements: Statements = .init(unit, node);

        for (0..unit.raw.len) |_| {
            const imports = imports_leading(&statements);
            var statement = statements.next() orelse break;

            if (imports > 0) {
                try visitor.group_run(.{ .count = imports, .first = statement.node });

                for (1..imports) |_| statement = statements.next().?;

                includes = false;
            } else {
                var ahead = statements;
                const after = ahead.next();

                try visitor.statement_push(&statement, .{
                    .includes = includes,
                    .last = after == null,
                });

                const empty = if (after) |held| held.kind == .empty else false;

                includes = statement.kind == .item and empty;
            }

            visitor.statement = statement;
        }
    }

    fn text_push(visitor: *Visitor, node: u32, task: Task) Failure!void {
        assert(node < visitor.context.unit.nodes.len);

        const context = visitor.context.unnested();
        const unit = context.unit;
        const result = context.ask(task, node, visitor.shape(), .none);

        assert(task == .item or task == .signature);

        try visitor.rewrite_push(unit.range(node), try visitor.asked(&result));
    }

    fn whole_push(visitor: *Visitor, node: u32) Failure!void {
        assert(node < visitor.context.unit.nodes.len);

        const context = visitor.context.unnested();
        const unit = context.unit;
        const result = context.ask(.item, node, visitor.shape(), .none);
        const start = unit.outer_start(node);

        assert(start <= unit.offset_start(node));

        try visitor.rewrite_push(
            .{ .end = unit.offset_end(node), .start = start },
            try visitor.asked(&result),
        );
    }
};

const Closer = struct {
    end: usize,
    ended: bool,
    extra: bool,
    text: []const u8,

    fn comment_push(
        closer: *const Closer,
        visitor: *Visitor,
        comment: []const u8,
        indent: Indent,
    ) Failure!void {
        assert(comment.len > 0);
        assert(indent.valid());

        const context = visitor.context;
        const start = @intFromPtr(comment.ptr) - @intFromPtr(closer.text.ptr);
        const count = newline_count(closer.text[closer.end..start]);

        if (count == 0) {
            try visitor.out.push_byte(' ');
            try beside_push(context, &visitor.out, comment, indent);

            return;
        }

        const spaced = count >= 2 or closer.extra;
        if (spaced) try visitor.out.push_byte('\n');

        try visitor.out.push_line(context.config(), indent);
        try visitor.out.push(try rewritten(context, comment, indent));
    }
};

pub fn block(
    context: *const Context,
    node: u32,
    indent: Indent,
    options: struct { choice: bool, inner: bool },
) Failure![]const u8 {
    assert(context.unit.kind(node) == .block);
    assert(indent.valid());

    const unit = context.unit;
    const open = unit.first(node);

    assert(unit.raw[open] == .brace_open);

    var visitor: Visitor = .init(context, indent.deeper(context.config()), unit.end_of(open));

    try visitor.out.push_byte('{');

    var statements: Statements = .init(unit, node);
    const first = statements.next();

    if (first) |statement| {
        var attributes = unit.attributes_inner(open + 1);
        const attribute = if (options.inner) attributes.next() else null;
        const position = if (attribute) |held| held.first else statement.first;

        visitor.brace_skip(unit.offset_of(position));
    }

    if (options.inner) try visitor.attributes_push(unit.attributes_inner(open + 1), node);

    try visitor.statements_push(node);

    if (visitor.statement) |statement| {
        if (needs_semicolon(context, &statement)) try visitor.out.push_byte(';');
    }

    try visitor.close_push(unit.offset_end(node) - 1, options.choice and first != null);

    return visitor.done();
}

pub fn body(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();

    switch (unit.kind(node)) {
        .file => return items(context, indent),
        .item_foreign_mod => return foreign(context, node, indent),
        .item_mod => return module(context, node, indent),
        .item_impl, .item_trait => {},
        else => return error.Unfit,
    }

    const open = unit.token_in(node, .brace_open).?;
    var visitor: Visitor = .init(context, indent.deeper(config), unit.end_of(open));

    if (unit.kind(node) == .item_impl) {
        try visitor.attributes_push(unit.attributes_inner(open + 1), node);
    }

    try visitor.items_push(.{ .node = node, .open = open });
    try visitor.missing_push(unit.offset_end(node) - 1, .whole);

    return trim(try visitor.done());
}

pub fn file(context: *const Context) Failure![]const u8 {
    const unit = context.unit;
    const source = unit.source;
    var visitor: Visitor = .init(context, .empty, 0);

    visitor.guarded = context.engine.guarded;

    assert(unit.kind(0) == .file);

    for (0..source.len) |_| {
        const at = std.mem.findScalarPos(u8, source, visitor.last, '\n') orelse break;
        if (!is_blank(source[visitor.last .. at + 1])) break;

        visitor.last = @intCast(at + 1);
    }

    try visitor.attributes_push(unit.attributes_inner(0), 0);
    try visitor.items_push(.{ .node = 0, .open = 0 });
    try visitor.missing_push(@intCast(source.len), .indented);

    const text = try visitor.done();
    const held = std.mem.trimEnd(u8, text, "\n");

    return context.joined(&.{ held, "\n" });
}

fn foreign(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_foreign_mod);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    const abi = unit.child_of(node, .abi).?;
    const open = unit.token_in(node, .brace_open).?;
    const range: Range = .{ .end = unit.offset_end(node) - 1, .start = unit.end_of(open) };
    const safety = unit.token_in(node, .unsafe_keyword) != null;
    const empty = item_first(unit, .{ .node = node, .open = open }) == null;
    const visible = try visibility(context, node);
    var visitor: Visitor = .init(context, indent.deeper(config), range.start);

    const head = try context.joined(&.{
        visible,
        if (safety) "unsafe " else "",
        try abi_text(context, abi),
        "{",
    });

    try visitor.out.push(
        try context.spared(head, .{ .end = range.start, .start = unit.offset_start(node) }),
    );

    if (empty) try visitor.attributes_push(unit.attributes_inner(open + 1), node);

    const filled = !empty or visitor.last > range.start or unit.comment_in(range);

    if (filled) {
        try visitor.items_push(.{ .node = node, .open = open });
        try visitor.missing_push(range.end, .bare);
        try visitor.out.push_indent(config, indent);
    }

    try visitor.out.push_byte('}');

    return visitor.done();
}

fn imports_leading(from: *const Statements) u32 {
    const unit = from.unit;
    var count: u32 = 0;
    var statements = from.*;

    assert(statements.position <= statements.end);

    for (0..unit.raw.len) |_| {
        const statement = statements.next() orelse break;
        if (statement.kind != .item) break;
        if (unit.kind(statement.node) != .item_use) break;

        count += 1;
    }

    assert(count <= unit.nodes.len);

    return count;
}

fn is_closed(unit: *const Unit, last: u32, position: Position) bool {
    assert(unit.raw[last] == .brace_close);

    if (position == .item) return false;

    return switch (unit.raw[unit.next(last)]) {
        .brace_close, .semicolon => true,
        else => false,
    };
}

fn is_declaration_skipped(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    if (unit.kind(node) != .item_mod) return false;
    if (unit.token_in(node, .brace_open) != null) return false;

    return has_skip_any(unit, node);
}

fn is_definition(unit: *const Unit, node: u32) bool {
    assert(unit.kind(node) == .macro);

    const first = unit.first(node);
    if (unit.raw[first] == .macro_keyword) return true;

    const text = unit.token_text(first);
    if (!std.mem.eql(u8, text, "macro_rules")) return false;

    return unit.child_of(node, .ident) != null;
}

fn is_delegated(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    switch (unit.kind(node)) {
        .impl_item_fn, .item_fn, .item_impl, .trait_item_fn => {},
        else => return false,
    }

    const first = qualifiers_first(unit, node);
    const text = unit.token_text(first);
    const defaulted = std.mem.eql(u8, text, "default") or std.mem.eql(u8, text, "final");
    const word = if (defaulted) unit.token_text(unit.next(first)) else text;

    return std.mem.eql(u8, word, "reuse");
}

fn is_hollow(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const held = trim(text);

    return for (held) |byte| {
        if (byte != ';') break false;
    } else true;
}

fn is_member(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .impl_item_const,
        .impl_item_fn,
        .impl_item_macro,
        .impl_item_type,
        .trait_item_const,
        .trait_item_fn,
        .trait_item_macro,
        .trait_item_type,
        => true,
        else => false,
    };
}

fn is_right(text: []const u8, tab_spaces: u32) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(tab_spaces > 0);

    const slash = std.mem.findScalar(u8, text, '/') orelse text.len;

    return line_last_width(text[0..slash], tab_spaces) > line_last_width(text, tab_spaces);
}

pub fn item(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(indent.valid());

    var visitor: Visitor = .init(context, indent, context.unit.outer_start(node));

    try visitor.item_push(node);

    return visitor.done();
}

fn item_end(unit: *const Unit, node: u32) u32 {
    assert(node < unit.nodes.len);

    const last = unit.last(node);
    if (unit.kind(node) != .item_macro) return unit.end_of(last);
    if (unit.raw[last] == .brace_close) return unit.end_of(last);

    const after = unit.next(last);

    return unit.end_of(if (unit.kind_at(after) == .semicolon) after else last);
}

fn item_first(unit: *const Unit, bounds: struct { node: u32, open: u32 }) ?u32 {
    assert(unit.kind(bounds.node) == .item_foreign_mod);

    var parts = unit.parts(bounds.node);

    assert(unit.raw[bounds.open] == .brace_open);

    return for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break null;
        if (unit.first(part) > bounds.open) break part;
    } else null;
}

fn items(context: *const Context, indent: Indent) Failure![]const u8 {
    assert(indent.valid());

    const unit = context.unit;
    var parts = unit.parts(0);
    var visitor: Visitor = .init(context, indent, unit.offset_of(0));

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        try visitor.item_push(part);
    }

    return trim(try visitor.done());
}

fn module(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_mod);
    assert(indent.valid());

    const unit = context.unit;
    const name = unit.child_of(node, .ident).?;
    const safety = unit.token_in(node, .unsafe_keyword) != null;

    const header = try context.joined(&.{
        try visibility(context, node),
        if (safety) "unsafe " else "",
        "mod ",
        unit.text(name),
    });

    const open = unit.token_in(node, .brace_open) orelse {
        return context.spared(try context.joined(&.{ header, ";" }), unit.range(node));
    };

    const range: Range = .{ .end = unit.offset_end(node) - 1, .start = unit.end_of(open) };

    const head = try context.spared(
        try context.joined(&.{ header, " {" }),
        .{ .end = range.start, .start = unit.offset_start(node) },
    );

    if (is_blank(unit.slice(range))) return context.joined(&.{ head, "}" });

    var visitor: Visitor = .init(context, indent.deeper(context.config()), range.start);

    try visitor.out.push(head);
    try visitor.attributes_push(unit.attributes_inner(open + 1), node);
    try visitor.items_push(.{ .node = node, .open = open });
    try visitor.close_push(range.end, false);

    return visitor.done();
}

fn needs_semicolon(context: *const Context, statement: *const Statement) bool {
    if (context.flags.definition) return false;
    if (statement.kind != .expression) return false;

    return switch (context.kind(statement.node)) {
        .expr_break, .expr_continue, .expr_return => true,
        else => false,
    };
}

pub fn wrapped(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(indent.valid());

    const unit = context.unit;
    const statement: Statement = .{
        .first = unit.outer_first(node),
        .kind = .expression,
        .last = unit.last(node),
        .node = node,
    };

    const range = statement.range(unit);
    var visitor: Visitor = .init(context, indent.deeper(context.config()), range.start);

    try visitor.out.push_byte('{');
    try visitor.statement_push(&statement, .{ .includes = false, .last = true });

    if (needs_semicolon(context, &statement)) try visitor.out.push_byte(';');

    try visitor.close_push(range.end, false);

    return visitor.done();
}

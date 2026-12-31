const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Comment = @import("comments.zig").Comment;
const Comments = @import("comments.zig").Comments;
const Kind = @import("../../syntax.zig").go.Kind;
const Lines = @import("../lines.zig").Lines;
const LiteralErrors = @import("../../syntax.zig").go.literal.LiteralErrors;
const Nodes = @import("nodes.zig").Nodes;
const Position = @import("../lines.zig").Position;
const Token = @import("../../syntax.zig").Token;
const block = @import("block.zig");
const build = @import("build.zig");
const doc = @import("doc.zig");
const offset_beyond = @import("../lines.zig").offset_beyond;

pub const Printer = struct {
    body: Buffer,
    comments: Comments,
    go_build: ArrayType(u32),
    is_directive_invalid: bool,
    lines: Lines,
    nodes: Nodes,
    output: Buffer,
    plus_build: ArrayType(u32),
    rendered: Buffer,
    scratch: doc.Scratch,
    state: State,
    texts: Buffer,

    pub const Capacity = struct {
        element_count_max: u32,
        scratch_bytes_max: u32,
    };

    pub fn init(
        printer: *Printer,
        gpa: std.mem.Allocator,
        capacity: Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        printer.body = try .init(gpa, capacity.scratch_bytes_max);
        errdefer printer.body.deinit(gpa);

        printer.comments = try .init(gpa, .{
            .comment_count_max = capacity.element_count_max,
            .text_bytes_max = capacity.scratch_bytes_max,
        });

        errdefer printer.comments.deinit(gpa);

        printer.go_build = try .init(gpa, capacity.element_count_max);
        errdefer printer.go_build.deinit(gpa);

        printer.lines = try .init(gpa, capacity.element_count_max);
        errdefer printer.lines.deinit(gpa);

        printer.output = try .init(gpa, capacity.scratch_bytes_max);
        errdefer printer.output.deinit(gpa);

        printer.plus_build = try .init(gpa, capacity.element_count_max);
        errdefer printer.plus_build.deinit(gpa);

        printer.rendered = try .init(gpa, capacity.scratch_bytes_max);
        errdefer printer.rendered.deinit(gpa);

        printer.scratch = try .init(gpa);
        errdefer printer.scratch.deinit(gpa);

        printer.texts = try .init(gpa, capacity.scratch_bytes_max);
        printer.is_directive_invalid = false;
        printer.state = .fresh;

        assert(printer.output.empty());
        assert(printer.go_build.capacity() == printer.plus_build.capacity());
    }

    pub fn deinit(printer: *Printer, gpa: std.mem.Allocator) void {
        assert(printer.go_build.capacity() == printer.plus_build.capacity());
        assert(printer.body.capacity() == printer.rendered.capacity());

        printer.texts.deinit(gpa);
        printer.scratch.deinit(gpa);
        printer.rendered.deinit(gpa);
        printer.plus_build.deinit(gpa);
        printer.output.deinit(gpa);
        printer.lines.deinit(gpa);
        printer.go_build.deinit(gpa);
        printer.comments.deinit(gpa);
        printer.body.deinit(gpa);
        printer.* = undefined;
    }

    pub fn begin(printer: *Printer, nodes: *const Nodes) error{Overflow}!void {
        assert(nodes.kinds.len == nodes.tokens.len);

        if (nodes.source.len >= offset_beyond) return error.Overflow;

        printer.go_build.clear();
        printer.is_directive_invalid = false;
        printer.nodes = nodes.*;
        printer.output.clear();
        printer.plus_build.clear();
        printer.state = .fresh;
        printer.texts.clear();
        try printer.lines.fill(nodes.source);
        try printer.comments.fill(nodes, &printer.lines);

        assert(printer.output.empty());
    }

    fn append(printer: *Printer, bytes: []const u8) error{Overflow}!void {
        assert(bytes.len < std.math.maxInt(u32));

        const state = &printer.state;

        state.written += @intCast(bytes.len);

        if (state.measure) |*measure| return measure.count_text(bytes);

        try printer.output.push(bytes);
    }

    fn append_space(printer: *Printer, byte: u8, count: u32) error{Overflow}!void {
        assert(count > 0);
        assert(byte <= ' ');

        const state = &printer.state;

        state.written += count;

        if (state.measure) |*measure| return measure.count_space(byte, count);

        for (0..count) |_| try printer.output.push_byte(byte);
    }

    pub fn comment_advance(printer: *Printer) void {
        const comments = &printer.comments;
        const pending = &printer.state.pending;
        const next = printer.comment_at(pending.index);

        assert(pending.index <= comments.groups.count());

        if (next) |index| {
            const items = comments.group(index);
            const line = printer.lines.line_of(items[0].slash);
            var is_broken = false;

            for (items) |*item| {
                is_broken = item.is_broken or printer.lines.line_of(item.slash) != line;

                if (is_broken) break;
            }

            pending.* = .{
                .group = index,
                .index = pending.index + 1,
                .is_broken = is_broken,
                .offset = items[0].slash,
            };
        } else {
            pending.offset = offset_beyond;
        }
    }

    fn comment_at(printer: *const Printer, index: u32) ?u32 {
        assert(index <= printer.comments.groups.count());

        const state = &printer.state;

        if (state.measure == null) {
            const order = printer.comments.order.const_slice();
            if (index >= order.len) return null;
            return order[index];
        }

        if (index > 0) return null;
        return state.comment_own;
    }

    pub fn comment_before(printer: *const Printer, next: Position) bool {
        assert(next.valid());

        const state = &printer.state;
        if (state.pending.offset >= next.offset) return false;
        return !state.is_semicolon_implied or !state.pending.is_broken;
    }

    pub fn comment_set(printer: *Printer, group: ?u32) error{Overflow}!void {
        const held = group orelse return;
        const state = &printer.state;

        assert(held < printer.comments.groups.count());

        if (state.measure == null) return;

        const is_waiting = state.comment_own != null and state.pending.index == 0;

        if (is_waiting) {
            const slash = printer.comments.group(held)[0].slash;

            _ = try printer.flush(printer.lines.position_of(slash), .none);
        }

        state.comment_own = held;
        state.pending.index = 0;

        if (state.pending.offset == offset_beyond) printer.comment_advance();
    }

    pub fn comment_size_before(printer: *Printer, next: Position) u32 {
        assert(next.valid());

        const held = printer.state.pending;
        var size: u32 = 0;

        for (0..printer.comments.groups.count() + 1) |_| {
            if (!printer.comment_before(next)) break;

            for (printer.comments.group(printer.state.pending.group)) |*item| {
                size += @intCast(item.text.len);
            }

            printer.comment_advance();
        }

        printer.state.pending = held;

        assert(size <= printer.nodes.source.len);

        return size;
    }

    fn comments_place(printer: *Printer, target: Target) error{Overflow}!Flushed {
        assert(printer.comment_before(target.position));

        const state = &printer.state;
        var previous: ?*const Comment = null;

        for (0..printer.comments.groups.count() + 1) |_| {
            if (!printer.comment_before(target.position)) break;

            const group = printer.comments.group(state.pending.group);
            const last = &group[group.len - 1];
            var outcome: doc.Outcome = .unchanged;
            const is_documented = printer.is_doc(group, target.position);

            if (is_documented) outcome = try printer.doc_render(group);

            if (outcome == .empty) {
                const start = printer.lines.position_of(group[0].slash);

                try printer.comment_prefix(start, target, previous);

                state.last = target.position;
                state.position = target.position;
                printer.comment_advance();

                return printer.comment_suffix(false);
            }

            if (outcome == .rewritten) {
                try printer.doc_write(group, target, previous);
            } else {
                for (group) |*item| {
                    const start = printer.lines.position_of(item.slash);

                    try printer.comment_prefix(start, target, previous);
                    try printer.comment_write(item.text, start);

                    previous = item;
                }
            }

            previous = last;

            if (is_documented) {
                state.position = printer.lines.position_of(last.end());
                state.last = state.position;
            }

            printer.comment_advance();
        }

        return printer.comments_close(target, previous.?);
    }

    fn comments_close(
        printer: *Printer,
        target: Target,
        last: *const Comment,
    ) error{Overflow}!Flushed {
        assert(last.text.len > 1);

        const state = &printer.state;
        const token = target.token;
        const is_same_line = printer.lines.line_of(last.slash) == target.position.line;
        const is_paren = token == .paren_close and state.token_open != .paren_open;
        const is_bracket = token == .bracket_close and state.token_open != .bracket_open;
        const is_tight = token == .comma or is_paren or is_bracket;
        const is_open = !state.is_blank_kept and last.is_block and is_same_line and !is_tight;
        const is_free = !state.is_linebreak_kept;
        var is_broken = false;

        if (is_open) {
            const is_split = state.holds_linebreak() and is_free and state.level == 0;

            if (is_split) {
                is_broken = true;
            } else {
                try printer.write_byte(' ', 1);
            }
        }

        const is_closed = token == .brace_close and is_free;
        const is_ended = !last.is_block or token == .end or is_closed;

        return printer.comment_suffix(is_broken or is_ended);
    }

    fn comment_prefix(
        printer: *Printer,
        start: Position,
        target: Target,
        previous: ?*const Comment,
    ) error{Overflow}!void {
        assert(start.valid());

        const state = &printer.state;
        if (state.written == 0) return;

        const is_behind_line = if (previous) |held| !held.is_block else false;
        const is_same_line = start.line == state.last.line and !is_behind_line;

        if (is_same_line) {
            const is_first = previous == null;

            return printer.comment_prefix_same(start, target, is_first);
        }

        const is_dropped = try printer.comment_prefix_space(start, target, previous == null);
        var count: u32 = 0;

        if (state.last.valid()) count = start.line -| state.last.line;

        const is_outer = state.indent == 0 and is_dropped;

        if (is_outer) count += 1;

        const is_owed = count == 0 and is_behind_line;

        if (is_owed) count = 1;
        if (count > 0) try printer.write_byte(form_feed, @min(count, newline_count_max));
    }

    fn comment_prefix_same(
        printer: *Printer,
        start: Position,
        target: Target,
        is_first: bool,
    ) error{Overflow}!void {
        assert(start.line == printer.state.last.line);

        var is_separated = false;

        if (is_first) {
            const state = &printer.state;
            var stop: u32 = 0;

            for (state.spaces[0..state.space_count], 0..) |*space, index| {
                switch (space.*) {
                    .blank => space.* = .ignore,
                    .indent => {},
                    .vtab => is_separated = true,
                    .formfeed, .ignore, .newline, .unindent => {
                        stop = @intCast(index);

                        break;
                    },
                }
            }

            try printer.write_spaces(stop);
        }

        if (is_separated) return;

        const byte: u8 = if (start.line == target.position.line) ' ' else '\t';

        try printer.write_byte(byte, 1);
    }

    fn comment_prefix_space(
        printer: *Printer,
        start: Position,
        target: Target,
        is_first: bool,
    ) error{Overflow}!bool {
        assert(start.valid());

        const state = &printer.state;
        const is_aligned = start.column == target.position.column;
        const is_kept = target.token != .brace_close and is_aligned;
        var is_dropped = false;
        var stop: u32 = 0;

        for (state.spaces[0..state.space_count], 0..) |*space, index| {
            switch (space.*) {
                .blank, .vtab => {
                    space.* = .ignore;

                    continue;
                },
                .formfeed, .newline => {
                    space.* = .ignore;
                    is_dropped = is_first;
                },
                .ignore => {},
                .indent => continue,
                .unindent => {
                    const next = index + 1;
                    const is_run = next < state.space_count and state.spaces[next] == .unindent;
                    const is_skipped = is_run or is_kept;

                    if (is_skipped) continue;
                },
            }

            stop = @intCast(index);

            break;
        }

        try printer.write_spaces(stop);

        return is_dropped;
    }

    fn comment_suffix(printer: *Printer, is_broken: bool) error{Overflow}!Flushed {
        const state = &printer.state;
        var flushed: Flushed = .{ .is_formfeed = false, .is_newline = false };
        var is_owed = is_broken;

        assert(state.space_count <= space_count_max);

        for (state.spaces[0..state.space_count]) |*space| {
            switch (space.*) {
                .blank, .vtab => space.* = .ignore,
                .formfeed, .newline => {
                    if (is_owed) {
                        flushed.is_newline = true;
                        is_owed = false;
                    } else {
                        flushed.is_formfeed = flushed.is_formfeed or space.* == .formfeed;
                        space.* = .ignore;
                    }
                },
                .ignore, .indent, .unindent => {},
            }
        }

        try printer.write_spaces(state.space_count);

        if (is_owed) {
            try printer.write_byte('\n', 1);

            flushed.is_newline = true;
        }

        return flushed;
    }

    fn comment_write(
        printer: *Printer,
        text: []const u8,
        start: Position,
    ) error{Overflow}!void {
        assert(text.len > 1);
        assert(start.valid());

        const state = &printer.state;
        const indent = state.indent;
        const is_directive = start.column == 1 and std.mem.startsWith(u8, text, line_directive);

        if (is_directive) state.indent = 0;
        defer state.indent = indent;

        if (text[1] == '/') {
            if (state.measure == null) try printer.comment_note(text);

            return printer.write_text(&.{
                .is_literal = true,
                .position = start,
                .text = doc.trim_end(text),
            });
        }

        const is_shifted = start.column == 1 and state.indent > 0;
        const held = if (is_shifted) try printer.block_shifted(text) else text;
        const shape = block.shape_of(held);
        var position = start;
        var rows = std.mem.splitScalar(u8, held, '\n');

        for (0..held.len + 1) |index| {
            const row = rows.next() orelse break;

            if (index > 0) {
                try printer.write_byte(form_feed, 1);

                position = state.position;
            }

            const is_last = rows.peek() == null;
            const line = shape.line(row, .{ .is_first = index == 0, .is_last = is_last });

            if (line.len > 0) {
                try printer.write_text(&.{
                    .is_literal = true,
                    .position = position,
                    .text = doc.trim_end(line),
                });
            }
        }
    }

    fn block_shifted(printer: *Printer, text: []const u8) error{Overflow}![]const u8 {
        assert(std.mem.startsWith(u8, text, "/*"));

        const texts = &printer.texts;
        var rows = std.mem.splitScalar(u8, text, '\n');

        texts.clear();

        for (0..text.len + 1) |index| {
            const row = rows.next() orelse break;

            if (index > 0) try texts.push("\n   ");
            try texts.push(row);
        }

        return texts.const_slice();
    }

    fn comment_note(printer: *Printer, text: []const u8) error{Overflow}!void {
        assert(std.mem.startsWith(u8, text, "//"));
        assert(printer.state.measure == null);

        const offset = printer.output.count();
        const starts_line = printer.state.column == 1 and printer.state.indent == 0;
        const is_invalid = starts_line and holds_invalid_directive(doc.trim_end(text));

        if (is_invalid) printer.is_directive_invalid = true;
        if (build.constrained(text) != null) return printer.go_build.pushed(offset);
        if (build.plussed(text) != null) return printer.plus_build.pushed(offset);
    }

    fn doc_render(printer: *Printer, group: []const Comment) error{Overflow}!doc.Outcome {
        assert(group.len > 0);

        if (group[0].is_block) {
            if (group.len > 1) return .unchanged;

            return doc.reformat_block(group[0].text, &printer.scratch, .{
                .body = &printer.body,
                .rendered = &printer.rendered,
            });
        }

        return doc.reformat_lines(group, &printer.scratch, .{
            .body = &printer.body,
            .rendered = &printer.rendered,
        });
    }

    fn doc_write(
        printer: *Printer,
        group: []const Comment,
        target: Target,
        previous: ?*const Comment,
    ) error{Overflow}!void {
        assert(group.len > 0);
        assert(!printer.body.empty());

        const start = printer.lines.position_of(group[0].slash);
        const text = printer.body.const_slice();

        if (group[0].is_block) {
            try printer.comment_prefix(start, target, previous);
            return printer.comment_write(text, start);
        }

        var held = previous;
        var rows = std.mem.splitScalar(u8, text, '\n');

        for (0..text.len + 1) |_| {
            const row = rows.next() orelse break;

            try printer.comment_prefix(start, target, held);
            try printer.comment_write(row, start);

            held = &group[0];
        }
    }

    fn is_doc(printer: *Printer, group: []const Comment, next: Position) bool {
        assert(group.len > 0);
        assert(next.valid());

        if (printer.state.token_last == .import) return false;

        const start = printer.lines.position_of(group[0].slash);
        if (start.column != 1) return false;

        const after = group[group.len - 1].end() + 1;
        if (after > printer.nodes.source.len) return false;
        return printer.lines.position_of(after).eql(next);
    }

    pub fn flush(printer: *Printer, next: Position, token: Last) error{Overflow}!Flushed {
        assert(next.valid());
        assert(printer.state.space_count <= space_count_max);

        if (printer.comment_before(next)) {
            return printer.comments_place(.{ .position = next, .token = token });
        }

        try printer.write_spaces(printer.state.space_count);

        return .{ .is_formfeed = false, .is_newline = false };
    }

    pub fn print_identifier(printer: *Printer, text: []const u8) error{Overflow}!void {
        assert(text.len > 0);

        printer.state.open_advance();
        printer.state.token_last = .identifier;

        return printer.write(&.{
            .is_literal = false,
            .is_semicolon_implied = true,
            .text = text,
        });
    }

    pub fn print_linebreak(printer: *Printer, wanted: Linebreak) error{Overflow}!u32 {
        assert(wanted.minimum <= newline_count_max);

        const distance = wanted.line -| printer.state.position.line;
        const count = @max(@min(distance, newline_count_max), wanted.minimum);
        if (count == 0) return 0;

        try printer.print_space(wanted.space);

        const section_count = @intFromBool(wanted.is_section);

        if (wanted.is_section) try printer.print_space(.formfeed);

        for (section_count..count) |_| try printer.print_space(.newline);

        const printed = count + section_count;

        assert(printed <= newline_count_max + 1);

        return printed;
    }

    pub fn print_literal(
        printer: *Printer,
        text: []const u8,
        is_integer: bool,
    ) error{Overflow}!void {
        assert(text.len > 0);

        printer.state.open_advance();
        printer.state.token_last = if (is_integer) .integer else .other;

        return printer.write(&.{
            .is_literal = true,
            .is_semicolon_implied = true,
            .text = text,
        });
    }

    pub fn position_set(printer: *Printer, offset: u32) void {
        assert(offset < offset_beyond);

        printer.state.position = printer.lines.position_of(offset);
    }

    pub fn print_space(printer: *Printer, held: Space) error{Overflow}!void {
        const state = &printer.state;

        assert(state.space_count <= space_count_max);

        state.open_advance();

        if (held == .ignore) return;
        if (state.space_count == space_count_max) try printer.write_spaces(space_count_max);

        state.spaces[state.space_count] = held;
        state.space_count += 1;

        const is_break = held == .formfeed or held == .newline;

        if (is_break) state.is_semicolon_implied = false;

        state.token_last = .none;
    }

    pub fn print_token(printer: *Printer, kind: Kind) error{Overflow}!void {
        assert(kind.is_token());

        const state = &printer.state;
        const text = token_texts.get(kind).?;

        state.open_advance();

        if (state.token_last.joins(text[0])) {
            state.space_count = 1;
            state.spaces[0] = .blank;
        }

        state.token_last = Last.of(kind);

        return printer.write(&.{
            .is_literal = false,
            .is_semicolon_implied = implies_semicolon(kind),
            .text = text,
        });
    }

    pub fn print_token_at(printer: *Printer, index: u32) error{Overflow}!void {
        assert(index < printer.nodes.tokens.len);

        printer.position_set(printer.nodes.tokens[index].offset);

        return printer.print_token(printer.nodes.kinds[index]);
    }

    fn write(printer: *Printer, item: *const Item) error{Overflow}!void {
        assert(item.text.len > 0);

        const state = &printer.state;
        const next = state.position;
        const flushed = try printer.flush(next, state.token_last);
        const is_broken = try printer.write_breaks(next.line, flushed);

        if (state.line_slot) |slot| {
            slot.* = state.line;
            state.line_slot = null;
        }

        try printer.write_text(&.{
            .is_literal = item.is_literal,
            .position = next,
            .text = item.text,
        });

        state.is_semicolon_implied = item.is_semicolon_implied and !is_broken;
    }

    fn write_breaks(printer: *Printer, line: u32, flushed: Flushed) error{Overflow}!bool {
        const state = &printer.state;

        assert(line > 0);

        if (state.is_semicolon_implied) return false;

        var count = @min(line -| state.position.line, newline_count_max);
        const is_covered = flushed.is_newline and count == newline_count_max;

        if (is_covered) count = newline_count_max - 1;
        if (count == 0) return false;

        try printer.write_byte(if (flushed.is_formfeed) form_feed else '\n', count);

        return true;
    }

    fn write_byte(printer: *Printer, byte: u8, count: u32) error{Overflow}!void {
        assert(count > 0);
        assert(byte <= ' ');

        const state = &printer.state;
        var held = byte;

        if (state.is_alignment_ended) {
            switch (byte) {
                '\n', form_feed => {
                    held = form_feed;
                    state.is_alignment_ended = false;
                },
                '\t', vertical_tab => held = ' ',
                else => {},
            }
        }

        if (state.column == 1) try printer.write_indent();
        try printer.append_space(held, count);

        state.position.offset += count;

        const is_break = held == '\n' or held == form_feed;

        if (is_break) {
            state.column = 1;
            state.line += count;
            state.position.column = 1;
            state.position.line += count;

            return;
        }

        state.column += count;
        state.position.column += count;
    }

    fn write_indent(printer: *Printer) error{Overflow}!void {
        const state = &printer.state;

        assert(state.column == 1);

        if (state.indent == 0) return;

        try printer.append_space('\t', state.indent);

        state.column += state.indent;
        state.position.column += state.indent;
        state.position.offset += state.indent;
    }

    fn write_spaces(printer: *Printer, count: u32) error{Overflow}!void {
        const state = &printer.state;

        assert(count <= state.space_count);

        var index: u32 = 0;

        for (0..2 * space_count_max) |_| {
            if (index == count) break;

            const held = state.spaces[index];

            switch (held) {
                .blank => try printer.write_byte(' ', 1),
                .formfeed, .newline => {
                    const next = index + 1;
                    const is_swapped = next < count and state.spaces[next] == .unindent;

                    if (is_swapped) {
                        state.spaces[index] = .unindent;
                        state.spaces[next] = .formfeed;

                        continue;
                    }

                    try printer.write_byte(if (held == .formfeed) form_feed else '\n', 1);
                },
                .ignore => {},
                .indent => state.indent += 1,
                .unindent => state.indent -|= 1,
                .vtab => try printer.write_byte(vertical_tab, 1),
            }

            index += 1;
        }

        assert(index == count);

        const rest = state.space_count - count;

        std.mem.copyForwards(
            Space,
            state.spaces[0..rest],
            state.spaces[count..][0..rest],
        );

        state.space_count = rest;
    }

    fn write_text(printer: *Printer, item: *const Text) error{Overflow}!void {
        assert(item.text.len > 0);

        const state = &printer.state;

        if (state.column == 1) try printer.write_indent();
        if (item.position.valid()) state.position = item.position;
        if (item.is_literal) try printer.append_escape();
        try printer.append(item.text);

        const length: u32 = @intCast(item.text.len);
        var count: u32 = 0;
        var last: u32 = 0;

        for (item.text, 0..) |byte, index| {
            const is_break = byte == '\n' or byte == form_feed;

            if (is_break) {
                count += 1;
                last = @intCast(index);
            }
        }

        state.position.offset += length;

        if (count > 0) {
            state.column = length - last;
            state.is_alignment_ended = true;
            state.line += count;
            state.position.column = length - last;
            state.position.line += count;
        } else {
            state.column += length;
            state.position.column += length;
        }

        if (item.is_literal) try printer.append_escape();

        state.last = state.position;
    }

    fn append_escape(printer: *Printer) error{Overflow}!void {
        const state = &printer.state;

        assert(state.written < std.math.maxInt(u32));

        state.written += 1;

        if (state.measure == null) try printer.output.push_byte(escape);
    }
};

pub const Flushed = struct {
    is_formfeed: bool,
    is_newline: bool,
};

pub const Last = enum {
    ampersand,
    brace_close,
    bracket_close,
    bracket_open,
    comma,
    end,
    identifier,
    import,
    integer,
    less,
    minus,
    none,
    other,
    paren_close,
    paren_open,
    plus,
    slash,

    fn joins(last: Last, next: u8) bool {
        assert(next > ' ');

        return switch (last) {
            .ampersand => next == '&' or next == '^',
            .integer => next == '.',
            .less => next == '-' or next == '<',
            .minus => next == '-',
            .plus => next == '+',
            .slash => next == '*',
            else => false,
        };
    }

    fn of(kind: Kind) Last {
        assert(kind.is_token());

        return switch (kind) {
            .ampersand => .ampersand,
            .brace_close => .brace_close,
            .bracket_close => .bracket_close,
            .bracket_open => .bracket_open,
            .comma => .comma,
            .import_keyword => .import,
            .less => .less,
            .minus => .minus,
            .paren_close => .paren_close,
            .paren_open => .paren_open,
            .plus => .plus,
            .slash => .slash,
            else => .other,
        };
    }
};

pub const Linebreak = struct {
    is_section: bool,
    line: u32,
    minimum: u32,
    space: Space,
};

pub const Measure = struct {
    failure: Failure,
    limit: u32,
    size: u32,
    waiting: u32,

    pub const Failure = enum { broken, exceeded, none };

    fn count_space(measure: *Measure, byte: u8, count: u32) void {
        assert(count > 0);

        const is_break = byte == '\n' or byte == form_feed;

        if (is_break) {
            measure.failure = .broken;
        } else {
            measure.waiting += count;
        }
    }

    fn count_text(measure: *Measure, bytes: []const u8) void {
        assert(bytes.len < std.math.maxInt(u32));

        if (std.mem.findAny(u8, bytes, "\n\x0c") != null) {
            measure.failure = .broken;

            return;
        }

        measure.size += measure.waiting + @as(u32, @intCast(bytes.len));
        measure.waiting = 0;

        const is_over = measure.size > measure.limit and measure.failure == .none;

        if (is_over) measure.failure = .exceeded;
    }
};

const Pending = struct {
    group: u32,
    index: u32,
    is_broken: bool,
    offset: u32,

    const none: Pending = .{ .group = 0, .index = 0, .is_broken = false, .offset = offset_beyond };
};

pub const Space = enum {
    blank,
    formfeed,
    ignore,
    indent,
    newline,
    unindent,
    vtab,
};

pub const State = struct {
    column: u32,
    comment_own: ?u32,
    indent: u32,
    is_alignment_ended: bool,
    is_blank_kept: bool,
    is_linebreak_kept: bool,
    is_semicolon_implied: bool,
    last: Position,
    level: u32,
    line: u32,
    line_slot: ?*u32,
    measure: ?Measure,
    pending: Pending,
    position: Position,
    space_count: u32,
    spaces: [space_count_max]Space,
    token_last: Last,
    token_open: Last,
    written: u32,

    pub const fresh: State = .{
        .column = 1,
        .comment_own = null,
        .indent = 0,
        .is_alignment_ended = false,
        .is_blank_kept = false,
        .is_linebreak_kept = false,
        .is_semicolon_implied = false,
        .last = .none,
        .level = 0,
        .line = 1,
        .line_slot = null,
        .measure = null,
        .pending = .none,
        .position = .start,
        .space_count = 0,
        .spaces = @splat(.ignore),
        .token_last = .none,
        .token_open = .none,
        .written = 0,
    };

    fn holds_linebreak(state: *const State) bool {
        assert(state.space_count <= space_count_max);

        for (state.spaces[0..state.space_count]) |held| {
            const is_break = held == .formfeed or held == .newline;

            if (is_break) return true;
        }

        return false;
    }

    fn open_advance(state: *State) void {
        assert(state.space_count <= space_count_max);

        switch (state.token_last) {
            .bracket_open, .paren_open => state.token_open = state.token_last,
            .none => {},
            else => state.token_open = .none,
        }
    }
};

const Item = struct {
    is_literal: bool,
    is_semicolon_implied: bool,
    text: []const u8,
};

const Target = struct {
    position: Position,
    token: Last,
};

const Text = struct {
    is_literal: bool,
    position: Position,
    text: []const u8,
};

pub const escape: u8 = 0xff;
pub const form_feed: u8 = 0x0c;
const line_directive = "//line ";
const newline_count_max: u32 = 2;
const space_count_max: u32 = 16;
const vertical_tab: u8 = 0x0b;

const token_texts = std.EnumMap(Kind, []const u8).init(.{
    .ampersand = "&",
    .ampersand_ampersand = "&&",
    .ampersand_caret = "&^",
    .ampersand_caret_equal = "&^=",
    .ampersand_equal = "&=",
    .arrow = "<-",
    .bang = "!",
    .bang_equal = "!=",
    .bar = "|",
    .bar_bar = "||",
    .bar_equal = "|=",
    .brace_close = "}",
    .brace_open = "{",
    .bracket_close = "]",
    .bracket_open = "[",
    .break_keyword = "break",
    .caret = "^",
    .caret_equal = "^=",
    .case_keyword = "case",
    .chan_keyword = "chan",
    .colon = ":",
    .colon_equal = ":=",
    .comma = ",",
    .const_keyword = "const",
    .continue_keyword = "continue",
    .default_keyword = "default",
    .defer_keyword = "defer",
    .dot = ".",
    .dot_dot_dot = "...",
    .else_keyword = "else",
    .equal = "=",
    .equal_equal = "==",
    .fallthrough_keyword = "fallthrough",
    .for_keyword = "for",
    .func_keyword = "func",
    .go_keyword = "go",
    .goto_keyword = "goto",
    .greater = ">",
    .greater_equal = ">=",
    .greater_greater = ">>",
    .greater_greater_equal = ">>=",
    .if_keyword = "if",
    .import_keyword = "import",
    .interface_keyword = "interface",
    .less = "<",
    .less_equal = "<=",
    .less_less = "<<",
    .less_less_equal = "<<=",
    .map_keyword = "map",
    .minus = "-",
    .minus_equal = "-=",
    .minus_minus = "--",
    .package_keyword = "package",
    .paren_close = ")",
    .paren_open = "(",
    .percent = "%",
    .percent_equal = "%=",
    .plus = "+",
    .plus_equal = "+=",
    .plus_plus = "++",
    .range_keyword = "range",
    .return_keyword = "return",
    .select_keyword = "select",
    .semicolon = ";",
    .slash = "/",
    .slash_equal = "/=",
    .star = "*",
    .star_equal = "*=",
    .struct_keyword = "struct",
    .switch_keyword = "switch",
    .tilde = "~",
    .type_keyword = "type",
    .var_keyword = "var",
});

fn holds_invalid_directive(text: []const u8) bool {
    assert(std.mem.startsWith(u8, text, "//"));
    assert(text.len < offset_beyond);

    if (!std.mem.startsWith(u8, text, line_directive)) return false;

    const token: Token = .{ .kind = .comment, .length = @intCast(text.len), .offset = 0 };
    var errors: LiteralErrors = .init(text, token, .comment);

    return errors.next() != null;
}

fn implies_semicolon(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_close,
        .bracket_close,
        .break_keyword,
        .continue_keyword,
        .fallthrough_keyword,
        .minus_minus,
        .paren_close,
        .plus_plus,
        .return_keyword,
        => true,
        else => false,
    };
}

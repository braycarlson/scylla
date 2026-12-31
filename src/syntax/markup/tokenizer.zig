const std = @import("std");
const assert = std.debug.assert;
const Construction = construction_module.Construction;
const Decisions = decisions_module.Decisions;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Failures = @import("failures.zig").Failures;
const Guard = decisions_module.Guard;
const Name = construction_module.Name;
const Span = @import("../../stdx.zig").bounded.Span;
const Tag = construction_module.Tag;
const construction_module = @import("construction.zig");
const decisions_module = @import("decisions.zig");
const elements = @import("elements.zig");
const named = construction_module.named;
const references = @import("references.zig");

pub const Run = struct {
    end: u32,
    guard: Guard,
    start: u32,
    touching: bool,
};

pub const Tokenizer = struct {
    attribute_count: u32,
    attributes: [attribute_count_max]Attribute,
    construction: *Construction,
    decisions: *Decisions,
    failures: *Failures,
    source: []const u8,
    state_count: u32,
    states: [state_count_max]State,
    text_count: u32,
    texts: [text_count_max]u8,

    const Attribute = struct {
        encoded: Guard,
        guard: Guard,
        hash: u64,
        offset: u32,
    };

    const Machine = enum {
        after_name,
        after_value,
        attribute_name,
        before_name,
        before_value,
        bogus,
        cdata,
        comment,
        comment_bang,
        comment_dash,
        comment_end,
        comment_start,
        comment_start_dash,
        data,
        declaration,
        doctype,
        emitted,
        end_tag_open,
        raw,
        slash,
        tag_name,
        tag_open,
        value_double,
        value_single,
        value_unquoted,
    };

    const Raw = enum {
        none,
        rcdata,
        script,
        script_double,
        script_escaped,
        text,
        unending,
    };

    const State = struct {
        attribute: Text = .{},
        closing: bool = false,
        guard: Guard,
        machine: Machine = .data,
        name: Text = .{},
        offset: u32 = 0,
        position: u32,
        progress: u32 = 0,
        raw: Raw = .none,
        slashed: bool = false,
        value: u32 = 0,

        fn is_active(state: *const State) bool {
            return state.position != idle;
        }

        fn is_tag(state: *const State) bool {
            return switch (state.machine) {
                .after_name,
                .after_value,
                .attribute_name,
                .before_name,
                .before_value,
                .slash,
                .tag_name,
                .value_unquoted,
                => true,
                else => false,
            };
        }

        fn same(options: struct { other: *const State, state: *const State }) bool {
            var held = options.state.*;

            held.guard = options.other.guard;

            return std.meta.eql(held, options.other.*);
        }
    };

    const Text = struct {
        copied: bool = false,
        dynamic: bool = false,
        first: u32 = 0,
        length: u32 = 0,
        start: u32 = 0,

        fn end(text: *const Text) u32 {
            const held = text.start + text.length;

            assert(held >= text.start);

            return held;
        }
    };

    pub fn reset(tokenizer: *Tokenizer, construction: *Construction) void {
        assert(construction.source.len <= std.math.maxInt(u32));

        tokenizer.attribute_count = 0;
        tokenizer.construction = construction;
        tokenizer.decisions = construction.decisions;
        tokenizer.failures = construction.failures;
        tokenizer.source = construction.source;
        tokenizer.state_count = 1;
        tokenizer.states[0] = .{ .guard = .always, .position = idle };
        tokenizer.text_count = 0;
    }

    pub fn guards_mark(tokenizer: *Tokenizer) void {
        assert(tokenizer.state_count <= state_count_max);
        assert(tokenizer.attribute_count <= attribute_count_max);

        for (tokenizer.states[0..tokenizer.state_count]) |*state| {
            tokenizer.decisions.mark(state.guard);
        }

        for (tokenizer.attributes[0..tokenizer.attribute_count]) |*attribute| {
            tokenizer.decisions.mark(attribute.encoded);
            tokenizer.decisions.mark(attribute.guard);
        }
    }

    pub fn guards_forward(tokenizer: *Tokenizer) void {
        assert(tokenizer.state_count <= state_count_max);
        assert(tokenizer.attribute_count <= attribute_count_max);

        for (tokenizer.states[0..tokenizer.state_count]) |*state| {
            state.guard = tokenizer.decisions.forward(state.guard);
        }

        for (tokenizer.attributes[0..tokenizer.attribute_count]) |*attribute| {
            attribute.encoded = tokenizer.decisions.forward(attribute.encoded);
            attribute.guard = tokenizer.decisions.forward(attribute.guard);
        }
    }

    pub fn run(tokenizer: *Tokenizer, piece: *const Run) void {
        assert(piece.start < piece.end);
        assert(piece.end <= tokenizer.source.len);

        tokenizer.enter(piece.start, piece.guard);

        const step_count_max = 4 * (piece.end - piece.start + 1) * state_count_max;

        for (0..step_count_max) |_| {
            if (tokenizer.decisions.exhausted) return;

            const index = tokenizer.earliest() orelse break;
            const state = &tokenizer.states[index];

            if (state.machine == .emitted) {
                tokenizer.emit(index);
            } else if (state.position == piece.end) {
                break;
            } else {
                tokenizer.advance(state, piece);
            }

            tokenizer.merge();
        } else unreachable;

        tokenizer.leave();
    }

    pub fn dynamic(tokenizer: *Tokenizer, span: Span, guard: Guard) void {
        assert(span.length > 0);
        assert(span.end() <= tokenizer.source.len);
        assert(guard.is_node());

        tokenizer.enter(span.offset, guard);

        for (tokenizer.states[0..tokenizer.state_count]) |*state| {
            if (state.is_active()) dynamic_state(state, span);
        }

        tokenizer.leave();
    }

    pub fn finish(tokenizer: *Tokenizer, guard: Guard) void {
        assert(guard.is_node());

        const decisions = tokenizer.decisions;
        const length: u32 = @intCast(tokenizer.source.len);

        for (tokenizer.states[0..tokenizer.state_count]) |*state| {
            const held = decisions.both(.{ state.guard, guard });
            const span: Span = .{ .length = length - state.offset, .offset = state.offset };

            switch (state.machine) {
                .bogus => if (!state.name.dynamic) tokenizer.record(.invalid_comment, span, held),
                .cdata => tokenizer.record(.invalid_comment, span, held),
                .comment,
                .comment_bang,
                .comment_dash,
                .comment_end,
                .comment_start,
                .comment_start_dash,
                => tokenizer.record(
                    .unterminated_html_comment,
                    .{ .length = 4, .offset = state.offset },
                    held,
                ),
                .data, .emitted, .raw => {},
                .declaration => tokenizer.record(.invalid_comment, span, held),
                .doctype => if (!state.name.dynamic) {
                    tokenizer.record(.invalid_doctype, span, held);
                },
                .end_tag_open, .tag_open => tokenizer.record(
                    .invalid_tag_name,
                    .{ .length = 1, .offset = state.offset },
                    held,
                ),
                .value_double, .value_single => tokenizer.failures.record(
                    .construction,
                    &.{
                        .kind = .unterminated_attribute_value,
                        .name = .empty,
                        .span = .{ .length = 0, .offset = state.value - 1 },
                    },
                    held,
                ),
                else => {
                    assert(state.is_tag());

                    const opener: Span = .{
                        .length = if (state.closing) 2 else 1,
                        .offset = state.offset,
                    };

                    tokenizer.record(.unterminated_tag, opener, held);
                },
            }
        }
    }

    fn record(tokenizer: *Tokenizer, kind: Diagnostic.Kind, span: Span, guard: Guard) void {
        assert(span.end() <= tokenizer.source.len);
        assert(guard.is_node());

        tokenizer.failures.record(
            .tokenizer,
            &.{ .kind = kind, .name = .empty, .span = span },
            guard,
        );
    }

    fn enter(tokenizer: *Tokenizer, start: u32, guard: Guard) void {
        assert(start < tokenizer.source.len);
        assert(guard.is_node());

        const decisions = tokenizer.decisions;
        const count = tokenizer.state_count;

        for (0..count) |index| {
            const state = &tokenizer.states[index];

            assert(!state.is_active());

            const inside = decisions.both(.{ state.guard, guard });

            if (!inside.possible()) continue;

            const outside = decisions.except(.{ .drop = guard, .of = state.guard });

            if (outside.possible()) {
                var held = state.*;

                held.guard = outside;
                tokenizer.state_push(&held);
            }

            tokenizer.states[index].guard = inside;
            tokenizer.states[index].position = start;
        }
    }

    fn state_push(tokenizer: *Tokenizer, state: *const State) void {
        assert(tokenizer.state_count <= state_count_max);

        if (tokenizer.state_count == state_count_max) {
            tokenizer.decisions.exhausted = true;

            return;
        }

        tokenizer.states[tokenizer.state_count] = state.*;
        tokenizer.state_count += 1;
    }

    fn leave(tokenizer: *Tokenizer) void {
        assert(tokenizer.state_count <= state_count_max);

        for (tokenizer.states[0..tokenizer.state_count]) |*state| state.position = idle;

        tokenizer.merge();
    }

    fn earliest(tokenizer: *const Tokenizer) ?u32 {
        assert(tokenizer.state_count <= state_count_max);

        var found: ?u32 = null;

        for (tokenizer.states[0..tokenizer.state_count], 0..) |*state, index| {
            if (!state.is_active()) continue;

            if (found) |held| {
                const best = &tokenizer.states[held];

                if (state.position > best.position) continue;

                if (state.position == best.position) {
                    if (state.machine != .emitted) continue;
                }
            }

            found = @intCast(index);
        }

        const held = found orelse return null;

        assert(held < tokenizer.state_count);
        assert(tokenizer.states[held].is_active());

        return held;
    }

    fn merge(tokenizer: *Tokenizer) void {
        assert(tokenizer.state_count <= state_count_max);

        const decisions = tokenizer.decisions;
        var kept: u32 = 0;

        for (0..tokenizer.state_count) |index| {
            const state = tokenizer.states[index];

            if (!state.guard.possible()) continue;

            const same = for (tokenizer.states[0..kept]) |*held| {
                if (State.same(.{ .other = &state, .state = held })) break held;
            } else null;

            if (same) |held| {
                held.guard = decisions.either(.{ held.guard, state.guard });
            } else {
                tokenizer.states[kept] = state;
                kept += 1;
            }
        }

        tokenizer.state_count = kept;
    }

    fn advance(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        assert(state.position < piece.end);

        switch (state.machine) {
            .data => tokenizer.step_data(state, piece),
            .raw => tokenizer.step_raw(state, piece),
            .bogus, .cdata, .declaration, .doctype => tokenizer.step_declaration(state, piece),
            .comment,
            .comment_bang,
            .comment_dash,
            .comment_end,
            .comment_start,
            .comment_start_dash,
            => tokenizer.step_comment(state, piece),
            .emitted => unreachable,
            else => {
                for (state.position..piece.end) |_| {
                    if (state.position == piece.end) break;
                    if (state.machine == .emitted) break;

                    if (!tokenizer.step_tag(state, piece)) break;
                }
            },
        }
    }

    fn step_data(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        assert(state.machine == .data);

        const start = state.position;
        const rest = tokenizer.source[start..piece.end];
        const length = std.mem.findScalar(u8, rest, '<') orelse rest.len;

        if (length == 0) {
            state.* = .{
                .guard = state.guard,
                .machine = .tag_open,
                .offset = start,
                .position = start + 1,
            };

            return;
        }

        state.position = start + @as(u32, @intCast(length));

        const spaced = elements.is_all_html_space(rest[0..length]);

        tokenizer.construction.text(start, spaced, state.guard);
        tokenizer.check_references(state, start, piece, false);
    }

    fn check_references(
        tokenizer: *Tokenizer,
        state: *const State,
        start: u32,
        piece: *const Run,
        in_attribute: bool,
    ) void {
        assert(start <= state.position);

        if (start == state.position) return;

        const span: Span = .between(.{ .start = start, .stop = state.position });
        var search: references.Search = .{
            .bytes = span.text(tokenizer.source),
            .in_attribute = in_attribute,
            .touching = piece.touching and state.position == piece.end,
        };

        for (0..span.length) |_| {
            const held = search.next() orelse break;

            tokenizer.record(.invalid_character_reference, held.shifted(start), state.guard);
        }
    }

    fn step_tag(tokenizer: *Tokenizer, state: *State, piece: *const Run) bool {
        assert(state.position < piece.end);

        const position = state.position;
        const byte = tokenizer.source[position];

        switch (state.machine) {
            .tag_open, .end_tag_open => return tokenizer.step_open(state, piece),
            .tag_name => {
                const end = name_end(tokenizer.source[0..piece.end], position);

                tokenizer.append(&state.name, .between(.{ .start = position, .stop = end }));
                state.position = end;

                if (end < piece.end) state.machine = .before_name;
            },
            .attribute_name => tokenizer.step_attribute_name(state, piece),
            .before_name => switch (byte) {
                '\t', '\n', 0x0c, '\r', ' ' => state.position += 1,
                '/' => slash_begin(state),
                '>' => tokenizer.tag_end(state),
                else => tokenizer.attribute_begin(state),
            },
            .after_name => switch (byte) {
                '\t', '\n', 0x0c, '\r', ' ' => state.position += 1,
                '/' => slash_begin(state),
                '=' => {
                    state.machine = .before_value;
                    state.position += 1;
                },
                '>' => tokenizer.tag_end(state),
                else => tokenizer.attribute_begin(state),
            },
            .before_value => tokenizer.step_before_value(state),
            .value_double, .value_single, .value_unquoted => tokenizer.step_value(state, piece),
            .after_value => switch (byte) {
                '\t', '\n', 0x0c, '\r', ' ' => {
                    state.machine = .before_name;
                    state.position += 1;
                },
                '/' => slash_begin(state),
                '>' => tokenizer.tag_end(state),
                else => {
                    const end = attribute_end(tokenizer.source[0..piece.end], position);

                    tokenizer.record(
                        .missing_whitespace_between_attributes,
                        .between(.{ .start = position, .stop = end }),
                        state.guard,
                    );
                    state.machine = .before_name;
                },
            },
            .slash => if (byte == '>') {
                state.slashed = true;
                tokenizer.tag_end(state);
            } else {
                tokenizer.record(
                    .unexpected_solidus_in_tag,
                    .{ .length = 1, .offset = state.progress },
                    state.guard,
                );
                state.progress = 0;
                state.machine = .before_name;
            },
            else => unreachable,
        }

        return true;
    }

    fn step_open(tokenizer: *Tokenizer, state: *State, piece: *const Run) bool {
        const position = state.position;
        const byte = tokenizer.source[position];
        const opening = state.machine == .tag_open;

        assert(opening or state.machine == .end_tag_open);
        assert(position < piece.end);

        if (std.ascii.isAlphabetic(byte)) {
            state.closing = !opening;
            state.machine = .tag_name;
            tokenizer.attributes_drop(state.guard);

            return true;
        }

        const closes = opening and byte == '/';

        if (closes) {
            state.machine = .end_tag_open;
            state.position += 1;

            return true;
        }

        const declares = opening and (byte == '!' or byte == '?');

        if (declares) {
            state.machine = if (byte == '!') .declaration else .bogus;
            state.position += 1;

            return false;
        }

        const empty = !opening and byte == '>';

        if (empty) {
            tokenizer.record(
                .empty_close_tag,
                .{
                    .length = if (state.offset + 2 == position) 3 else 1,
                    .offset = state.offset,
                },
                state.guard,
            );
            state.* = .{ .guard = state.guard, .position = position + 1 };

            return false;
        }

        tokenizer.record(
            .invalid_tag_name,
            .{ .length = 1, .offset = state.offset },
            state.guard,
        );

        if (opening) {
            tokenizer.construction.text(state.offset, false, state.guard);
            state.* = .{ .guard = state.guard, .position = position };
        } else {
            state.machine = .bogus;
            state.name.dynamic = true;
        }

        return false;
    }

    fn step_attribute_name(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        assert(state.machine == .attribute_name);

        const start = state.position;
        const fresh = state.attribute.length == 0 and !state.attribute.dynamic;
        const equals = fresh and tokenizer.source[start] == '=';
        const first = start + @intFromBool(equals);
        const end = attribute_end(tokenizer.source[0..piece.end], first);

        for (tokenizer.source[first..end], first..) |byte, position| {
            const expected = byte != '"' and byte != '\'' and byte != '<';
            if (expected) continue;

            tokenizer.record(
                .unexpected_character_in_attribute_name,
                .{ .length = 1, .offset = @intCast(position) },
                state.guard,
            );
        }

        if (end > start) {
            tokenizer.append(&state.attribute, .between(.{ .start = start, .stop = end }));
        }

        state.position = end;

        if (end == piece.end) return;

        tokenizer.attribute_add(state);
        state.machine = .after_name;
    }

    fn attribute_begin(tokenizer: *Tokenizer, state: *State) void {
        assert(state.position < tokenizer.source.len);

        const position = state.position;

        if (tokenizer.source[position] == '=') {
            tokenizer.record(
                .unexpected_equals_before_attribute_name,
                .{ .length = 1, .offset = position },
                state.guard,
            );
        }

        state.attribute = .{};
        state.machine = .attribute_name;
    }

    fn step_before_value(tokenizer: *Tokenizer, state: *State) void {
        const position = state.position;

        assert(state.machine == .before_value);

        switch (tokenizer.source[position]) {
            '\t', '\n', 0x0c, '\r', ' ' => state.position += 1,
            '"', '\'' => |quote| {
                state.machine = if (quote == '"') .value_double else .value_single;
                state.position += 1;
                state.value = state.position;
            },
            '>' => {
                tokenizer.record(
                    .missing_attribute_value,
                    .{ .length = 1, .offset = position },
                    state.guard,
                );
                tokenizer.tag_end(state);
            },
            else => {
                state.machine = .value_unquoted;
                state.value = position;
            },
        }
    }

    fn step_value(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        const start = state.position;
        const rest = tokenizer.source[start..piece.end];

        const length = switch (state.machine) {
            .value_double => std.mem.findScalar(u8, rest, '"'),
            .value_single => std.mem.findScalar(u8, rest, '\''),
            .value_unquoted => std.mem.findAny(u8, rest, "\t\n\x0c\r >"),
            else => unreachable,
        } orelse rest.len;

        state.position = start + @as(u32, @intCast(length));

        if (state.machine == .value_unquoted) {
            for (rest[0..length], start..) |byte, position| {
                if (std.mem.findScalar(u8, "\"'<=`", byte) == null) continue;

                tokenizer.record(
                    .unexpected_character_in_unquoted_attribute_value,
                    .{ .length = 1, .offset = @intCast(position) },
                    state.guard,
                );
            }
        }

        tokenizer.check_references(state, start, piece, true);

        if (state.position == piece.end) return;

        tokenizer.encoding_note(state, piece);

        if (state.machine == .value_unquoted) {
            state.machine = .before_name;
        } else {
            state.machine = .after_value;
            state.position += 1;
        }

        state.attribute = .{};
        state.value = 0;
    }

    fn encoding_note(tokenizer: *Tokenizer, state: *const State, piece: *const Run) void {
        assert(state.position <= piece.end);

        if (tokenizer.attribute_count == 0) return;

        const outside = state.value < piece.start or state.value > state.position;
        if (outside) return;

        const attribute = &tokenizer.attributes[tokenizer.attribute_count - 1];

        if (attribute.hash != hash_encoding) return;

        const text = tokenizer.source[state.value..state.position];

        if (!elements.is_html_encoding_value(text)) return;

        attribute.encoded = tokenizer.decisions.either(.{ attribute.encoded, state.guard });
    }

    fn attribute_add(tokenizer: *Tokenizer, state: *const State) void {
        const text = &state.attribute;

        assert(text.length > 0 or text.dynamic);

        if (text.dynamic) return;

        const decisions = tokenizer.decisions;
        const hash = named(tokenizer.text_of(text));
        const token: Span = .{ .length = text.length, .offset = text.first };
        var present: Guard = .never;
        var twin: ?*Attribute = null;

        for (tokenizer.attributes[0..tokenizer.attribute_count]) |*held| {
            const both = decisions.both(.{ held.guard, state.guard });

            present = decisions.either(.{ present, both });

            if (held.hash != hash) continue;

            tokenizer.duplicate_report(state, token, both);

            const matches = held.offset == text.first and !both.possible();
            if (matches) twin = held;
        }

        if (state.closing) {
            tokenizer.record(
                .end_tag_with_attributes,
                token,
                decisions.except(.{ .drop = present, .of = state.guard }),
            );
        }

        if (twin) |held| {
            held.guard = decisions.either(.{ held.guard, state.guard });

            return;
        }

        if (tokenizer.attribute_count == attribute_count_max) {
            decisions.exhausted = true;

            return;
        }

        tokenizer.attributes[tokenizer.attribute_count] = .{
            .encoded = .never,
            .guard = state.guard,
            .hash = hash,
            .offset = text.first,
        };
        tokenizer.attribute_count += 1;
    }

    fn duplicate_report(
        tokenizer: *Tokenizer,
        state: *const State,
        token: Span,
        guard: Guard,
    ) void {
        assert(token.length > 0);
        assert(guard.is_node());

        const span: Span = .{ .length = 0, .offset = token.offset };

        tokenizer.failures.record(
            if (state.closing) .tokenizer else .construction,
            &.{
                .kind = .duplicate_attribute,
                .name = token,
                .span = if (state.closing) token else span,
            },
            guard,
        );
    }

    fn attributes_drop(tokenizer: *Tokenizer, guard: Guard) void {
        assert(tokenizer.attribute_count <= attribute_count_max);

        const decisions = tokenizer.decisions;
        var kept: u32 = 0;

        for (0..tokenizer.attribute_count) |index| {
            var attribute = tokenizer.attributes[index];

            attribute.guard = decisions.except(.{ .drop = guard, .of = attribute.guard });
            attribute.encoded = decisions.except(.{ .drop = guard, .of = attribute.encoded });

            if (!attribute.guard.possible()) continue;

            tokenizer.attributes[kept] = attribute;
            kept += 1;
        }

        tokenizer.attribute_count = kept;
    }

    fn tag_end(tokenizer: *Tokenizer, state: *State) void {
        assert(tokenizer.source[state.position] == '>');

        const slashed = state.closing and state.slashed;

        if (slashed) {
            const adjacent = state.position == state.progress + 1;
            const start = if (adjacent) state.progress else state.position;

            tokenizer.record(
                .end_tag_with_trailing_solidus,
                .between(.{ .start = start, .stop = state.position + 1 }),
                state.guard,
            );
        }

        state.* = .{
            .closing = state.closing,
            .guard = state.guard,
            .machine = .emitted,
            .name = state.name,
            .offset = state.offset,
            .position = state.position + 1,
            .slashed = state.slashed,
        };
    }

    fn emit(tokenizer: *Tokenizer, index: u32) void {
        assert(index < tokenizer.state_count);

        const decisions = tokenizer.decisions;
        const state = tokenizer.states[index];
        const text = tokenizer.text_of(&state.name);
        const span: Span = .{ .length = state.name.length, .offset = state.name.first };
        var tag: Tag = .{
            .end = state.position,
            .name = .of(text, span),
            .offset = state.offset,
            .self_closing = state.slashed,
        };

        assert(state.machine == .emitted);

        if (state.name.copied) tag.name.span = tokenizer.name_first(state.name.first);

        for (tokenizer.attributes[0..tokenizer.attribute_count]) |*attribute| {
            const held = decisions.both(.{ attribute.guard, state.guard });
            const encoded = decisions.both(.{ attribute.encoded, state.guard });
            const font = attribute.hash == hash_color or
                attribute.hash == hash_face or
                attribute.hash == hash_size;

            if (font) tag.font = decisions.either(.{ tag.font, held });

            tag.encoding = decisions.either(.{ tag.encoding, encoded });
        }

        tokenizer.attributes_drop(state.guard);
        tokenizer.states[index] = .{ .guard = state.guard, .position = state.position };

        if (state.closing) return tokenizer.construction.end_tag(&tag, state.guard);

        const inserted = tokenizer.construction.start_tag(&tag, state.guard);
        const raw = raw_of(text);

        if (raw == .none) return;

        const held = &tokenizer.states[index];

        held.guard = decisions.except(.{ .drop = inserted, .of = state.guard });
        tokenizer.state_push(&.{
            .guard = inserted,
            .machine = .raw,
            .name = state.name,
            .position = state.position,
            .raw = raw,
        });
    }

    fn name_first(tokenizer: *const Tokenizer, start: u32) Span {
        assert(start < tokenizer.source.len);

        const end = name_end(tokenizer.source, start);

        return .between(.{ .start = start, .stop = @max(end, start + 1) });
    }

    fn step_raw(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        assert(state.machine == .raw);
        assert(state.raw != .none);

        const start = state.position;
        const source = tokenizer.source[0..piece.end];
        const name = tokenizer.text_of(&state.name);
        var stop = piece.end;

        for (source[start..], start..) |byte, position_index| {
            const position: u32 = @intCast(position_index);

            if (byte == '>') {
                const escaped = state.raw == .script_escaped or state.raw == .script_double;
                const commented = escaped and std.mem.endsWith(u8, source[0..position], "--");

                if (commented) {
                    state.raw = .script;
                }
            }

            if (byte != '<') continue;

            const closing = position + 1 < source.len and source[position + 1] == '/';
            const name_start = position + 1 + @intFromBool(closing);

            if (!name_matches(name_start, &.{ .name = name, .source = source }, piece.touching)) {
                if (state.raw == .script) {
                    if (std.mem.startsWith(u8, source[position..], "<!--")) {
                        state.raw = .script_escaped;
                    }
                }

                continue;
            }

            if (!closing) {
                if (state.raw == .script_escaped) state.raw = .script_double;

                continue;
            }

            if (state.raw == .script_double) {
                state.raw = .script_escaped;

                continue;
            }

            if (state.raw == .unending) continue;

            stop = position;

            break;
        }

        state.position = stop;

        if (state.raw == .rcdata) tokenizer.check_references(state, start, piece, false);
        if (stop == piece.end) return;

        state.* = .{
            .closing = true,
            .guard = state.guard,
            .machine = .tag_name,
            .offset = stop,
            .position = stop + 2,
        };
        tokenizer.attributes_drop(state.guard);
    }

    fn step_comment(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        for (tokenizer.source[state.position..piece.end], state.position..) |byte, index| {
            const position: u32 = @intCast(index);

            if (state.value == nested_full) {
                if (byte != '>') {
                    tokenizer.record(
                        .invalid_comment,
                        .{ .length = 1, .offset = state.progress },
                        state.guard,
                    );
                }

                state.progress = 0;
                state.value = 0;
            }

            const close: ?u32 = if (byte == '>') switch (state.machine) {
                .comment_start => 1,
                .comment_start_dash => 2,
                .comment_bang => 4,
                .comment_end => 0,
                else => null,
            } else null;

            if (close) |length| {
                if (length > 0) {
                    const reach = @min(length, position + 1 - piece.start);

                    tokenizer.record(
                        .invalid_comment,
                        .{ .length = reach, .offset = position + 1 - reach },
                        state.guard,
                    );
                }

                state.* = .{ .guard = state.guard, .position = position + 1 };

                return;
            }

            state.value = comment_nested(state.value, byte);
            state.progress = if (state.value == nested_full) position else 0;
            state.machine = switch (byte) {
                '-' => switch (state.machine) {
                    .comment_start => .comment_start_dash,
                    .comment, .comment_bang => .comment_dash,
                    else => .comment_end,
                },
                '!' => if (state.machine == .comment_end) .comment_bang else .comment,
                else => .comment,
            };
        }

        state.position = piece.end;
    }

    fn step_declaration(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        const start = state.position;

        switch (state.machine) {
            .declaration => return tokenizer.step_declaration_open(state, piece),
            .cdata => {
                for (tokenizer.source[start..piece.end], start..) |byte, position| {
                    const ends = byte == '>' and state.progress >= 2;

                    if (ends) {
                        state.* = .{ .guard = state.guard, .position = @intCast(position + 1) };

                        return;
                    }

                    state.progress = if (byte == ']') state.progress + 1 else 0;
                }

                state.position = piece.end;

                return;
            },
            .bogus, .doctype => {},
            else => unreachable,
        }

        const rest = tokenizer.source[start..piece.end];
        const closing = std.mem.findScalar(u8, rest, '>');
        const length: u32 = @intCast(if (closing) |held| held + 1 else rest.len);

        state.position = start + length;

        if (state.machine == .doctype) {
            tokenizer.append(&state.name, .{ .length = length, .offset = start });
        }

        if (closing == null) return;

        const span: Span = if (state.offset < state.position)
            .between(.{ .start = state.offset, .stop = state.position })
        else
            .{ .length = 1, .offset = state.offset };

        if (state.machine == .doctype) {
            tokenizer.doctype_end(state, span);
        } else {
            if (!state.name.dynamic) tokenizer.record(.invalid_comment, span, state.guard);
        }

        state.* = .{ .guard = state.guard, .position = state.position };
    }

    fn doctype_end(tokenizer: *Tokenizer, state: *const State, span: Span) void {
        assert(span.length > 0);

        const text = tokenizer.text_of(&state.name);

        assert(text.len > 0);

        const known = !state.name.dynamic;
        const quirks = known and elements.is_quirks_doctype(text);

        const initial = tokenizer.construction.doctype(span, &.{
            .guard = state.guard,
            .quirks = if (quirks) .always else .never,
        });

        const invalid = known and !elements.is_valid_doctype(text);

        if (invalid) tokenizer.record(.invalid_doctype, span, initial);
    }

    fn step_declaration_open(tokenizer: *Tokenizer, state: *State, piece: *const Run) void {
        assert(state.machine == .declaration);

        const source = tokenizer.source[0..piece.end];

        for (state.position..piece.end) |_| {
            if (state.position == piece.end) return;

            const byte = source[state.position];
            const progress = state.progress;

            const matched: enum { cdata, comment, doctype, none } = switch (progress) {
                0 => switch (byte) {
                    '-' => .comment,
                    'D', 'd' => .doctype,
                    '[' => .cdata,
                    else => .none,
                },
                1 => if (byte == '-') .comment else .none,
                declaration_doctype + 1...declaration_doctype + 6 => if (std.ascii.toUpper(byte) ==
                    "DOCTYPE"[progress - declaration_doctype]) .doctype else .none,
                declaration_cdata + 1...declaration_cdata + 6 => if (byte ==
                    "[CDATA["[progress - declaration_cdata]) .cdata else .none,
                else => unreachable,
            };

            if (matched == .none) {
                state.machine = .bogus;
                state.progress = 0;
                state.name = .{};

                return;
            }

            state.position += 1;

            if (progress == 0) {
                state.progress = switch (matched) {
                    .cdata => declaration_cdata + 1,
                    .comment => 1,
                    .doctype => declaration_doctype + 1,
                    .none => unreachable,
                };

                continue;
            }

            state.progress += 1;

            if (tokenizer.declaration_named(state)) return;
        }
    }

    fn declaration_named(tokenizer: *Tokenizer, state: *State) bool {
        switch (state.progress) {
            2 => {
                state.machine = .comment_start;
                state.progress = 0;

                return true;
            },
            declaration_doctype + 7 => {
                state.machine = .doctype;
                state.progress = 0;
                state.name = .{};
                tokenizer.append_text(&state.name, "<!DOCTYPE", state.offset);

                return true;
            },
            declaration_cdata + 7 => {
                const foreign = tokenizer.construction.foreign(state.guard);
                const decisions = tokenizer.decisions;
                const outside = decisions.except(.{ .drop = foreign, .of = state.guard });

                state.progress = 0;

                const divided = outside.possible() and foreign.possible();

                if (divided) {
                    var held = state.*;

                    held.guard = outside;
                    held.machine = .bogus;
                    tokenizer.state_push(&held);
                    state.guard = foreign;
                }

                state.machine = if (foreign.possible()) .cdata else .bogus;

                return true;
            },
            else => return false,
        }
    }

    fn append(tokenizer: *Tokenizer, text: *Text, span: Span) void {
        assert(span.end() <= tokenizer.source.len);

        if (span.length == 0) return;

        const unused = text.length == 0 and !text.copied;

        if (unused) {
            text.first = span.offset;
            text.length = span.length;
            text.start = span.offset;

            return;
        }

        const adjacent = !text.copied and text.end() == span.offset;

        if (adjacent) {
            text.length += span.length;

            return;
        }

        tokenizer.append_text(text, span.text(tokenizer.source), text.first);
    }

    fn append_text(tokenizer: *Tokenizer, text: *Text, piece: []const u8, first: u32) void {
        assert(piece.len > 0);
        assert(first < tokenizer.source.len);

        const held = tokenizer.text_of(text);
        const length: u32 = @intCast(held.len + piece.len);

        if (tokenizer.text_count + length > text_count_max) {
            tokenizer.decisions.exhausted = true;

            return;
        }

        const start = tokenizer.text_count;
        const slot = tokenizer.texts[start..][0..length];

        @memcpy(slot[0..held.len], held);
        @memcpy(slot[held.len..], piece);

        text.copied = true;
        text.first = first;
        text.length = length;

        const known = std.mem.find(u8, tokenizer.texts[0..start], slot);

        text.start = if (known) |position| @intCast(position) else start;

        if (known == null) tokenizer.text_count += length;
    }

    fn text_of(tokenizer: *const Tokenizer, text: *const Text) []const u8 {
        if (text.copied) return tokenizer.texts[text.start..][0..text.length];

        assert(text.end() <= tokenizer.source.len);

        return tokenizer.source[text.start..][0..text.length];
    }
};

const attribute_count_max: u32 = 1 << 10;
const declaration_cdata: u32 = 20;
const declaration_doctype: u32 = 10;
const hash_color = named("color");
const hash_encoding = named("encoding");
const hash_face = named("face");
const hash_size = named("size");
const idle: u32 = std.math.maxInt(u32);
const nested_full: u32 = 4;
const state_count_max: u32 = 1 << 6;
const text_count_max: u32 = 1 << 14;

fn attribute_end(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    const held: u32 = @intCast(std.mem.findAnyPos(u8, source, start, "\t\n\x0c\r />=") orelse
        source.len);

    assert(held >= start);

    return held;
}

fn comment_nested(progress: u32, byte: u8) u32 {
    assert(progress < nested_full);

    if (byte == "<!--"[progress]) return progress + 1;
    return if (byte == '<') 1 else 0;
}

fn dynamic_state(state: *Tokenizer.State, span: Span) void {
    assert(state.is_active());
    assert(span.length > 0);

    switch (state.machine) {
        .after_name, .after_value, .before_name, .slash, .tag_name => {
            state.attribute = .{ .dynamic = true, .first = span.offset };
            state.machine = .attribute_name;
            state.progress = 0;
        },
        .attribute_name => state.attribute.dynamic = true,
        .before_value => {
            state.machine = .value_unquoted;
            state.value = span.offset;
        },
        .bogus, .doctype => state.name.dynamic = true,
        .comment,
        .comment_bang,
        .comment_dash,
        .comment_end,
        .comment_start,
        .comment_start_dash,
        => {
            state.machine = .comment;
            state.progress = 0;
            state.value = 0;
        },
        .declaration => {
            state.machine = .bogus;
            state.name = .{ .dynamic = true };
            state.progress = 0;
        },
        .end_tag_open, .tag_open => state.* = .{
            .guard = state.guard,
            .position = state.position,
        },
        .cdata, .data, .raw, .value_double, .value_single, .value_unquoted => {},
        .emitted => unreachable,
    }
}

fn name_end(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    const held: u32 = @intCast(std.mem.findAnyPos(u8, source, start, "\t\n\x0c\r />") orelse
        source.len);

    assert(held >= start);

    return held;
}

fn name_matches(
    start: u32,
    options: *const struct { name: []const u8, source: []const u8 },
    touching: bool,
) bool {
    assert(options.name.len > 0);
    assert(start <= options.source.len);

    if (start + options.name.len > options.source.len) return false;

    if (!std.ascii.eqlIgnoreCase(options.source[start..][0..options.name.len], options.name)) {
        return false;
    }

    if (start + options.name.len == options.source.len) return touching;

    return switch (options.source[start + options.name.len]) {
        '\t', '\n', 0x0c, '\r', ' ', '/', '>' => true,
        else => false,
    };
}

fn raw_of(name: []const u8) Tokenizer.Raw {
    assert(name.len > 0);

    if (elements.is_rcdata_html(name)) return .rcdata;
    if (!elements.is_raw_text_html(name)) return .none;
    if (elements.equals(name, "script")) return .script;
    if (elements.equals(name, "plaintext")) return .unending;
    return .text;
}

fn slash_begin(state: *Tokenizer.State) void {
    assert(state.position != idle);

    state.machine = .slash;
    state.progress = state.position;
    state.position += 1;
}

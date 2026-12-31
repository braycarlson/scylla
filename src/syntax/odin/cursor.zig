const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Tag = @import("parse_error.zig").Tag;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const literal = @import("literal.zig");
const validate = @import("validate.zig");
pub const Events = EventsType(Kind);
pub const Tree = TreeType(Kind);

pub const Cursor = struct {
    allow_in: bool,
    allow_newline: bool,
    allow_range: bool,
    allow_type: bool,
    current: ?Kind,
    events: *Events,
    expression_level: i32,
    fix_count: u8,
    fix_offset: ?u32,
    is_in_procedure: bool,
    is_in_when: bool,
    is_muted: bool,
    is_second_half: bool,
    is_terminated: bool,
    outcome: Structure,
    position: u32,
    previous: Previous,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,

    pub fn init(options: *const Options) Cursor {
        assert(options.source.len <= std.math.maxInt(u32));
        assert(options.tokens.len == options.raw.len);
        assert(options.events.count() == 0);
        assert(options.tree.count() == 0);

        return .{
            .allow_in = false,
            .allow_newline = false,
            .allow_range = false,
            .allow_type = false,
            .current = null,
            .events = options.events,
            .expression_level = 0,
            .fix_count = 0,
            .fix_offset = null,
            .is_in_procedure = false,
            .is_in_when = false,
            .is_muted = false,
            .is_second_half = false,
            .is_terminated = is_statement_open(options),
            .outcome = .complete,
            .position = 0,
            .previous = .{ .end = 0, .kind = null, .offset = 0 },
            .raw = options.raw,
            .source = options.source,
            .tokens = options.tokens,
            .tree = options.tree,
        };
    }

    pub fn allow(cursor: *Cursor, kind: Kind) bool {
        assert(kind.is_token());
        assert(cursor.position <= cursor.count());

        if (cursor.current != kind) return false;

        cursor.next();

        return true;
    }

    pub fn allow_field_separator(cursor: *Cursor) bool {
        assert(cursor.position <= cursor.count());

        if (cursor.allow(.comma)) return true;
        if (!cursor.at_separator()) return false;

        const found = cursor.current;

        const is_closed = switch (cursor.peek(0) orelse .newline) {
            .brace_close, .paren_close => found == .newline,
            else => false,
        };

        if (!is_closed) cursor.report_line_end(&.{ .found = found, .tag = .comma_expected });

        cursor.next();

        return true;
    }

    pub fn allow_separator(cursor: *Cursor) bool {
        assert(cursor.position <= cursor.count());

        if (!cursor.at_separator()) return false;

        cursor.next();

        return true;
    }

    pub fn at_separator(cursor: *const Cursor) bool {
        assert(cursor.position <= cursor.count());

        return switch (cursor.current orelse return false) {
            .newline, .semicolon => true,
            else => false,
        };
    }

    pub fn begin(cursor: *Cursor) void {
        assert(cursor.position == 0);
        assert(cursor.current == null);

        cursor.tokens_validate();
        cursor.settle();
    }

    pub fn count(cursor: *const Cursor) u32 {
        assert(cursor.raw.len == cursor.tokens.len);

        return @intCast(cursor.raw.len);
    }

    pub fn enclose(cursor: *Cursor, held: Checkpoint, kind: Kind) void {
        assert(held.index <= cursor.events.count());
        assert(kind.is_node());

        cursor.events.start_at(held, kind);
        cursor.events.finish();
    }

    pub fn end_span(cursor: *const Cursor) Span {
        assert(cursor.source.len <= std.math.maxInt(u32));

        return .{ .length = 0, .offset = @intCast(cursor.source.len) };
    }

    pub fn expect(cursor: *Cursor, kind: Kind) void {
        assert(kind.is_token());
        assert(cursor.position <= cursor.count());

        if (cursor.current != kind) {
            cursor.report_expected(kind);

            if (cursor.current == null) cursor.is_muted = true;
        }

        cursor.next();
    }

    pub fn expect_after(cursor: *Cursor, kind: Kind) void {
        assert(kind.is_token());
        assert(cursor.position <= cursor.count());

        if (cursor.current == .newline) {
            const offset = cursor.span().offset;

            cursor.next();

            cursor.report_with(&.{
                .expected = kind,
                .found = .newline,
                .span = .{ .length = 0, .offset = offset -| 1 },
                .tag = .token_expected,
            });
        } else if (cursor.current == kind) {
            assert(kind.is_token());
        } else {
            cursor.report_expected(kind);
        }

        cursor.next();
    }

    pub fn expect_closing(cursor: *Cursor, closer: Kind) void {
        assert(closer.is_token());
        assert(closer != .newline);

        if (cursor.current == .newline) {
            if (cursor.allow_newline) cursor.report_behind(.comma_before_newline);

            cursor.next();
        }

        cursor.expect(closer);
    }

    pub fn expect_closing_brace(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());
        if (cursor.allow(.brace_close)) return;

        const found = cursor.current;
        const is_skipped = cursor.allow_newline and cursor.allow(.newline);

        if (!is_skipped) {
            if (cursor.allow_separator()) {
                cursor.report_line_end(&.{ .found = found, .tag = .comma_expected });
            }
        }

        cursor.expect(.brace_close);
    }

    pub fn expect_semicolon(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        if (cursor.allow_separator()) return;

        const found = cursor.current orelse return;
        const is_joined = cursor.is_same_line();

        switch (found) {
            .brace_close, .paren_close => if (is_joined) return,
            else => {},
        }

        if (cursor.previous.is_separator()) return;
        if (!is_joined) return;

        cursor.report_with(&.{
            .found = found,
            .span = .{ .length = 0, .offset = cursor.previous.end },
            .tag = .semicolon_expected,
        });

        cursor.recover();
    }

    pub fn here(cursor: *const Cursor) Checkpoint {
        assert(cursor.position <= cursor.count());

        return .{ .index = cursor.events.count() };
    }

    pub fn is_line(cursor: *const Cursor, held: Span) bool {
        assert(held.end() <= cursor.source.len);

        return std.mem.findScalar(u8, held.text(cursor.source), '\n') == null;
    }

    pub fn is_same_line(cursor: *const Cursor) bool {
        assert(cursor.position <= cursor.count());

        return cursor.is_line(.between(.{
            .start = cursor.previous.offset,
            .stop = cursor.span().offset,
        }));
    }

    pub fn leaf(cursor: *Cursor, kind: Kind) void {
        assert(kind.is_node());
        assert(cursor.current != null);

        if (cursor.is_second_half) {
            _ = cursor.events.checkpoint();

            cursor.next();

            return;
        }

        cursor.events.start(kind);
        cursor.next();
        cursor.events.finish();
    }

    pub fn literal_validate(cursor: *Cursor) void {
        assert(cursor.position < cursor.count());
        assert(!cursor.is_second_half);

        const kind = cursor.raw[cursor.position];
        const token = cursor.tokens[cursor.position];
        const fault = literal.value_fault(cursor.source, token, kind) orelse return;

        cursor.report_at(fault.span, fault.tag);
    }

    pub fn name_ahead(cursor: *const Cursor) ?[]const u8 {
        assert(cursor.current == .hash);
        assert(!cursor.is_second_half);

        const token = cursor.tokens[cursor.position];
        if (cursor.raw[cursor.position] == .directive) return token.text(cursor.source)[1..];

        const end = cursor.passed_end(cursor.position + 1);
        if (end == cursor.count()) return null;
        if (presented(cursor.raw[end], false) != .identifier) return null;
        return cursor.tokens[end].text(cursor.source);
    }

    pub fn names_ahead(cursor: *const Cursor) bool {
        assert(cursor.position <= cursor.count());
        if (cursor.is_second_half) return false;

        const raw = cursor.raw[cursor.position..];
        const tokens = cursor.tokens[cursor.position..];
        var has_name = false;
        var is_directive = false;

        for (raw, tokens) |kind, token| {
            if (is_passed(kind)) continue;

            if (is_directive) {
                if (presented(kind, false) != .identifier) return false;
                if (validate.is_type_opener_directive(token.text(cursor.source))) return false;

                is_directive = false;

                continue;
            }

            switch (kind) {
                .colon, .colon_colon, .colon_equal => return has_name,
                .comma => {
                    if (!has_name) return false;

                    has_name = false;
                },
                .directive => {
                    if (has_name) return false;

                    const name = token.text(cursor.source)[1..];
                    if (validate.is_type_opener_directive(name)) return false;
                },
                .dollar, .using_keyword => if (has_name) return false,
                .false_keyword, .identifier, .nil_keyword, .true_keyword => {
                    if (has_name) return false;

                    has_name = true;
                },
                .hash => {
                    if (has_name) return false;

                    is_directive = true;
                },
                .newline => if (cursor.expression_level <= 0) return false,
                else => return false,
            }
        }

        return false;
    }

    pub fn next(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        cursor.step();

        if (cursor.current != .newline) return;
        if (cursor.expression_level > 0) cursor.step();
    }

    pub fn package_lead(cursor: *const Cursor) Lead {
        assert(cursor.previous.kind == null);
        assert(cursor.raw.len == cursor.tokens.len);

        var lead: Lead = .{ .has_comment = false, .has_package = false, .stray = null };

        for (cursor.raw, cursor.tokens) |kind, token| {
            switch (kind) {
                .comment, .comment_block, .comment_tag => lead.has_comment = true,
                .error_token => {},
                .package_keyword => {
                    lead.has_package = true;

                    break;
                },
                else => if (lead.stray == null) {
                    lead.stray = token.span();
                },
            }
        }

        return lead;
    }

    pub fn peek(cursor: *const Cursor, distance: u32) ?Kind {
        assert(distance <= peek_distance_max);
        assert(cursor.position <= cursor.count());

        if (cursor.current == null) return null;
        if (cursor.position == cursor.count()) return null;

        var is_second = cursor.is_second_half;
        var position = cursor.position;

        for (0..distance + 1) |index| {
            const is_halved = is_split(cursor.raw[position]) and !is_second;

            if (is_halved) {
                is_second = true;
            } else {
                is_second = false;
                position = cursor.passed_end(position + 1);
            }

            if (position == cursor.count()) {
                if (index < distance) return null;
                return if (cursor.is_terminated) .newline else null;
            }
        }

        return presented(cursor.raw[position], is_second);
    }

    pub fn raw_kind(cursor: *const Cursor) Kind {
        assert(cursor.current != null);
        assert(cursor.position < cursor.count());

        return cursor.raw[cursor.position];
    }

    pub fn recover(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        const step_count_max = (@as(usize, cursor.count() - cursor.position) + 1) * 2;

        for (0..step_count_max) |_| {
            const kind = cursor.current orelse return;

            if (is_recovery(kind)) {
                if (cursor.may_recover()) return;
            } else if (cursor.at_separator()) {
                return;
            } else {
                assert(kind.is_token());
            }

            cursor.next();
        }
    }

    pub fn report(cursor: *Cursor, tag: Tag) void {
        assert(tag != .none);
        assert(cursor.position <= cursor.count());

        cursor.report_with(&.{ .found = cursor.current, .span = cursor.span(), .tag = tag });
    }

    pub fn report_at(cursor: *Cursor, held: Span, tag: Tag) void {
        assert(tag != .none);
        assert(held.end() <= cursor.source.len);

        cursor.report_with(&.{ .span = held, .tag = tag });
    }

    pub fn report_behind(cursor: *Cursor, tag: Tag) void {
        assert(tag != .none);
        assert(cursor.previous.end <= cursor.source.len);

        cursor.report_at(.{ .length = 0, .offset = cursor.previous.end }, tag);
    }

    pub fn report_expected(cursor: *Cursor, expected: Kind) void {
        assert(expected.is_token());
        assert(cursor.position <= cursor.count());

        cursor.report_with(&.{
            .expected = expected,
            .found = cursor.current,
            .span = cursor.span(),
            .tag = .token_expected,
        });
    }

    pub fn report_line_end(cursor: *Cursor, held: *const LineReport) void {
        assert(held.tag != .none);
        assert(cursor.previous.offset <= cursor.source.len);

        const source = cursor.source;
        const start = cursor.previous.offset;
        const end = std.mem.findScalarPos(u8, source, start, '\n') orelse source.len;

        cursor.report_with(&.{
            .found = held.found,
            .span = .{ .length = 0, .offset = @as(u32, @intCast(end)) -| 1 },
            .tag = held.tag,
        });
    }

    pub fn report_with(cursor: *Cursor, held: *const Report) void {
        assert(held.tag != .none);
        assert(held.span.end() <= cursor.source.len);

        if (cursor.is_muted) return;
        if (cursor.is_reported(held.span.offset)) return;

        const is_end = held.span.offset == cursor.source.len;
        const found = if (is_end) null else held.found;

        cursor.tree.push_diagnostic(.{
            .detail = @backingInt(held.tag),
            .expected = if (held.expected) |kind| kind.to_u16() else null,
            .found = if (found) |kind| kind.to_u16() else null,
            .kind = held.tag.kind(),
            .span = held.span,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (cursor.outcome == .complete) cursor.outcome = .{ .truncated = .diagnostics };
            },
        };
    }

    pub fn skip_newline_before_body(cursor: *Cursor) bool {
        assert(cursor.position <= cursor.count());

        if (cursor.current != .newline) return false;

        switch (cursor.peek(0) orelse return false) {
            .brace_open, .else_keyword, .where_keyword => {},
            else => return false,
        }

        const start = cursor.tokens[cursor.position].offset;
        const end = cursor.tokens[cursor.passed_end(cursor.position + 1)].offset;
        const line_count = std.mem.countScalar(u8, cursor.source[start..end], '\n');

        if (line_count > 1) return false;

        cursor.next();

        return true;
    }

    pub fn span(cursor: *const Cursor) Span {
        assert(cursor.position <= cursor.count());

        if (cursor.position == cursor.count()) return cursor.end_span();

        const token = cursor.tokens[cursor.position];

        if (cursor.is_second_half) {
            return .{ .length = token.length - 1, .offset = token.offset + 1 };
        }

        if (is_split(cursor.raw[cursor.position])) return .{ .length = 1, .offset = token.offset };
        return token.span();
    }

    pub fn stop(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        cursor.current = null;
        cursor.is_muted = true;
        cursor.is_second_half = false;
        cursor.is_terminated = false;
        cursor.outcome = .too_deep;
        cursor.position = cursor.count();
    }

    pub fn text(cursor: *const Cursor) []const u8 {
        assert(cursor.current != null);

        return cursor.span().text(cursor.source);
    }

    fn is_reported(cursor: *const Cursor, offset: u32) bool {
        assert(offset <= cursor.source.len);

        const held = cursor.tree.diagnostics.slice();
        if (held.len == 0) return false;
        return held[held.len - 1].span.offset == offset;
    }

    fn may_recover(cursor: *Cursor) bool {
        assert(cursor.current != null);
        assert(cursor.fix_count <= fix_count_max);

        const offset = cursor.span().offset;

        if (cursor.fix_offset == offset) {
            if (cursor.fix_count == fix_count_max) return false;

            cursor.fix_count += 1;

            return true;
        }

        if (cursor.fix_offset) |held| {
            if (held > offset) return false;
        }

        cursor.fix_count = 0;
        cursor.fix_offset = offset;

        return true;
    }

    fn passed_end(cursor: *const Cursor, start: u32) u32 {
        assert(start <= cursor.count());

        for (cursor.raw[start..], start..) |kind, position| {
            if (!is_passed(kind)) return @intCast(position);
        }

        return cursor.count();
    }

    fn record(cursor: *Cursor) void {
        assert(cursor.current != null);
        assert(cursor.position <= cursor.count());

        if (cursor.is_second_half) return;
        if (cursor.position == cursor.count()) return;

        switch (cursor.raw[cursor.position]) {
            .comment_tag => {
                cursor.events.start(.build_tag);
                cursor.events.token(cursor.position);
                cursor.events.finish();
            },
            .newline => cursor.events.layout(cursor.position),
            else => cursor.events.token(cursor.position),
        }
    }

    fn settle(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());
        assert(!cursor.is_second_half);

        const end = cursor.passed_end(cursor.position);

        for (cursor.position..end) |position| {
            cursor.events.layout(@intCast(position));
        }

        cursor.position = end;

        if (end < cursor.count()) {
            cursor.current = presented(cursor.raw[end], false);
        } else {
            cursor.current = if (cursor.is_terminated) .newline else null;
        }
    }

    fn step(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        const held = cursor.span();

        const kind = cursor.current orelse {
            cursor.report(.file_end);
            cursor.previous = .{ .end = held.end(), .kind = null, .offset = held.offset };

            return;
        };

        cursor.record();
        cursor.previous = .{ .end = held.end(), .kind = kind, .offset = held.offset };

        if (cursor.position == cursor.count()) {
            cursor.current = null;
            cursor.is_terminated = false;

            return;
        }

        const raw = cursor.raw[cursor.position];
        const is_halved = is_split(raw) and !cursor.is_second_half;

        if (is_halved) {
            cursor.current = presented(raw, true);
            cursor.is_second_half = true;

            return;
        }

        cursor.is_second_half = false;
        cursor.position += 1;
        cursor.settle();
    }

    fn token_validate(cursor: *Cursor, token: Token, kind: Kind) void {
        assert(token.end() <= cursor.source.len);
        assert(literal.is_checked(kind));

        var faults: literal.TokenFaults = .init(cursor.source, token, kind);

        for (0..faults.count_max()) |_| {
            const fault = faults.next() orelse break;

            cursor.report_at(fault.span, fault.tag);
        }
    }

    fn tokens_validate(cursor: *Cursor) void {
        assert(cursor.position == 0);
        assert(!cursor.is_muted);

        for (cursor.tokens, cursor.raw) |token, kind| {
            if (literal.is_checked(kind)) cursor.token_validate(token, kind);

            const fault: literal.Fault = switch (kind) {
                .error_token => literal.character_fault(cursor.source, token),
                .float, .number => blk: {
                    if (!literal.is_digitless(token.text(cursor.source))) continue;

                    break :blk .{
                        .span = .{ .length = 0, .offset = token.end() },
                        .tag = .number_digits_missing,
                    };
                },
                else => continue,
            };

            cursor.report_at(fault.span, fault.tag);

            if (fault.tag != .backslash_newline_expected) {
                cursor.is_muted = true;

                return;
            }
        }
    }
};

pub const Options = struct {
    events: *Events,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
};

pub const Previous = struct {
    end: u32,
    kind: ?Kind,
    offset: u32,

    pub fn is_separator(previous: *const Previous) bool {
        assert(previous.offset <= previous.end);

        return switch (previous.kind orelse return false) {
            .newline, .semicolon => true,
            else => false,
        };
    }
};

pub const Lead = struct {
    has_comment: bool,
    has_package: bool,
    stray: ?Span,
};

pub const LineReport = struct {
    found: ?Kind,
    tag: Tag,
};

pub const Report = struct {
    expected: ?Kind = null,
    found: ?Kind = null,
    span: Span,
    tag: Tag,
};

const fix_count_max: u8 = 6;
const peek_distance_max: u32 = 4;

fn is_passed(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .comment, .comment_block, .error_token => true,
        else => false,
    };
}

fn is_recovery(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .break_keyword,
        .continue_keyword,
        .defer_keyword,
        .fallthrough_keyword,
        .for_keyword,
        .foreign_keyword,
        .hash,
        .if_keyword,
        .import_keyword,
        .package_keyword,
        .return_keyword,
        .switch_keyword,
        .using_keyword,
        .when_keyword,
        => true,
        else => false,
    };
}

fn is_split(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .colon_colon, .colon_equal, .directive => true,
        else => false,
    };
}

fn is_statement_open(options: *const Options) bool {
    assert(options.raw.len == options.tokens.len);
    assert(options.source.len <= std.math.maxInt(u32));

    var gap_end: usize = options.source.len;
    var index = options.raw.len;

    while (index > 0) : (index -= 1) {
        const kind = options.raw[index - 1];
        const token = options.tokens[index - 1];
        const gap = options.source[token.end()..gap_end];
        if (std.mem.findScalar(u8, gap, '\\') != null) return false;

        switch (kind) {
            .comment, .comment_block => gap_end = token.offset,
            else => return kind.ends_statement(),
        }
    }

    return false;
}

fn presented(kind: Kind, is_second: bool) Kind {
    assert(kind.is_token());
    if (is_second) assert(is_split(kind));

    return switch (kind) {
        .colon_colon => .colon,
        .colon_equal => if (is_second) .equal else .colon,
        .directive => if (is_second) .identifier else .hash,
        .false_keyword, .nil_keyword, .true_keyword => .identifier,
        else => kind,
    };
}

const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const LiteralErrors = @import("literal.zig").LiteralErrors;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const is_checked = @import("literal.zig").is_checked;
pub const Events = EventsType(Kind);
pub const Tree = TreeType(Kind);

pub const Cursor = struct {
    current: ?Kind,
    end: u32,
    events: *Events,
    follows_colon: bool,
    is_muted: bool,
    outcome: Structure,
    position: u32,
    raw: []const Kind,
    source: []const u8,
    stall_count: u32,
    stall_position: ?u32,
    tokens: []const Token,
    tree: *Tree,

    pub fn init(options: *const Options) Cursor {
        assert(options.source.len <= std.math.maxInt(u32));
        assert(options.tokens.len == options.raw.len);
        assert(options.events.count() == 0);
        assert(options.tree.count() == 0);

        return .{
            .current = null,
            .end = 0,
            .events = options.events,
            .follows_colon = false,
            .is_muted = false,
            .outcome = .complete,
            .position = 0,
            .raw = options.raw,
            .source = options.source,
            .stall_count = 0,
            .stall_position = null,
            .tokens = options.tokens,
            .tree = options.tree,
        };
    }

    pub fn advance(cursor: *Cursor, recovery: Recovery) void {
        assert(cursor.position <= cursor.count());

        for (cursor.position..cursor.raw.len + 1) |_| {
            const kind = cursor.current orelse return;

            if (recovery.holds(kind)) {
                if (cursor.may_recover()) return;
            }

            cursor.next();
        }

        assert(cursor.current == null);
    }

    fn may_recover(cursor: *Cursor) bool {
        assert(cursor.current != null);

        if (cursor.stall_position != cursor.position) {
            cursor.stall_position = cursor.position;
            cursor.stall_count = 0;

            return true;
        }

        if (cursor.stall_count >= stall_count_max) return false;

        cursor.stall_count += 1;

        return true;
    }

    pub fn at_comma(cursor: *Cursor, closer: Kind) bool {
        assert(closer.is_token());
        assert(closer != .comma);

        if (cursor.current == .comma) return true;
        if (cursor.current == closer) return false;

        cursor.report_expected(.comma);

        return true;
    }

    pub fn begin(cursor: *Cursor) void {
        assert(cursor.position == 0);
        assert(cursor.current == null);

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

    pub fn end_here(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        cursor.end = cursor.span_of(cursor.position).offset;

        assert(cursor.end <= cursor.source.len);
    }

    pub fn end_missing(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        const offset = cursor.span_of(cursor.position).offset;

        cursor.end = @min(offset + 1, @as(u32, @intCast(cursor.source.len)));
    }

    pub fn expect(cursor: *Cursor, kind: Kind) void {
        assert(kind.is_token());
        assert(kind != .identifier);

        if (cursor.current == kind) {
            cursor.next();

            return;
        }

        cursor.report_expected(kind);
        cursor.skip();
    }

    pub fn expect_closing(cursor: *Cursor, closer: Kind) u32 {
        assert(closer.is_token());
        assert(cursor.position <= cursor.count());

        if (cursor.current == .newline) {
            cursor.report_expected(.comma);
            cursor.next();
        }

        const position = cursor.position;

        cursor.expect(closer);

        return position;
    }

    pub fn here(cursor: *const Cursor) Checkpoint {
        assert(cursor.position <= cursor.count());

        return .{ .index = cursor.events.count() };
    }

    pub fn leaf(cursor: *Cursor, kind: Kind) void {
        assert(kind.is_node());
        assert(cursor.current != null);

        cursor.events.start(kind);
        cursor.next();
        cursor.events.finish();
    }

    pub fn mute_on_error(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        if (cursor.tree.diagnostics.count() > 0) cursor.is_muted = true;
    }

    pub fn name(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        if (cursor.current == .identifier) {
            cursor.leaf(.ident);

            return;
        }

        _ = cursor.events.checkpoint();

        cursor.report(.expected_identifier);
        cursor.skip();
    }

    pub fn next(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        const kind = cursor.current orelse return;

        if (is_separator(kind)) {
            cursor.events.layout(cursor.position);
        } else {
            cursor.events.token(cursor.position);
        }

        cursor.step(kind);
    }

    pub fn next_token(cursor: *Cursor) void {
        assert(cursor.position < cursor.count());

        const kind = cursor.current.?;

        cursor.events.token(cursor.position);
        cursor.step(kind);
    }

    pub fn peek(cursor: *const Cursor) ?Kind {
        assert(cursor.current != null);
        assert(cursor.position < cursor.count());

        for (cursor.raw[cursor.position + 1 ..]) |kind| {
            if (kind != .comment) return kind;
        }

        return null;
    }

    pub fn recover(cursor: *Cursor, recovery: Recovery) void {
        assert(cursor.position <= cursor.count());

        cursor.advance(recovery);
        cursor.end_here();
    }

    pub fn report(cursor: *Cursor, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());
        assert(cursor.position <= cursor.count());

        cursor.report_with(&.{ .kind = kind, .position = cursor.position });
    }

    pub fn report_at(cursor: *Cursor, position: u32, kind: Diagnostic.Kind) void {
        assert(position <= cursor.count());
        assert(!kind.is_indentation());

        cursor.report_with(&.{ .kind = kind, .position = position });
    }

    pub fn report_expected(cursor: *Cursor, expected: Kind) void {
        assert(expected.is_token());
        assert(cursor.position <= cursor.count());

        cursor.report_with(&.{
            .expected = expected,
            .kind = .unexpected_token,
            .position = cursor.position,
        });
    }

    pub fn report_offset(cursor: *Cursor, offset: u32, kind: Diagnostic.Kind) void {
        assert(offset <= cursor.source.len);
        assert(!kind.is_indentation());

        cursor.push(&.{
            .expected = null,
            .found = null,
            .kind = kind,
            .span = .{ .length = 0, .offset = offset },
        });
    }

    pub fn report_with(cursor: *Cursor, held: *const Report) void {
        assert(held.position <= cursor.count());
        if (held.expected != null) assert(held.kind == .unexpected_token);

        const found = if (held.position < cursor.count()) cursor.raw[held.position] else null;

        cursor.push(&.{
            .expected = if (held.expected) |kind| kind.to_u16() else null,
            .found = if (found) |kind| kind.to_u16() else null,
            .kind = held.kind,
            .span = cursor.span_of(held.position),
        });
    }

    fn push(cursor: *Cursor, diagnostic: *const Diagnostic) void {
        assert(diagnostic.span.offset <= cursor.source.len);
        assert(diagnostic.span.length <= cursor.source.len - diagnostic.span.offset);

        if (cursor.is_muted) return;

        const held = cursor.tree.diagnostics.slice();

        if (diagnostic.span.offset == cursor.source.len) {
            if (held.len > 0) return;
        }

        if (repeats(held, diagnostic)) return;

        cursor.tree.push_diagnostic(diagnostic.*) catch |err| switch (err) {
            error.Truncated => {
                if (cursor.outcome == .complete) cursor.outcome = .{ .truncated = .diagnostics };
            },
        };
    }

    fn settle(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        for (cursor.position..cursor.raw.len) |_| {
            const kind = cursor.raw[cursor.position];

            cursor.validate(kind);

            const is_trivia = switch (kind) {
                .comment => true,
                .newline => cursor.follows_colon,
                else => false,
            };

            if (!is_trivia) {
                cursor.current = kind;

                return;
            }

            cursor.events.layout(cursor.position);
            cursor.position += 1;
        }

        assert(cursor.position == cursor.count());

        cursor.current = null;
    }

    pub fn restart(cursor: *Cursor, start: *const Events.Mark) void {
        assert(cursor.is_muted);
        assert(start.count <= cursor.events.count());

        cursor.events.rewind(start);
        cursor.current = null;
        cursor.end = 0;
        cursor.follows_colon = false;
        cursor.position = 0;
        cursor.stall_count = 0;
        cursor.stall_position = null;
        cursor.begin();
    }

    pub fn skip(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        cursor.end_missing();

        const end = cursor.end;

        cursor.next();
        cursor.end = end;
    }

    fn span_of(cursor: *const Cursor, position: u32) Span {
        assert(position <= cursor.count());

        if (position == cursor.count()) {
            return .{ .length = 0, .offset = @intCast(cursor.source.len) };
        }

        const token = cursor.tokens[position];
        if (token.length > 0) return token.span();
        if (position == 0) return token.span();
        if (cursor.raw[position - 1] != .comment) return token.span();

        const comment = cursor.tokens[position - 1];

        const newline = std.mem.findScalar(u8, comment.text(cursor.source), '\n') orelse {
            return token.span();
        };

        return .{ .length = 1, .offset = comment.offset + @as(u32, @intCast(newline)) };
    }

    fn step(cursor: *Cursor, kind: Kind) void {
        assert(cursor.position < cursor.count());
        assert(cursor.raw[cursor.position] == kind);

        cursor.end = cursor.tokens[cursor.position].end();
        cursor.position += 1;

        if (kind != .error_token) cursor.follows_colon = kind == .colon;

        cursor.settle();
    }

    pub fn stop(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        cursor.current = null;
        cursor.outcome = .too_deep;
        cursor.position = cursor.count();
    }

    pub fn terminate(cursor: *Cursor) void {
        assert(cursor.position <= cursor.count());

        const end = cursor.end;
        defer cursor.end = end;

        const kind = cursor.current orelse {
            cursor.report(.unexpected_token);

            return;
        };

        switch (kind) {
            .brace_close, .paren_close => {},
            .comma => {
                cursor.report(.unexpected_token);
                cursor.next();
            },
            .newline, .semicolon => cursor.next(),
            else => {
                cursor.report(.unexpected_token);
                cursor.advance(.statement);
            },
        }
    }

    fn validate(cursor: *Cursor, kind: Kind) void {
        assert(cursor.position < cursor.count());

        if (kind == .error_token) {
            cursor.push(&.{
                .expected = null,
                .found = null,
                .kind = .invalid_character,
                .span = cursor.tokens[cursor.position].span(),
            });
        }

        if (!is_checked(kind)) return;

        var errors: LiteralErrors = .init(cursor.source, cursor.tokens[cursor.position], kind);

        for (0..errors.count_max()) |_| {
            const held = errors.next() orelse break;

            cursor.push(&.{
                .expected = null,
                .found = if (held.kind.includes_found()) kind.to_u16() else null,
                .kind = held.kind,
                .span = .{ .length = held.length, .offset = held.offset },
            });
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

pub const Report = struct {
    expected: ?Kind = null,
    kind: Diagnostic.Kind,
    position: u32,
};

pub const Recovery = enum {
    declaration,
    expression,
    statement,

    fn holds(recovery: Recovery, kind: Kind) bool {
        assert(kind.is_token());
        assert(kind != .comment);

        return switch (recovery) {
            .declaration => switch (kind) {
                .const_keyword, .import_keyword, .type_keyword, .var_keyword => true,
                else => false,
            },
            .expression => switch (kind) {
                .brace_close,
                .bracket_close,
                .colon,
                .comma,
                .newline,
                .paren_close,
                .semicolon,
                => true,
                else => false,
            },
            .statement => switch (kind) {
                .break_keyword,
                .const_keyword,
                .continue_keyword,
                .defer_keyword,
                .fallthrough_keyword,
                .for_keyword,
                .go_keyword,
                .goto_keyword,
                .if_keyword,
                .return_keyword,
                .select_keyword,
                .switch_keyword,
                .type_keyword,
                .var_keyword,
                => true,
                else => false,
            },
        };
    }
};

const stall_count_max: u32 = 10;

pub fn is_separator(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .newline, .semicolon => true,
        else => false,
    };
}

pub fn repeats(held: []const Diagnostic, diagnostic: *const Diagnostic) bool {
    assert(held.len <= std.math.maxInt(u32));
    assert(diagnostic.span.length <= std.math.maxInt(u32) - diagnostic.span.offset);

    var index = held.len;

    while (index > 0) : (index -= 1) {
        const earlier = &held[index - 1];
        if (earlier.span.offset != diagnostic.span.offset) return false;
        if (std.meta.eql(earlier.*, diagnostic.*)) return true;
    }

    return false;
}

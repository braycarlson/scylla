const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const check_support = @import("check_support.zig");
const escape_module = @import("escape.zig");
const literal = @import("literal.zig");
const hex_fixed = check_support.hex_fixed;
const is_number_follower_keyword = check_support.is_number_follower_keyword;
const octal_escape_at = check_support.octal_escape_at;
const unicode_escape_advance = check_support.unicode_escape_advance;

pub const CheckWarning = struct {
    category: WarningCategory,
    kind: WarningKind,
    line: u32,
    span: Span,
};

const Escape = struct {
    hit: ?EscapeHit,
    width: u32,
};

const EscapeHit = struct {
    index: u32,
    kind: WarningKind,
    width: u32,
};

const EscapeText = struct {
    content: []const u8,
    is_bytes: bool,
    version: PythonVersion,

    fn escape_at(text: *const EscapeText, index: u32) Escape {
        assert(index + 1 < text.content.len);
        assert(text.content[index] == '\\');

        const unknown: EscapeHit = .{ .index = index, .kind = .invalid_escape, .width = 2 };

        switch (text.content[index + 1]) {
            '\n', '\\', '\'', '"', 'a', 'b', 'f', 'n', 'r', 't', 'v' => {
                return .{ .hit = null, .width = 2 };
            },
            '\r' => {
                const is_pair = index + 2 < text.content.len and text.content[index + 2] == '\n';

                return .{ .hit = null, .width = if (is_pair) 3 else 2 };
            },
            '0'...'7' => {
                const octal = octal_escape_at(text.content, index + 1);
                const width = 1 + octal.digits;
                const is_invalid = octal.value > 0o377 and text.version.at_least(.py311);
                if (!is_invalid) return .{ .hit = null, .width = width };

                return .{
                    .hit = .{ .index = index, .kind = .invalid_octal_escape, .width = width },
                    .width = width,
                };
            },
            'x' => {
                const digits = hex_fixed(text.content, .{ .start = index + 2, .width = 2 });

                return .{ .hit = null, .width = if (digits == null) 2 else 4 };
            },
            'u', 'U', 'N' => {
                if (text.is_bytes) return .{ .hit = unknown, .width = 2 };

                return .{ .hit = null, .width = unicode_escape_advance(text.content, index) };
            },
            0x80...0xff => return .{ .hit = null, .width = 2 },
            else => return .{ .hit = unknown, .width = 2 },
        }
    }

    fn escape_first(text: *const EscapeText) ?EscapeHit {
        assert(text.content.len <= std.math.maxInt(u32));

        const length: u32 = @intCast(text.content.len);
        var index: u32 = 0;

        for (0..length) |_| {
            if (index + 1 >= length) return null;

            if (text.content[index] != '\\') {
                index += 1;

                continue;
            }

            const escape = text.escape_at(index);
            if (escape.hit) |hit| return hit;

            index += escape.width;
        }

        return null;
    }
};

const FString = struct {
    decoded_end: u32,
    field_depth: u32,
    is_raw: bool,
    is_skipped: bool,
    start: Span,
    warning_first: u32,
};

const Middle = struct {
    f_string: FString,
    follower: ?u8,
    is_closed: bool,
    offset: u32,
    text: EscapeText,

    fn after(middle: *const Middle, index: u32) ?u8 {
        assert(index < middle.text.content.len);

        const next = index + 1;
        if (next == middle.text.content.len) return middle.follower;

        return middle.text.content[next];
    }

    fn is_doubled(middle: *const Middle, index: u32) bool {
        const content = middle.text.content;

        assert(index <= content.len);

        if (index + 1 >= content.len) return false;

        return content[index + 1] == content[index];
    }
};

const Names = struct {
    index: u32,
    raw: []const Kind,

    fn accept(names: *Names, kind: Kind) bool {
        assert(kind != .comment);
        assert(names.index <= names.raw.len);

        for (names.raw[names.index..], names.index..) |held, index| {
            if (held == .comment) continue;
            if (held != kind) return false;

            names.index = @intCast(index + 1);

            return true;
        }

        return false;
    }
};

const Piece = struct {
    end: u32,
    hit: ?EscapeHit,
    next: u32,
    start: u32,
};

pub const Reach = struct {
    decoded_end: u32,
    fetched_end: u32,
    field_end: u32,

    pub const none: Reach = .{ .decoded_end = 0, .fetched_end = 0, .field_end = 0 };

    pub const whole: Reach = .{
        .decoded_end = std.math.maxInt(u32),
        .fetched_end = std.math.maxInt(u32),
        .field_end = std.math.maxInt(u32),
    };
};

pub const TokenInput = struct {
    raw: []const Kind,
    reach: Reach,
    source: []const u8,
    tokens: []const Token,
    version: PythonVersion,

    fn category(input: *const TokenInput) WarningCategory {
        assert(input.tokens.len == input.raw.len);

        return if (input.is_precise()) .syntax else .deprecation;
    }

    fn f_string_end(input: *const TokenInput, start: u32) u32 {
        assert(start < input.raw.len);
        assert(input.raw[start] == .f_string_start);

        var depth: u32 = 0;

        for (input.raw[start..], start..) |kind, index| {
            switch (kind) {
                .f_string_end => {
                    depth -= 1;
                    if (depth == 0) return input.tokens[index].end();
                },
                .f_string_start => depth += 1,
                else => {},
            }
        }

        return std.math.maxInt(u32);
    }

    fn is_precise(input: *const TokenInput) bool {
        assert(input.source.len <= std.math.maxInt(u32));

        return input.version.at_least(.py312);
    }
};

const TokenScan = struct {
    concatenation: ?Span,
    depth: u32,
    f_strings: [f_string_depth_max]FString,
    input: *const TokenInput,
    is_stopped: bool,
    sink: *WarningSink,

    fn run(scan: *TokenScan) void {
        assert(scan.depth == 0);
        assert(scan.input.tokens.len == scan.input.raw.len);

        for (scan.input.raw, 0..) |kind, index| scan.step(@intCast(index), kind);

        scan.sink.pending_drop();
    }

    fn step(scan: *TokenScan, index: u32, kind: Kind) void {
        assert(scan.depth <= f_string_depth_max);
        assert(kind == scan.input.raw[index]);

        switch (kind) {
            .brace_close => scan.brace(false),
            .brace_open => scan.brace(true),
            .comment => {},
            .f_string_end => scan.f_string_close(index),
            .f_string_middle => scan.f_string_middle(index),
            .f_string_start => scan.f_string_open(index),
            .number_binary,
            .number_complex,
            .number_float,
            .number_hexadecimal,
            .number_integer,
            .number_octal,
            => {
                if (scan.depth == 0) scan.concatenation = null;

                scan.number(index);
            },
            .string_bytes, .string_format, .string_plain => scan.string(index, kind),
            else => if (scan.depth == 0) {
                scan.concatenation = null;
            },
        }
    }

    fn brace(scan: *TokenScan, is_open: bool) void {
        assert(scan.depth <= f_string_depth_max);

        if (scan.depth == 0) {
            scan.concatenation = null;

            return;
        }

        const held = &scan.f_strings[scan.depth - 1];

        if (is_open) held.field_depth += 1 else held.field_depth -|= 1;
    }

    fn brace_report(scan: *TokenScan, middle: *const Middle, index: u32, byte: u8) void {
        assert(byte == '{' or byte == '}');
        assert(middle.text.content[index] == '\\');

        const input = scan.input;

        if (input.is_precise()) {
            const span: Span = .{ .offset = middle.offset + index, .length = 2 };
            if (span.end() > input.reach.fetched_end) return;

            scan.sink.report(.syntax, .invalid_escape, span);
        } else {
            if (byte == '}') return;
            if (middle.offset + index >= middle.f_string.decoded_end) return;

            scan.sink.report(.deprecation, .invalid_escape, middle.f_string.start);
        }
    }

    fn f_string_close(scan: *TokenScan, index: u32) void {
        assert(scan.depth <= f_string_depth_max);
        assert(scan.input.raw[index] == .f_string_end);

        if (scan.depth == 0) return;

        scan.depth -= 1;

        if (!scan.input.is_precise()) return;

        const token = scan.input.tokens[index];

        if (token.end() <= scan.input.reach.decoded_end) {
            const first = scan.f_strings[scan.depth].warning_first;

            scan.sink.pending_settle(.{ .first = first, .line = scan.sink.line_of(token.offset) });
        }
    }

    fn f_string_middle(scan: *TokenScan, index: u32) void {
        assert(scan.depth <= f_string_depth_max);
        assert(scan.input.raw[index] == .f_string_middle);

        if (scan.depth == 0) return;

        const input = scan.input;
        const held = scan.f_strings[scan.depth - 1];
        const token = input.tokens[index];
        const content = token.text(input.source);
        if (held.is_skipped) return;
        if (scan.is_barred(scan.depth - 1, content)) return;

        const middle: Middle = .{
            .f_string = held,
            .follower = scan.follower_of(index),
            .is_closed = index + 1 < input.raw.len and input.raw[index + 1] == .error_token,
            .offset = token.offset,
            .text = .{
                .content = content,
                .is_bytes = false,
                .version = input.version,
            },
        };

        if (held.is_raw) {
            const is_decoded = held.field_depth > 0 and input.version == .py312;
            if (!is_decoded) return;

            return scan.piece_report(&middle, &.{
                .end = token.length,
                .hit = middle.text.escape_first(),
                .next = token.length,
                .start = 0,
            });
        }

        var start: u32 = 0;

        for (0..token.length) |_| {
            if (start >= token.length) break;

            const piece = scan.piece_scan(&middle, start);

            assert(piece.next > start);

            scan.piece_report(&middle, &piece);
            start = piece.next;
        }
    }

    fn f_string_open(scan: *TokenScan, index: u32) void {
        assert(scan.depth <= f_string_depth_max);
        assert(scan.input.raw[index] == .f_string_start);

        if (scan.depth == f_string_depth_max) return;

        const input = scan.input;
        const token = input.tokens[index];
        const prefix = literal.prefix_of(token.text(input.source));
        const is_outer = scan.depth == 0;
        const is_first = is_outer and scan.concatenation == null;
        if (is_first) scan.concatenation = token.span();

        const joins = is_outer and input.version == .py38;

        scan.f_strings[scan.depth] = .{
            .decoded_end = if (is_outer)
                scan.decoded_end_of(index)
            else
                scan.f_strings[scan.depth - 1].decoded_end,
            .field_depth = 0,
            .is_raw = prefix.raw,
            .is_skipped = prefix.template and !input.version.at_least(.py314),
            .start = if (joins) scan.concatenation.? else token.span(),
            .warning_first = scan.sink.list.count(),
        };
        scan.depth += 1;
    }

    fn decoded_end_of(scan: *const TokenScan, index: u32) u32 {
        assert(index < scan.input.raw.len);

        const reach = scan.input.reach;
        if (scan.input.is_precise()) return reach.decoded_end;
        if (reach.decoded_end == std.math.maxInt(u32)) return reach.decoded_end;

        const end = scan.input.f_string_end(index);
        if (end <= reach.decoded_end) return std.math.maxInt(u32);

        assert(end > reach.decoded_end);

        return reach.field_end;
    }

    fn follower_of(scan: *const TokenScan, index: u32) ?u8 {
        const input = scan.input;

        assert(index < input.tokens.len);
        assert(input.raw[index] == .f_string_middle);

        if (index + 1 == input.tokens.len) return null;

        const next = input.tokens[index + 1];
        const is_adjacent = next.offset == input.tokens[index].end() and next.length > 0;
        if (!is_adjacent) return null;

        return switch (input.raw[index + 1]) {
            .brace_close => '}',
            .brace_open => '{',
            else => null,
        };
    }

    fn is_barred(scan: *TokenScan, depth: u32, text: []const u8) bool {
        assert(depth <= scan.depth);
        assert(text.len <= scan.input.source.len);

        if (depth == 0) return false;
        if (scan.input.is_precise()) return false;
        if (std.mem.findScalar(u8, text, '\\') == null) return false;

        scan.is_stopped = true;

        return true;
    }

    fn is_malformed(scan: *TokenScan, text: *const EscapeText) bool {
        assert(!scan.is_stopped);
        assert(text.content.len <= scan.input.source.len);

        if (escape_module.invalid_for(text.content, !text.is_bytes, text.version) == null) {
            return false;
        }

        scan.is_stopped = !scan.input.is_precise();

        return true;
    }

    fn number(scan: *TokenScan, index: u32) void {
        const input = scan.input;

        assert(index < input.tokens.len);

        if (!input.version.at_least(.py310)) return;
        if (index + 1 == input.tokens.len) return;
        if (!is_number_follower_keyword(input.raw[index + 1])) return;

        const span = input.tokens[index].span();
        if (span.end() != input.tokens[index + 1].offset) return;
        if (span.end() > input.reach.fetched_end) return;

        const category: WarningCategory = if (input.version.at_least(.py311))
            .syntax
        else
            .deprecation;

        scan.sink.report(category, .number_followed_by_keyword, span);
    }

    fn piece_report(scan: *TokenScan, middle: *const Middle, piece: *const Piece) void {
        assert(piece.start <= piece.end);
        assert(piece.end <= middle.text.content.len);

        if (scan.is_stopped) return;

        const input = scan.input;
        const held = &middle.f_string;

        const text: EscapeText = .{
            .content = middle.text.content[piece.start..piece.end],
            .is_bytes = false,
            .version = input.version,
        };

        if (scan.is_malformed(&text)) return;

        const hit = piece.hit orelse return;

        if (!input.is_precise()) {
            const is_cut = middle.is_closed and piece.next == middle.text.content.len;
            if (is_cut) return;
            if (middle.offset + piece.end > held.decoded_end) return;

            return scan.sink.report(.deprecation, hit.kind, held.start);
        }

        const in_field = held.field_depth > 0;
        const is_unread = in_field and middle.offset + piece.end > input.reach.decoded_end;
        if (is_unread) return;

        const span: Span = .{ .offset = middle.offset + hit.index, .length = hit.width };
        if (in_field) return scan.sink.report(.syntax, hit.kind, span);

        const start = middle.offset + piece.start;
        const passed: Span = .between(.{ .start = start, .stop = span.offset });

        scan.sink.push(.{
            .category = .syntax,
            .kind = hit.kind,
            .line = line_pending + line_breaks_in(input.source, passed),
            .span = span,
        });
    }

    fn piece_scan(scan: *TokenScan, middle: *const Middle, start: u32) Piece {
        const content = middle.text.content;
        const is_precise = scan.input.is_precise();
        const length: u32 = @intCast(content.len);

        assert(start < length);
        assert(!middle.f_string.is_raw);

        var hit: ?EscapeHit = null;
        var index = start;

        for (start..length) |_| {
            if (index >= length) break;

            const byte = content[index];
            const is_brace = byte == '{' or byte == '}';
            const ends = is_brace and middle.is_doubled(index);

            if (ends) return .{ .end = index + 1, .hit = hit, .next = index + 2, .start = start };

            if (byte != '\\') {
                index += 1;

                continue;
            }

            const follower = middle.after(index) orelse break;
            const is_barrier = follower == '{' or follower == '}';

            if (is_barrier) {
                scan.brace_report(middle, index, follower);

                const is_decoded = !is_precise and hit == null and middle.is_doubled(index + 1);
                if (is_decoded) hit = .{ .index = index, .kind = .invalid_escape, .width = 2 };

                index += 1;

                continue;
            }

            const escape = middle.text.escape_at(index);
            const is_named = is_precise and follower == 'N' and escape.width > 2;

            hit = hit orelse escape.hit;
            index += escape.width;

            if (is_named) return .{ .end = index, .hit = hit, .next = index, .start = start };
        }

        return .{ .end = length, .hit = hit, .next = length, .start = start };
    }

    fn string(scan: *TokenScan, index: u32, kind: Kind) void {
        const input = scan.input;

        assert(index < input.tokens.len);
        assert(input.raw[index] == kind);

        const token = input.tokens[index];
        const text = token.text(input.source);
        if (scan.is_barred(scan.depth, text)) return;

        const is_first = scan.depth == 0 and
            kind != .string_bytes and
            scan.concatenation == null;

        if (is_first) scan.concatenation = token.span();
        if (scan.is_stopped) return;
        if (token.end() > input.reach.decoded_end) return;

        const shape = literal.shape_of(text, 0) orelse return;
        if (shape.prefix.raw) return;

        const is_unsupported = shape.prefix.template and !input.version.at_least(.py314);
        if (is_unsupported) return;

        const held: EscapeText = .{
            .content = shape.content.text(text),
            .is_bytes = shape.prefix.bytes,
            .version = input.version,
        };
        if (scan.is_malformed(&held)) return;

        const hit = held.escape_first() orelse return;

        const span: Span = if (input.is_precise())
            .{ .offset = token.offset + shape.content.offset + hit.index, .length = hit.width }
        else
            token.span();

        scan.sink.report(input.category(), hit.kind, span);
    }
};

pub const WarningCategory = enum {
    deprecation,
    syntax,
};

pub const WarningCompletion = enum {
    complete,
    warnings_full,
};

pub const WarningKind = enum {
    assert_tuple,
    bool_invert,
    finally_break,
    finally_continue,
    finally_return,
    invalid_escape,
    invalid_octal_escape,
    is_literal,
    is_not_literal,
    literal_not_callable,
    literal_not_subscriptable,
    number_followed_by_keyword,
    relative_lazy_import,
    sequence_index_invalid,

    pub fn code(kind: WarningKind) []const u8 {
        assert(@backingInt(kind) <= @backingInt(WarningKind.sequence_index_invalid));

        return switch (kind) {
            .assert_tuple => "python.warning.assert_tuple",
            .bool_invert => "python.warning.bool_invert",
            .finally_break => "python.warning.finally_break",
            .finally_continue => "python.warning.finally_continue",
            .finally_return => "python.warning.finally_return",
            .invalid_escape => "python.warning.invalid_escape",
            .invalid_octal_escape => "python.warning.invalid_octal_escape",
            .is_literal => "python.warning.is_literal",
            .is_not_literal => "python.warning.is_not_literal",
            .literal_not_callable => "python.warning.literal_not_callable",
            .literal_not_subscriptable => "python.warning.literal_not_subscriptable",
            .number_followed_by_keyword => "python.warning.number_followed_by_keyword",
            .relative_lazy_import => "python.warning.relative_lazy_import",
            .sequence_index_invalid => "python.warning.sequence_index_invalid",
        };
    }

    pub fn message(kind: WarningKind) []const u8 {
        assert(@backingInt(kind) <= @backingInt(WarningKind.sequence_index_invalid));

        return switch (kind) {
            .assert_tuple => "assertion is always true, perhaps remove parentheses?",
            .bool_invert => "Bitwise inversion '~' on bool is deprecated",
            .finally_break => "'break' in a 'finally' block",
            .finally_continue => "'continue' in a 'finally' block",
            .finally_return => "'return' in a 'finally' block",
            .invalid_escape => "invalid escape sequence",
            .invalid_octal_escape => "invalid octal escape sequence",
            .is_literal => "\"is\" with a literal. Did you mean \"==\"?",
            .is_not_literal => "\"is not\" with a literal. Did you mean \"!=\"?",
            .literal_not_callable => "literal object is not callable; perhaps you missed a comma?",
            .literal_not_subscriptable => "literal object is not subscriptable; " ++
                "perhaps you missed a comma?",
            .number_followed_by_keyword => "invalid numeric literal",
            .relative_lazy_import => "'from . lazy import' is the same as 'from .lazy import'; " ++
                "did you mean 'lazy from . import'?",
            .sequence_index_invalid => "sequence indices must be integers or slices; " ++
                "perhaps you missed a comma?",
        };
    }

    pub fn stage(kind: WarningKind) WarningStage {
        assert(@backingInt(kind) <= @backingInt(WarningKind.sequence_index_invalid));

        return switch (kind) {
            .assert_tuple,
            .is_literal,
            .is_not_literal,
            .literal_not_callable,
            .literal_not_subscriptable,
            .sequence_index_invalid,
            => .compile,
            .bool_invert, .finally_break, .finally_continue, .finally_return => .preprocess,
            .invalid_escape, .invalid_octal_escape, .number_followed_by_keyword => .token,
            .relative_lazy_import => .parse,
        };
    }
};

pub const WarningStage = enum {
    compile,
    parse,
    preprocess,
    token,
};

pub const WarningSink = struct {
    completion: WarningCompletion,
    line: u32,
    list: *ArrayType(CheckWarning),
    offset: u32,
    source: []const u8,

    pub fn init(source: []const u8, list: *ArrayType(CheckWarning)) WarningSink {
        assert(source.len <= std.math.maxInt(u32));
        assert(list.count() <= list.capacity());

        return .{
            .completion = .complete,
            .line = 1,
            .list = list,
            .offset = 0,
            .source = source,
        };
    }

    pub fn report(
        sink: *WarningSink,
        category: WarningCategory,
        kind: WarningKind,
        span: Span,
    ) void {
        assert(span.end() <= sink.source.len);

        sink.push(.{
            .category = category,
            .kind = kind,
            .line = sink.line_of(span.offset),
            .span = span,
        });
    }

    fn line_of(sink: *WarningSink, offset: u32) u32 {
        assert(offset <= sink.source.len);
        assert(sink.offset <= sink.source.len);

        if (offset >= sink.offset) {
            const passed: Span = .between(.{ .start = sink.offset, .stop = offset });

            sink.line += line_breaks_in(sink.source, passed);
        } else {
            const passed: Span = .between(.{ .start = offset, .stop = sink.offset });

            sink.line -= line_breaks_in(sink.source, passed);
        }

        sink.offset = offset;

        assert(sink.line >= 1);

        return sink.line;
    }

    fn pending_drop(sink: *WarningSink) void {
        const warnings = sink.list.slice();
        var kept: u32 = 0;

        for (warnings) |warning| {
            if (warning.line >= line_pending) continue;

            warnings[kept] = warning;
            kept += 1;
        }

        assert(kept <= warnings.len);

        sink.list.truncate(kept);
    }

    fn pending_settle(sink: *WarningSink, options: struct { first: u32, line: u32 }) void {
        assert(options.first <= sink.list.count());
        assert(options.line < line_pending);

        for (sink.list.slice()[options.first..]) |*warning| {
            if (warning.line >= line_pending) {
                warning.line = warning.line - line_pending + options.line;
            }
        }
    }

    fn push(sink: *WarningSink, warning: CheckWarning) void {
        assert(warning.span.end() <= sink.source.len);
        assert(warning.line >= 1);

        if (sink.list.full()) {
            sink.completion = .warnings_full;

            return;
        }

        sink.list.push(warning);
    }
};

const f_string_depth_max: u32 = 200;
const line_pending: u32 = 1 << 31;

comptime {
    assert(@sizeOf(CheckWarning) <= 16);
    assert(@sizeOf(FString) <= 32);
    assert(std.math.isPowerOfTwo(line_pending));
}

pub fn is_import_parsed(raw: []const Kind, import: u32) bool {
    assert(import < raw.len);
    assert(raw[import] == .import_keyword);

    var names: Names = .{ .index = import + 1, .raw = raw };
    const is_wrapped = names.accept(.paren_open);
    const is_starred = if (is_wrapped) false else names.accept(.star);
    if (is_starred) return true;

    for (0..raw.len) |count| {
        if (!names.accept(.identifier)) {
            return is_wrapped and count > 0 and names.accept(.paren_close);
        }

        const mark = names.index;
        const is_renamed = names.accept(.as_keyword) and names.accept(.identifier);

        if (!is_renamed) names.index = mark;
        if (!names.accept(.comma)) return !is_wrapped or names.accept(.paren_close);
    }

    return false;
}

fn line_breaks_in(source: []const u8, span: Span) u32 {
    assert(span.end() <= source.len);

    var count: u32 = 0;

    for (span.offset..span.end()) |index| {
        const is_break = switch (source[index]) {
            '\n' => true,
            '\r' => index + 1 == source.len or source[index + 1] != '\n',
            else => false,
        };

        if (is_break) count += 1;
    }

    assert(count <= span.length);

    return count;
}

pub fn scan_tokens(input: *const TokenInput, sink: *WarningSink) void {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    var scan: TokenScan = .{
        .concatenation = null,
        .depth = 0,
        .f_strings = undefined,
        .input = input,
        .is_stopped = false,
        .sink = sink,
    };

    scan.run();
}

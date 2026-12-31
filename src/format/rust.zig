const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Edition = @import("../syntax.zig").rust.Edition;
const Engine = @import("rust/engine.zig").Engine;
pub const Kind = @import("../syntax.zig").rust.Kind;
const LineEnding = @import("../text.zig").line_ending.LineEnding;
const Options = @import("print.zig").Options;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const brace = @import("brace.zig");
const byte_order_mark = @import("../text.zig").scan.byte_order_mark;
pub const digest_of = @import("rust/digest.zig").digest_of;
const is_identifier_part = @import("../text.zig").scan.is_identifier_part;
const relined = @import("text.zig").relined;
const root = @import("rust/root.zig");
const walk = @import("walk.zig");

pub const Formatter = struct {
    edition: Edition,
    engine: Engine,
    scratch: Buffer,
    tokens: ArrayType(Token),

    pub const Capacity = struct {
        element_count_max: u32,
        scratch_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        var engine = try Engine.init(gpa, capacity.element_count_max);
        errdefer engine.deinit(gpa);

        var scratch = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer scratch.deinit(gpa);

        const tokens = try ArrayType(Token).init(gpa, capacity.element_count_max);

        return .{ .edition = .default, .engine = engine, .scratch = scratch, .tokens = tokens };
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.scratch.capacity() > 0);
        assert(formatter.tokens.capacity() > 0);

        formatter.tokens.deinit(gpa);
        formatter.scratch.deinit(gpa);
        formatter.engine.deinit(gpa);
        formatter.* = undefined;
    }

    pub fn format(
        formatter: *Formatter,
        input: *const Input,
        out: *Buffer,
    ) BraceFormatterError!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        try validated(input);

        formatter.engine.parser.options.rust_edition = formatter.edition;

        formatter.formatted_push(input, out) catch |failure| switch (failure) {
            error.Overflow => {
                out.clear();

                return error.OutputExhausted;
            },
        };

        assert(out.count() <= out.capacity());
    }

    fn formatted_push(
        formatter: *Formatter,
        input: *const Input,
        out: *Buffer,
    ) error{Overflow}!void {
        const engine = &formatter.engine;

        assert(input.source.len <= std.math.maxInt(u32));

        for ([_]bool{ false, true }) |guarded| {
            const held = try formatter.normalized(input);

            engine.guarded = guarded;

            out.clear();

            const attempt = root.format(engine, &held) catch |failure| switch (failure) {
                error.Exhausted => return error.Overflow,
                error.Pending, error.Unfit => unreachable,
            };

            const first = attempt.text orelse break;
            const text = try formatter.stabilized(&held, first, out);

            if (text.len > 0) {
                out.clear();

                return text_push(input, text, out);
            }
        }

        out.clear();

        return out.push(input.source);
    }

    fn normalized(formatter: *Formatter, input: *const Input) error{Overflow}!root.Input {
        const source = input.source;
        const marked = std.mem.startsWith(u8, source, byte_order_mark);
        const returned = std.mem.find(u8, source, "\r\n") != null;

        var held: root.Input = .{
            .limits = .{
                .hard_tabs = input.options.tabs,
                .width_max = @min(input.options.line_width, line_width_max),
                .tab_spaces = @min(input.options.indent_width, indent_width_max),
            },
            .nodes = input.tree.slice(),
            .raw = input.raw,
            .source = source,
            .tokens = input.tokens,
        };

        const settled = !marked and !returned;

        assert(held.limits.width_max > 0);

        if (settled) return held;

        const scratch = &formatter.scratch;
        var position: u32 = if (marked) byte_order_mark.len else 0;

        formatter.tokens.clear();
        scratch.clear();

        for (input.tokens) |token| {
            position = try returns_dropped(
                source,
                .{ .end = token.offset, .first = position },
                scratch,
            );

            const offset = scratch.count();

            position = try returns_dropped(
                source,
                .{ .end = token.offset + token.length, .first = position },
                scratch,
            );

            var moved = token;

            moved.length = scratch.count() - offset;
            moved.offset = offset;

            try formatter.tokens.pushed(moved);
        }

        position = try returns_dropped(
            source,
            .{ .end = @intCast(source.len), .first = position },
            scratch,
        );

        assert(position == source.len);

        held.source = scratch.const_slice();
        held.tokens = formatter.tokens.const_slice();

        return held;
    }

    pub fn range(
        formatter: *Formatter,
        input: *const Input,
        lines: walk.LineRange,
        out: *Buffer,
    ) BraceFormatterError!Span {
        assert(lines.first <= lines.last);
        assert(input.tokens.len == input.raw.len);

        try formatter.format(input, out);

        return brace.span_of(out.const_slice(), lines) orelse error.SourceInvalid;
    }

    fn stabilized(
        formatter: *Formatter,
        held: *const root.Input,
        first: []const u8,
        out: *Buffer,
    ) error{Overflow}![]const u8 {
        assert(first.len > 0);
        assert(out.count() == 0);

        const engine = &formatter.engine;
        const scratch = &formatter.scratch;
        if (std.mem.eql(u8, held.source, first)) return first;

        try out.push(first);

        const digest = digest_of(held.source, held.tokens, held.raw);
        var before = out.const_slice();
        var seen: [round_count_max + 1]u64 = @splat(hash_of(held.source));

        seen[0] = hash_of(first);

        for (1..seen.len) |round| {
            const result = root.reformat(engine, before, held.limits, digest);

            const text = result catch |failure| switch (failure) {
                error.Broken => return "",
                error.Exhausted => break,
            };

            const hash = hash_of(text);

            if (std.mem.findScalar(u64, &seen, hash) != null) return text;

            seen[round] = hash;

            scratch.clear();

            scratch.push(text) catch |failure| switch (failure) {
                error.Overflow => break,
            };

            before = scratch.const_slice();
        }

        engine.clear();

        return engine.arena.copied(out.const_slice()) catch error.Overflow;
    }
};

pub const Input = struct {
    line_ending: LineEnding = .line_feed,
    options: Options,
    outcome: Structure,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

const indent_width_max: u32 = 1 << 8;
pub const line_width_default: u32 = 100;
const line_width_max: u32 = 1 << 20;
const round_count_max: u32 = 4;

fn hash_of(text: []const u8) u64 {
    assert(text.len <= std.math.maxInt(u32));

    return std.hash.Wyhash.hash(0, text);
}

fn returns_dropped(
    source: []const u8,
    bounds: struct { end: u32, first: u32 },
    out: *Buffer,
) error{Overflow}!u32 {
    assert(bounds.first <= bounds.end);
    assert(bounds.end <= source.len);

    var position = bounds.first;

    for (bounds.first..bounds.end + 1) |_| {
        const found = std.mem.findScalarPos(u8, source[0..bounds.end], position, '\r') orelse break;
        const paired = found + 1 < source.len and source[found + 1] == '\n';

        try out.push(source[position..found]);

        if (!paired) try out.push_byte('\r');

        position = @intCast(found + 1);
    }

    try out.push(source[position..bounds.end]);

    return bounds.end;
}

fn text_push(input: *const Input, text: []const u8, out: *Buffer) error{Overflow}!void {
    assert(out.count() == 0);
    assert(text.len > 0);

    if (std.mem.startsWith(u8, input.source, byte_order_mark)) try out.push(byte_order_mark);

    return relined(out, text, input.line_ending);
}

fn unclosed(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    for (input.tokens) |token| {
        const held = if (token.kind == .string) unsuffixed(input.source, token) else token;
        if (!brace.closed(input.source, &.{held}, .{ .nests = true, .raw = true })) return true;
    }

    return false;
}

fn unsuffixed(source: []const u8, token: Token) Token {
    assert(token.kind == .string);
    assert(token.length > 0);
    assert(source.len <= std.math.maxInt(u32));

    const text = token.text(source);
    var length = token.length;

    while (length > 1) : (length -= 1) {
        const byte = text[length - 1];

        if (byte < 0x80) {
            if (!is_identifier_part(byte)) break;
        }
    }

    assert(length > 0);
    assert(length <= token.length);

    return .{ .offset = token.offset, .length = length, .kind = token.kind, .code = token.code };
}

fn validated(input: *const Input) BraceFormatterError!void {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    if (input.outcome != .complete) return error.SourceInvalid;
    if (input.tree.diagnostic_slice().len > 0) return error.SourceInvalid;

    for (input.raw) |kind| {
        if (kind == .error_token) return error.SourceInvalid;
    }

    for (input.tree.slice()) |node| {
        if (node.kind == .error_node) return error.SourceInvalid;
    }

    if (unclosed(input)) return error.SourceInvalid;

    return switch (brace.balance(input.source, input.tokens)) {
        .balanced => {},
        .too_deep => error.DepthExceeded,
        .unbalanced => error.SourceInvalid,
    };
}

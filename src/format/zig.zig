const std = @import("std");
const assert = std.debug.assert;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
pub const Kind = @import("../syntax.zig").zig.Kind;
const Options = @import("print.zig").Options;
const Renderer = @import("zig/render.zig").Renderer;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const brace = @import("brace.zig");
const walk = @import("walk.zig");

pub const Formatter = struct {
    renderer: Renderer,

    pub const Capacity = struct {
        element_count_max: u32,
        scratch_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        const renderer = try Renderer.init(gpa, capacity.element_count_max);

        return .{ .renderer = renderer };
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.renderer.steps.capacity() > 0);
        assert(formatter.renderer.widths.capacity() > 0);

        formatter.renderer.deinit(gpa);
        formatter.* = undefined;
    }

    pub fn format(
        formatter: *Formatter,
        input: *const Input,
        out: *Buffer,
    ) BraceFormatterError!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        out.clear();
        try validated(input);

        formatter.renderer.render(input, out) catch |failure| switch (failure) {
            error.Overflow => {
                out.clear();

                return error.OutputExhausted;
            },
        };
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
};

pub const Input = struct {
    options: Options,
    outcome: Structure,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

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

    if (!brace.closed(input.source, input.tokens, .{ .nests = false, .raw = false })) {
        return error.SourceInvalid;
    }

    return switch (brace.balance(input.source, input.tokens)) {
        .balanced => {},
        .too_deep => error.DepthExceeded,
        .unbalanced => error.SourceInvalid,
    };
}

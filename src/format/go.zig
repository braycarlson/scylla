const std = @import("std");
const assert = std.debug.assert;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Build = @import("go/build.zig").Build;
pub const Kind = @import("../syntax.zig").go.Kind;
const Layout = @import("go/layout.zig").Layout;
const LayoutError = @import("go/layout.zig").Error;
const Nodes = @import("go/nodes.zig").Nodes;
const Options = @import("print.zig").Options;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Tabwriter = @import("go/tabwriter.zig").Tabwriter;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const brace = @import("brace.zig");
const build = @import("go/build.zig");
const walk = @import("walk.zig");

pub const Formatter = struct {
    build: Build,
    layout: Layout,
    staged: Buffer,
    tabwriter: Tabwriter,

    pub const Capacity = Layout.Capacity;

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        var formatter: Formatter = undefined;

        formatter.build = try .init(gpa);
        errdefer formatter.build.deinit(gpa);

        try formatter.layout.init(gpa, capacity);
        errdefer formatter.layout.deinit(gpa);

        formatter.staged = try .init(gpa, capacity.scratch_bytes_max);
        errdefer formatter.staged.deinit(gpa);

        formatter.tabwriter = try .init(gpa, .{
            .cell_count_max = capacity.element_count_max *| cells_per_element_max,
            .scratch_bytes_max = capacity.scratch_bytes_max,
        });

        assert(formatter.staged.capacity() == capacity.scratch_bytes_max);

        return formatter;
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.staged.capacity() > 0);

        formatter.tabwriter.deinit(gpa);
        formatter.staged.deinit(gpa);
        formatter.layout.deinit(gpa);
        formatter.build.deinit(gpa);
        formatter.* = undefined;
    }

    pub fn format(
        formatter: *Formatter,
        input: *const Input,
        out: *Buffer,
    ) BraceFormatterError!void {
        assert(input.tokens.len == input.raw.len);

        out.clear();
        try validated(input);

        const nodes: Nodes = .{
            .kinds = input.raw,
            .source = input.source,
            .tokens = input.tokens,
            .tree = input.tree,
        };

        formatter.write(&nodes, out) catch |err| {
            out.clear();

            return switch (err) {
                error.Overflow => error.OutputExhausted,
                error.SourceInvalid => error.SourceInvalid,
            };
        };
    }

    pub fn range(
        formatter: *Formatter,
        input: *const Input,
        lines: walk.LineRange,
        out: *Buffer,
    ) BraceFormatterError!Span {
        assert(lines.first <= lines.last);

        try formatter.format(input, out);

        return brace.span_of(out.const_slice(), lines) orelse error.SourceInvalid;
    }

    fn write(formatter: *Formatter, nodes: *const Nodes, out: *Buffer) LayoutError!void {
        assert(out.empty());

        try formatter.layout.print(nodes);

        const printer = &formatter.layout.printer;
        if (printer.is_directive_invalid) return error.SourceInvalid;

        const goes = printer.go_build.const_slice();
        const plus = printer.plus_build.const_slice();

        if (goes.len + plus.len == 0) {
            return formatter.tabwriter.write(printer.output.const_slice(), out);
        }

        const marked: build.Marked = .{
            .goes = goes,
            .output = printer.output.const_slice(),
            .plus = plus,
        };

        formatter.staged.clear();
        try build.fix(&formatter.build, &marked, &formatter.staged);
        try formatter.tabwriter.write(formatter.staged.const_slice(), out);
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

const cells_per_element_max = 4;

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

    if (!brace.closed(input.source, input.tokens, .{ .nests = false, .raw = true })) {
        return error.SourceInvalid;
    }

    return switch (brace.balance(input.source, input.tokens)) {
        .balanced => {},
        .too_deep => error.DepthExceeded,
        .unbalanced => error.SourceInvalid,
    };
}

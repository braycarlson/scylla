const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Builder = @import("odin/build.zig").Builder;
const Import = @import("odin/file.zig").Import;
pub const Kind = @import("../syntax.zig").odin.Kind;
const LineEnding = @import("../text.zig").line_ending.LineEnding;
const Machine = @import("odin/build.zig").Machine;
const Nodes = @import("odin/nodes.zig").Nodes;
const Options = @import("print.zig").Options;
const Printer = @import("odin/document.zig").Printer;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const brace = @import("brace.zig");
const document = @import("odin/file.zig").document;
const relined = @import("text.zig").relined;
const walk = @import("walk.zig");

pub const Formatter = struct {
    imports: ArrayType(Import),
    machine: Machine,
    printer: Printer,
    staged: Buffer,

    pub const Capacity = struct {
        element_count_max: u32,
        scratch_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        var imports: ArrayType(Import) = try .init(gpa, capacity.element_count_max);
        errdefer imports.deinit(gpa);

        var machine: Machine = try .init(gpa, capacity.element_count_max);
        errdefer machine.deinit(gpa);

        var printer: Printer = try .init(gpa, capacity.element_count_max);
        errdefer printer.deinit(gpa);

        const staged: Buffer = try .init(gpa, capacity.scratch_bytes_max);

        return .{ .imports = imports, .machine = machine, .printer = printer, .staged = staged };
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.imports.capacity() > 0);

        formatter.staged.deinit(gpa);
        formatter.printer.deinit(gpa);
        formatter.machine.deinit(gpa);
        formatter.imports.deinit(gpa);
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

        formatter.print(input, out) catch {
            out.clear();

            return error.OutputExhausted;
        };

        assert(out.count() <= out.capacity());
    }

    fn print(formatter: *Formatter, input: *const Input, out: *Buffer) error{Overflow}!void {
        assert(input.outcome == .complete);
        assert(out.empty());

        const machine = &formatter.machine;

        try machine.lines.fill(input.source);

        try machine.comments.fill(
            &.{ .kinds = input.raw, .source = input.source, .tokens = input.tokens },
            &machine.lines,
        );

        try machine.clear();

        const nodes: Nodes = .{
            .kinds = input.raw,
            .source = input.source,
            .tokens = input.tokens,
            .tree = input.tree,
        };

        var builder: Builder = .{ .machine = machine, .nodes = &nodes };
        const root = try document(&builder, &formatter.imports);

        formatter.staged.clear();

        try formatter.printer.print(
            &machine.documents,
            .{
                .indent_width = input.options.indent_width,
                .root = root,
                .tabs = input.options.tabs,
                .width = input.options.line_width,
            },
            &formatter.staged,
        );

        try relined(out, formatter.staged.const_slice(), input.line_ending);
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
    line_ending: LineEnding = .line_feed,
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

    if (input.outcome == .too_deep) return error.DepthExceeded;
    if (input.outcome != .complete) return error.SourceInvalid;
    if (input.tree.diagnostic_slice().len > 0) return error.SourceInvalid;

    for (input.raw) |kind| {
        if (kind == .error_token) return error.SourceInvalid;
    }

    for (input.tree.slice()) |node| {
        if (node.kind == .error_node) return error.SourceInvalid;
        if (node.kind == .asm_template) return error.SourceInvalid;
    }

    if (!brace.closed(input.source, input.tokens, .{ .nests = true, .raw = true })) {
        return error.SourceInvalid;
    }

    return switch (brace.balance(input.source, input.tokens)) {
        .balanced => {},
        .too_deep => error.DepthExceeded,
        .unbalanced => error.SourceInvalid,
    };
}

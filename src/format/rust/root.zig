const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Engine = @import("engine.zig").Engine;
const Failure = @import("engine.zig").Failure;
const Kind = @import("unit.zig").Kind;
const Limits = @import("shape.zig").Config.Limits;
const Node = @import("unit.zig").Node;
const Query = @import("engine.zig").Query;
const Token = @import("../../syntax.zig").Token;
const attribute = @import("attribute.zig");
const bounds = @import("bounds.zig");
const chain = @import("chain.zig");
const control = @import("control.zig");
const definition = @import("definition.zig");
const digest_of = @import("digest.zig").digest_of;
const divided = @import("split.zig").divided;
const expression = @import("expression.zig");
const function = @import("function.zig");
const generics = @import("generics.zig");
const group = @import("group.zig");
const has_skip = @import("attribute.zig").has_skip;
const implementation = @import("implementation.zig");
const import = @import("import.zig");
const item = @import("item.zig");
const macro = @import("macro.zig");
const match = @import("match.zig");
const parameter = @import("parameter.zig");
const pattern = @import("pattern.zig");
const reparsed = @import("snippet.zig").reparsed;
const structure = @import("structure.zig");
const types = @import("types.zig");
const visitor = @import("visitor.zig");

pub const Input = struct {
    limits: Limits,
    nodes: []const Node,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
};

pub fn dispatch(engine: *Engine, query: *const Query) Failure![]const u8 {
    const context: Context = .of(engine, query);
    const node = query.node;
    const shape = query.shape;
    const flags = query.flags;
    const value = query.value;

    assert(shape.valid());

    return switch (query.task) {
        .arm => match.arm_rewrite(&context, node, shape),
        .block => visitor.block(&context, node, shape.indent, .{
            .choice = flags.choice,
            .inner = value == 1,
        }),
        .bound => bounds.bound_rewrite(&context, node, shape),
        .bounds => switch (value) {
            implementation.bounds_alias => {
                return implementation.alias_bounds_rewrite(&context, node, shape);
            },
            item.bounds_opaque => item.opaque_rewrite(&context, node, shape),
            else => bounds.rewrite(&context, node, shape, true),
        },
        .chain_item => chain.rewrite_call(&context, node, shape),
        .choice => control.rewrite(&context, node, shape, .{ .nested = true, .single = false }),
        .closure_body => visitor.wrapped(&context, node, shape.indent),
        .definition => definition.rewrite(&context, node, shape),
        .expression => expression.rewrite(&context, node, shape, flags.subexpression),
        .field => switch (context.kind(node)) {
            .field_pat => pattern.field_rewrite(&context, node, shape),
            .field_value => expression.field_rewrite(&context, node, shape),
            else => structure.field_rewrite(&context, node, shape),
        },
        .file => visitor.file(&context),
        .generic => generics.rewrite(&context, node, shape),
        .group => switch (group.kind_of(context.unit, node)) {
            .use => import.rewrite_group(&context, .{ .count = value, .first = node }, shape),
            else => group.rewrite(&context, .{ .count = value, .first = node }, shape),
        },
        .item => item.rewrite(&context, node, shape),
        .macro => macro.rewrite(&context, node, shape, @fromBackingInt(value)),
        .meta => attribute.meta_rewrite(&context, node, shape),
        .parameter => parameter.rewrite(&context, node, shape),
        .parse, .tool => unreachable,
        .pattern => pattern.rewrite(&context, node, shape),
        .predicate => bounds.predicate_rewrite(&context, node, shape),
        .rule => definition.rule_rewrite(&context, shape, .{ .node = node, .value = value }),
        .signature => function.rewrite(&context, node, shape),
        .type => types.rewrite(&context, node, shape),
        .use_tree => import.rewrite(&context, node, shape, true),
        .variant => structure.variant_rewrite(&context, shape, .{ .node = node, .width = value }),
        .visit => switch (value) {
            1 => visitor.item(&context, node, shape.indent),
            else => visitor.body(&context, node, shape.indent),
        },
    };
}

pub fn format(engine: *Engine, input: *const Input) Failure!Attempt {
    assert(input.nodes.len > 0);
    assert(input.raw.len == input.tokens.len);

    engine.clear();

    return written(engine, input);
}

pub fn reformat(
    engine: *Engine,
    text: []const u8,
    limits: Limits,
    digest: u64,
) error{ Broken, Exhausted }![]const u8 {
    assert(text.len > 0);
    assert(limits.width_max > 0);

    engine.clear();

    const syntax = try reparsed(engine, text);
    if (digest_of(text, syntax.tokens, syntax.raw) != digest) return error.Broken;

    const attempt = written(engine, &.{
        .limits = limits,
        .nodes = syntax.nodes,
        .raw = syntax.raw,
        .source = text,
        .tokens = syntax.tokens,
    }) catch |failure| switch (failure) {
        error.Exhausted => return error.Exhausted,
        error.Pending, error.Unfit => unreachable,
    };

    return attempt.text orelse text;
}

fn written(engine: *Engine, input: *const Input) Failure!Attempt {
    assert(input.nodes.len > 0);
    assert(engine.units.count() == 0);

    const syntax = try divided(engine, &.{
        .nodes = input.nodes,
        .raw = input.raw,
        .tokens = input.tokens,
    });

    if (syntax.has_attribute_dangling()) return .{ .text = null };

    const comments = try engine.comments_gather(syntax.raw);
    const attributes = try engine.attributes_gather(syntax.nodes);

    engine.units.push(.{
        .attributes = attributes,
        .comments = comments,
        .config = .init(input.limits),
        .definition = false,
        .entry = 0,
        .failed = false,
        .nodes = syntax.nodes,
        .origin = null,
        .raw = syntax.raw,
        .refusal = null,
        .skips = std.mem.find(u8, input.source, "rustfmt") != null,
        .source = input.source,
        .tokens = syntax.tokens,
    });

    const unit = &engine.units.slice()[0];
    if (has_skip(unit, unit.attributes_inner(0))) return .{ .text = null };

    const text = try engine.run(
        &.{
            .flags = .{},
            .node = 0,
            .shape = .legacy(input.limits.width_max, .empty),
            .task = .file,
            .unit = 0,
            .value = 0,
        },
        dispatch,
    );

    return .{ .text = text };
}

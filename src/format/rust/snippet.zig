const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Config = @import("shape.zig").Config;
const Context = @import("context.zig").Context;
const Engine = @import("engine.zig").Engine;
const Front = @import("../../syntax.zig").front.Front;
const Kind = @import("unit.zig").Kind;
const Node = @import("unit.zig").Node;
const Query = @import("engine.zig").Query;
const Range = @import("unit.zig").Range;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const Stop = @import("engine.zig").Stop;
const Syntax = @import("store.zig").Syntax;
const Token = @import("../../syntax.zig").Token;
const Unit = @import("unit.zig").Unit;
const digest_of = @import("digest.zig").digest_of;
const divided = @import("split.zig").divided;
const syntax_of = @import("../../syntax.zig").front.syntax_of;

pub const Parsed = struct {
    stopped: bool,
    unit: ?u32,
};

pub const Parser = struct {
    front: *Front,
    options: Front.Options,
    scratch: *Front.Scratch,

    pub fn init(gpa: std.mem.Allocator, element_count_max: u32) std.mem.Allocator.Error!Parser {
        assert(element_count_max > 0);

        const token_count_max = @max(element_count_max / 8, token_count_min);

        const capacity: Front.Capacity = .{
            .diagnostic_count_max = diagnostic_count_max,
            .event_count_max = @max(element_count_max, token_count_min),
            .node_count_max = token_count_max,
            .semantic = null,
            .tag_count_max = diagnostic_count_max,
            .token_count_max = token_count_max,
        };

        const front = try StaticAllocator.create(Front, gpa);
        errdefer StaticAllocator.destroy(Front, gpa, front);

        try front.init(gpa, &capacity, .rust);
        errdefer front.deinit(gpa);

        const scratch = try StaticAllocator.create(Front.Scratch, gpa);
        errdefer StaticAllocator.destroy(Front.Scratch, gpa, scratch);

        try scratch.init(gpa, &capacity, .initOne(.rust));

        return .{ .front = front, .options = .{}, .scratch = scratch };
    }

    pub fn deinit(parser: *Parser, gpa: std.mem.Allocator) void {
        assert(parser.front.language == .rust);

        parser.scratch.deinit(gpa);
        StaticAllocator.destroy(Front.Scratch, gpa, parser.scratch);
        parser.front.deinit(gpa);
        StaticAllocator.destroy(Front, gpa, parser.front);
        parser.* = undefined;
    }
};

pub const Shell = enum(u32) {
    array,
    file,
    lazy,
    pattern,
    type,

    fn depth(shell: Shell) u32 {
        return switch (shell) {
            .array => 2,
            .file, .lazy, .type => 0,
            .pattern => 1,
        };
    }

    fn prefix(shell: Shell) []const u8 {
        return switch (shell) {
            .array => "fn f(){[",
            .file, .lazy => "",
            .pattern => "fn f(){let ",
            .type => "type X=",
        };
    }

    fn suffix(shell: Shell) []const u8 {
        return switch (shell) {
            .array => "]}",
            .file, .lazy => "",
            .pattern => " =x;}",
            .type => ";",
        };
    }

    fn terminator(shell: Shell) ?Kind {
        return switch (shell) {
            .array => .bracket_close,
            .file, .lazy => null,
            .pattern => .equal,
            .type => .semicolon,
        };
    }
};

const Mapping = struct {
    end: u32,
    prefix: u32,
    start: u32,

    fn token(mapping: *const Mapping, held: Token) Token {
        assert(held.length <= std.math.maxInt(u32) - held.offset);
        assert(mapping.start <= mapping.end);

        var moved = held;
        const from = held.offset -| mapping.prefix + mapping.start;

        if (held.offset < mapping.prefix) {
            moved.offset = mapping.start;
            moved.length = 0;
        } else if (from + held.length > mapping.end) {
            moved.offset = mapping.end;
            moved.length = 0;
        } else {
            moved.offset = from;
        }

        return moved;
    }
};

const diagnostic_count_max: u32 = 1 << 8;
const token_count_min: u32 = 1 << 8;

pub fn body_parsed(
    context: *const Context,
    options: struct { node: u32, value: u32 },
    source: []const u8,
    config: *const Config,
) Stop!Parsed {
    assert(source.len <= std.math.maxInt(u32));
    assert(config.valid());
    assert(options.node < context.unit.nodes.len);

    const engine = context.engine;
    const query = query_of(context, .{ .node = options.node, .value = options.value }, .file);

    if (engine.find(&query)) |entry| {
        return .{ .stopped = false, .unit = if (entry.text == null) null else entry.value };
    }

    const text = if (engine.arena.holds(source)) source else try engine.arena.copied(source);
    const syntax = try parse(engine, text);
    const refused = syntax.nodes.len == 0 or engine.units.full();

    if (refused) {
        try engine.answer(&query, .refused, 0);

        return .{ .stopped = false, .unit = null };
    }

    engine.keep();

    const mapping: Mapping = .{ .end = @intCast(text.len), .prefix = 0, .start = 0 };

    const index = try unit_push(engine, &syntax, &mapping, &.{
        .attributes = &.{},
        .comments = &.{},
        .config = config.*,
        .definition = true,
        .entry = 0,
        .failed = false,
        .nodes = &.{},
        .origin = null,
        .raw = &.{},
        .refusal = null,
        .skips = std.mem.find(u8, text, "rustfmt") != null,
        .source = text,
        .tokens = &.{},
    });

    try engine.answer(&query, .{ .text = "" }, index);

    return .{ .stopped = false, .unit = index };
}

fn child_push(
    context: *const Context,
    syntax: *const Syntax,
    mapping: *const Mapping,
    options: struct { entry: u32, node: u32 },
) Stop!u32 {
    const unit = context.unit;

    assert(options.entry < syntax.nodes.len);
    assert(options.node < unit.nodes.len);

    return unit_push(context.engine, syntax, mapping, &.{
        .attributes = &.{},
        .comments = &.{},
        .config = unit.config,
        .definition = unit.definition,
        .entry = options.entry,
        .failed = false,
        .nodes = &.{},
        .origin = .{ .node = options.node, .unit = context.index },
        .raw = &.{},
        .refusal = null,
        .skips = unit.skips,
        .source = unit.source,
        .tokens = &.{},
    });
}

fn entry_of(syntax: *const Syntax, shell: Shell) ?u32 {
    const prefix = shell.prefix();

    assert(syntax.nodes.len > 0);

    switch (shell) {
        .array, .pattern, .type => {},
        .file, .lazy => return 0,
    }

    const last = syntax.raw.len - @intFromBool(shell == .array);

    const entry: ?u32 = for (syntax.nodes, 0..) |*node, index| {
        const held = switch (shell) {
            .array => node.kind == .expr_array or node.kind == .expr_repeat,
            .file, .lazy => unreachable,
            .pattern => syntax.tokens[node.token_start].offset == prefix.len and
                node.kind.is_node() and is_whole(syntax, node, .equal),
            .type => syntax.tokens[node.token_start].offset == prefix.len and
                node.kind.is_type() and is_whole(syntax, node, .semicolon),
        };

        if (!held) continue;

        const cut = shell == .array and node.token_end != last;

        break if (cut) null else @intCast(index);
    } else null;

    if (entry) |held| assert(held < syntax.nodes.len);

    return entry;
}

fn is_stopped(engine: *const Engine, shell: Shell) bool {
    const terminator = shell.terminator() orelse return false;
    const front = engine.parser.front;
    const diagnostics = front.diagnostics();

    assert(diagnostics.len > 0);

    var first = &diagnostics[0];

    for (diagnostics) |*diagnostic| {
        if (diagnostic.span.offset < first.span.offset) first = diagnostic;
    }

    if (first.kind != .unexpected_token) return false;
    if (first.expected_kind(Kind) != terminator) return false;

    const syntax = syntax_of(front, Kind).?;
    var depth: u32 = 0;
    var end: u32 = 0;

    for (syntax.kinds, syntax.tokens, 0..) |kind, token, index| {
        if (token.offset < "fn f()".len) continue;
        if (token.offset >= first.span.offset) break;
        if (kind == .comment) continue;

        end = @intCast(index + 1);

        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            else => {},
        }
    }

    if (depth != shell.depth()) return false;

    return for (syntax.tree.slice()) |*node| {
        if (node.token_end != end) continue;
        if (node.kind != .attribute) break true;
    } else false;
}

fn is_whole(syntax: *const Syntax, node: *const Node, terminator: Kind) bool {
    assert(terminator.is_token());

    const suffix = if (terminator == .equal) syntax.raw.len - 4 else syntax.raw.len - 1;

    return for (node.token_end..suffix + 1) |at| {
        if (syntax.raw[at] == .comment) continue;

        break at == suffix;
    } else false;
}

pub fn matches(engine: *Engine, text: []const u8, digest: u64) Stop!bool {
    assert(text.len <= std.math.maxInt(u32));

    const syntax = try parse(engine, text);
    if (syntax.nodes.len == 0) return false;

    return digest_of(text, syntax.tokens, syntax.raw) == digest;
}

fn parse(engine: *Engine, text: []const u8) Stop!Syntax {
    const parser = &engine.parser;
    const none: Syntax = .{ .nodes = &.{}, .raw = &.{}, .tokens = &.{} };

    assert(text.len <= std.math.maxInt(u32));

    engine.budget.spent += text.len;

    parser.front.parse(parser.scratch, .of(.rust), text, &parser.options) catch |failure| {
        switch (failure) {
            error.BindingsExhausted,
            error.ChecksExhausted,
            error.DepthExceeded,
            error.DiagnosticsExhausted,
            error.EventsExhausted,
            error.FactsExhausted,
            error.NodesExhausted,
            error.ReferencesExhausted,
            error.ScopesExhausted,
            error.TagsExhausted,
            error.TokensExhausted,
            => return none,
        }
    };

    if (parser.front.has_diagnostics()) return none;

    const held = syntax_of(parser.front, Kind).?;

    const syntax: Syntax = .{
        .nodes = held.tree.slice(),
        .raw = held.kinds,
        .tokens = held.tokens,
    };

    return if (syntax.has_attribute_dangling()) none else syntax;
}

pub fn parsed(context: *const Context, node: u32, range: Range, shell: Shell) Stop!Parsed {
    assert(node < context.unit.nodes.len);
    assert(range.start <= range.end);

    const engine = context.engine;
    const query = query_of(context, .{ .node = range.start, .value = range.end }, shell);

    if (engine.find(&query)) |entry| {
        const held = entry.text != null;

        return .{
            .stopped = !held and entry.value == 1,
            .unit = if (held) entry.value else null,
        };
    }

    const mark = engine.arena.used;

    const text = try engine.arena.joined(&.{
        shell.prefix(),
        context.unit.slice(range),
        shell.suffix(),
    });

    if (shell == .lazy) references_blank(context.unit, range, engine.arena.bytes[mark..]);

    const syntax = try parse(engine, text);

    engine.arena.release(mark);

    const refused = syntax.nodes.len == 0 or engine.units.full();
    const entry = if (refused) null else entry_of(&syntax, shell);

    const mapping: Mapping = .{
        .end = range.end,
        .prefix = @intCast(shell.prefix().len),
        .start = range.start,
    };

    const held: Parsed = if (entry) |root| .{
        .stopped = false,
        .unit = try child_push(context, &syntax, &mapping, .{ .entry = root, .node = node }),
    } else .{
        .stopped = syntax.nodes.len == 0 and
            engine.parser.front.has_diagnostics() and
            is_stopped(engine, shell),
        .unit = null,
    };

    const attempt: Attempt = if (held.unit == null) .refused else .{ .text = "" };
    const value = held.unit orelse @intFromBool(held.stopped);

    try engine.answer(&query, attempt, value);

    return held;
}

fn query_of(
    context: *const Context,
    options: struct { node: u32, value: u32 },
    shell: Shell,
) Query {
    assert(context.index < context.engine.units.count());

    return .{
        .flags = .{},
        .node = options.node,
        .shape = .{ .indent = .empty, .offset = 0, .width = @backingInt(shell) },
        .task = .parse,
        .unit = context.index,
        .value = options.value,
    };
}

fn references_blank(unit: *const Unit, range: Range, text: []u8) void {
    var depth: u32 = 0;
    var previous: Kind = .semicolon;

    assert(text.len >= range.end - range.start);

    for (unit.position_at(range.start)..unit.raw.len) |at| {
        const kind = unit.raw[at];
        const offset = unit.tokens[at].offset;
        if (offset >= range.end) break;

        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            else => {},
        }

        const declared = depth == 0 and previous == .static_keyword;

        if (declared) {
            const token = &unit.tokens[if (kind == .ref_keyword) at else at - 1];

            @memset(text[token.offset - range.start ..][0..token.length], ' ');
        }

        previous = kind;
    }
}

pub fn reparsed(engine: *Engine, text: []const u8) error{ Broken, Exhausted }!Syntax {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const parser = &engine.parser;

    parser.front.parse(parser.scratch, .of(.rust), text, &parser.options) catch |failure| {
        return switch (failure) {
            error.DiagnosticsExhausted => error.Broken,
            else => error.Exhausted,
        };
    };

    if (parser.front.has_diagnostics()) return error.Broken;

    const syntax = syntax_of(parser.front, Kind).?;
    const mark = engine.store.mark();

    try engine.store.push(&.{
        .nodes = syntax.tree.slice(),
        .raw = syntax.kinds,
        .tokens = syntax.tokens,
    });

    return engine.store.since(mark);
}

fn unit_push(
    engine: *Engine,
    syntax: *const Syntax,
    mapping: *const Mapping,
    held: *const Unit,
) Stop!u32 {
    const mark = engine.store.mark();
    const index = engine.units.count();

    assert(syntax.raw.len == syntax.tokens.len);
    assert(!engine.units.full());

    const split = try divided(engine, syntax);

    if (split.raw.ptr == syntax.raw.ptr) try engine.store.push(syntax);

    for (engine.store.tokens.slice()[mark.tokens..]) |*token| token.* = mapping.token(token.*);

    const stored = engine.store.since(mark);
    var unit = held.*;

    unit.nodes = stored.nodes;
    unit.raw = stored.raw;
    unit.tokens = stored.tokens;
    unit.comments = try engine.comments_gather(unit.raw);
    unit.attributes = try engine.attributes_gather(unit.nodes);

    engine.units.push(unit);

    return index;
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingClass = @import("../semantic.zig").BindingClass;
const ChainPairType = @import("../semantic.zig").ChainPairType;
const NamePair = @import("../semantic.zig").NamePair;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Pick = @import("../semantic.zig").Pick;
const Position = @import("../semantic.zig").Position;
const ScopeClass = @import("../semantic.zig").ScopeClass;
const SemanticType = @import("../semantic.zig").SemanticType;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const camel_of = @import("../category.zig").camel_of;
const lex = @import("lex.zig").lex;
const none = @import("../semantic.zig").none;
const raw_of = @import("../raw.zig").raw_of;
const walk = @import("../tree.zig").walk;
const Tree = TreeType(Kind);
const Binding = Semantic.Binding;
const Context = @import("../semantic.zig").Context;
const Limits = @import("../semantic.zig").Limits;
const Reference = Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
pub const Semantic = SemanticType(Rules);
const scope_depth_max = @import("../semantic.zig").scope_depth_max;

const Rules = struct {
    pub const BindingExtension = void;
    pub const Extension = void;
    pub const ScopeExtension = void;

    pub const BindingKind = enum {
        capture,
        @"const",
        field,
        function,
        label,
        parameter,
        variable,
    };

    pub const Namespace = enum {
        field,
        label,
        value,
    };

    pub const Options = struct {
        globals: []const []const u8,
    };

    pub const ReferenceExtension = struct {
        primitive: bool,
        target: u32,
    };

    pub const ScopeKind = enum {
        block,
        container,
        function,

        pub fn is_ordered(kind: ScopeKind) bool {
            const result = kind != .container;

            if (kind == .container) assert(!result);
            if (kind == .block) assert(result);

            return result;
        }
    };

    pub const pick: Pick = .newest;
    pub const scopes_in_walk_order: bool = true;

    pub fn after_resolve(
        semantic: *const Semantic,
        source: []const u8,
        options: *const Options,
    ) void {
        assert(semantic.scope_count() >= 1);
        assert(source.len <= std.math.maxInt(u32));
        assert(options.globals.len <= std.math.maxInt(u32));
    }

    pub fn binds_in(kind: BindingKind, wanted: Namespace) bool {
        return namespace_of(kind) == wanted;
    }

    pub fn build(
        semantic: *Semantic,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        tree: *const Tree,
        universe: []const []const u8,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);
        assert(universe.len <= std.math.maxInt(u32));

        semantic.clear();
        semantic.scope_root(.container, 0, {});

        var builder: Builder = .{
            .branch = .{ .node = none, .otherwise = null, .then_first = null },
            .depth = 0,
            .outcome = .complete,
            .raw = raw,
            .semantic = semantic,
            .source = source,
            .stack = undefined,
            .tokens = tokens,
            .tree = tree,
        };

        builder.collect();
        semantic.resolve(source, &.{ .globals = universe });

        assert(semantic.scope_count() >= 1);
        assert(semantic.scope_at(0).parent == none);

        return builder.outcome;
    }

    pub fn chains_with(pair: ChainPairType(BindingKind)) bool {
        assert(@backingInt(pair.previous) < @typeInfo(BindingKind).@"enum".field_names.len);
        assert(@backingInt(pair.kind) < @typeInfo(BindingKind).@"enum".field_names.len);

        return namespace_of(pair.previous) == namespace_of(pair.kind);
    }

    pub fn class_of(kind: BindingKind) BindingClass {
        const class: BindingClass = switch (kind) {
            .capture, .variable => .local,
            .@"const" => .constant,
            .field => .field,
            .function => .function,
            .label => .other,
            .parameter => .parameter,
        };

        if (kind == .field) assert(class == .field);
        if (kind == .label) assert(class == .other);

        return class;
    }

    pub fn crosses(scope: ScopeKind) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return false;
    }

    pub fn fallback(reference: *const Reference, dynamic_seen: bool) Resolution {
        assert(reference.resolution == .unresolved);
        assert(!dynamic_seen);

        return .unresolved;
    }

    pub fn is_builtin(name: []const u8, options: *const Options) bool {
        assert(name.len > 0);
        assert(options.globals.len <= std.math.maxInt(u32));

        if (std.zig.primitives.isPrimitive(name)) return true;

        for (options.globals) |builtin| {
            if (std.mem.eql(u8, builtin, name)) return true;
        }

        return false;
    }

    pub fn lands(kind: BindingKind, scope: ScopeKind) bool {
        assert(@backingInt(kind) < @typeInfo(BindingKind).@"enum".field_names.len);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return true;
    }

    pub fn name_hash(name: []const u8) u32 {
        assert(name.len <= std.math.maxInt(u32));

        if (!quoted(name)) return std.hash.Fnv1a_32.hash(name);

        var hasher: std.hash.Fnv1a_32 = .init();
        var bytes: NameBytes = .init(name);
        var count: usize = 0;

        for (0..name.len + 1) |_| {
            const byte = bytes.next() orelse break;

            hasher.update(&.{byte});
            count += 1;
        }

        assert(count < name.len);

        return hasher.final();
    }

    pub fn names_equal(pair: *const NamePair) bool {
        assert(pair.left.len <= std.math.maxInt(u32));
        assert(pair.right.len <= std.math.maxInt(u32));

        const escaped = quoted(pair.left) or quoted(pair.right);

        if (!escaped) return std.mem.eql(u8, pair.left, pair.right);

        var left: NameBytes = .init(pair.left);
        var right: NameBytes = .init(pair.right);

        for (0..pair.left.len + 1) |_| {
            const byte_left = left.next();
            const byte_right = right.next();

            if (byte_left != byte_right) return false;
            if (byte_left == null) return true;
        }

        return false;
    }

    pub fn namespace_of(kind: BindingKind) Namespace {
        const result: Namespace = switch (kind) {
            .field => .field,
            .label => .label,
            .capture, .@"const", .function, .parameter, .variable => .value,
        };

        if (kind == .field) assert(result == .field);
        if (kind == .label) assert(result == .label);

        return result;
    }

    pub fn retry_namespace(reference: *const Reference) ?Namespace {
        assert(reference.scope != none);

        return null;
    }

    pub fn scope_class_of(kind: ScopeKind) ScopeClass {
        const class: ScopeClass = switch (kind) {
            .block => .block,
            .container => .type,
            .function => .function,
        };

        if (kind == .container) assert(class == .type);

        return class;
    }

    pub fn skips(scope: ScopeKind, position: Position) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);
        assert(!position.redirected);

        return false;
    }

    pub fn start_scope(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
    ) u32 {
        assert(reference.scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        return reference.scope;
    }

    pub fn visible(
        held: *const Binding,
        reference: *const Reference,
        scope: ScopeKind,
        position: Position,
    ) bool {
        assert(held.scope != none);
        assert(!position.redirected);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        if (held.namespace == .label) return held.node == reference.extension.target;
        if (reference.extension.primitive) return false;

        return held.from <= reference.name.offset;
    }
};

const Builder = struct {
    branch: Branch,
    depth: u32,
    outcome: Structure,
    raw: []const Kind,
    semantic: *Semantic,
    source: []const u8,
    stack: [scope_depth_max]u32,
    tokens: []const Token,
    tree: *const Tree,

    const ImportChain = struct {
        first: ?u32,
        outer: u32,
    };

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        builder.stack[0] = 0;
        builder.depth = 1;

        var steps = walk(Tree, builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| builder.enter(node),
                .leave => |node| builder.leave(node),
            }
        }

        assert(steps.node == null);
        assert(builder.depth >= 1);
    }

    fn scope_current(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        const scope = builder.stack[builder.depth - 1];

        assert(scope < builder.semantic.scope_count());

        return scope;
    }

    fn kind_of(builder: *const Builder, node: ?u32) Kind {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return .error_node;

        assert(held < builder.tree.count());

        const kind = builder.tree.kind_at(held);

        assert(kind.is_node());

        return kind;
    }

    fn children(builder: *const Builder, node: u32) Children {
        assert(node < builder.tree.count());

        const child_first = builder.tree.child_first_of(node);

        if (child_first) |held| assert(held > node);

        return .{ .node = child_first, .tree = builder.tree };
    }

    fn parent_of(builder: *const Builder, node: ?u32) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return null;

        assert(held < builder.tree.count());

        const parent = builder.tree.parent_of(held);

        if (parent) |above| assert(above < held);

        return parent;
    }

    fn span_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const span = builder.tree.at(node).span(Token, builder.tokens);

        assert(span.end() <= builder.source.len);

        return span;
    }

    fn end_of(builder: *const Builder, node: u32) u32 {
        assert(node < none);

        const span = builder.span_of(node);
        const end = span.end();

        assert(end >= span.offset);
        assert(end <= builder.source.len);

        return end;
    }

    fn text_of(builder: *const Builder, name: Span) []const u8 {
        assert(name.end() <= builder.source.len);

        const text = name.text(builder.source);

        assert(text.len == name.length);

        return text;
    }

    fn at(builder: *const Builder, position: u32) Kind {
        assert(builder.raw.len == builder.tokens.len);
        assert(position < std.math.maxInt(u32));

        if (position >= builder.raw.len) return .error_token;

        const kind = builder.raw[position];

        assert(kind.is_token());

        return kind;
    }

    fn span_at(builder: *const Builder, position: u32) Span {
        assert(builder.raw.len == builder.tokens.len);
        assert(position < std.math.maxInt(u32));

        if (position >= builder.tokens.len) return Span.empty;

        const span = builder.tokens[position].span();

        assert(span.end() <= builder.source.len);

        return span;
    }

    fn own_next(builder: *const Builder, start: NodeStart) ?u32 {
        assert(start.node < none);
        assert(start.from < none);

        var own = builder.own_from(start);
        const position = own.next() orelse return null;

        assert(position >= start.from);
        assert(position < builder.tree.at(start.node).token_end);

        return position;
    }

    fn own_from(builder: *const Builder, start: NodeStart) Own {
        assert(start.node < builder.tree.count());
        assert(start.from < none);

        var held = builder.children(start.node);
        const child = held.next();
        const end = builder.tree.at(start.node).token_end;

        assert(end <= builder.raw.len);

        return .{
            .child = child,
            .children = held,
            .end = end,
            .position = start.from,
            .raw = builder.raw,
        };
    }

    fn opens(builder: *const Builder, node: u32) ?Rules.ScopeKind {
        assert(node < builder.tree.count());

        const kind = builder.kind_of(node);

        if (kind == .fn_proto) {
            if (builder.kind_of(builder.parent_of(node)) == .fn_decl) return null;
        }

        const scope_kind = scope_kind_of(kind);

        if (scope_kind) |held| assert(held != .function or kind == .fn_decl or kind == .fn_proto);

        return scope_kind;
    }

    fn enter(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        builder.branch_enter(node);
        builder.before(node, kind);

        if (builder.opens(node)) |held| builder.open(node, held);

        builder.after(node, kind);

        assert(builder.depth > 0);
    }

    fn leave(builder: *Builder, node: u32) void {
        assert(builder.depth > 0);
        assert(node < none);

        if (builder.opens(node) == null) return;

        if (builder.branch_then_held(node)) builder.depth -= 1;
        if (builder.depth > 1) builder.depth -= 1;

        assert(builder.depth >= 1);
    }

    fn branch_enter(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const parent = builder.parent_of(node) orelse return;

        switch (builder.kind_of(parent)) {
            .@"for", .@"if", .@"while" => {},
            else => return,
        }

        if (builder.branch.node != parent) builder.branch = builder.branch_find(parent);

        const otherwise = builder.branch.otherwise orelse return;
        const start = builder.tree.at(parent).token_start;

        if (builder.tree.at(node).token_start > otherwise) {
            if (builder.branch_then_held(parent)) builder.depth -= 1;

            builder.captures_scan(.{ .from = otherwise, .node = parent, .until = null });

            return;
        }

        if (builder.branch.then_first != node) return;

        builder.open(parent, .block);
        builder.captures_scan(.{ .from = start, .node = parent, .until = otherwise });

        assert(builder.depth > 0);
    }

    fn branch_find(builder: *const Builder, parent: u32) Branch {
        assert(parent < builder.tree.count());

        const otherwise = builder.else_of(parent) orelse return .{
            .node = parent,
            .otherwise = null,
            .then_first = null,
        };

        const from = builder.tree.at(parent).token_start;
        var own = builder.own_from(.{ .from = from, .node = parent });
        const pipes = builder.pipes_next(&own, otherwise);

        const then_first = if (pipes) |held|
            builder.branch_then_first(.{ .close = held.close, .node = parent })
        else
            null;

        assert(otherwise < builder.tree.at(parent).token_end);

        return .{ .node = parent, .otherwise = otherwise, .then_first = then_first };
    }

    fn branch_then_first(builder: *const Builder, target: BranchClose) ?u32 {
        assert(target.node < builder.tree.count());
        assert(builder.at(target.close) == .pipe);

        var held = builder.children(target.node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.tree.at(child).token_start > target.close) return child;
        }

        return null;
    }

    fn branch_then_held(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        if (builder.depth < 3) return false;

        const top = builder.semantic.scope_at(builder.stack[builder.depth - 1]);
        const below = builder.semantic.scope_at(builder.stack[builder.depth - 2]);

        return top.node == node and below.node == node;
    }

    fn else_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        switch (builder.kind_of(node)) {
            .@"for", .@"if", .@"while" => {},
            else => return null,
        }

        const otherwise = builder.keyword_of(node, .{
            .first = .else_keyword,
            .second = .else_keyword,
        }) orelse return null;

        assert(builder.at(otherwise) == .else_keyword);

        return otherwise;
    }

    fn open(builder: *Builder, node: u32, kind: Rules.ScopeKind) void {
        assert(node < none);
        assert(scope_kind_of(builder.kind_of(node)) == kind);

        const parent = builder.scope_current();

        const index = builder.semantic.scope_open(
            .{
                .node = node,
                .parent = parent,
            },
            kind,
            {},
        ) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

                return;
            },
        };

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.stack[builder.depth] = index;
        builder.depth += 1;

        assert(builder.scope_current() == index);
        assert(builder.semantic.scope_at(index).parent == parent);
    }

    fn before(builder: *Builder, node: u32, kind: Kind) void {
        assert(builder.kind_of(node) == kind);
        assert(builder.depth > 0);

        switch (kind) {
            .container_field => builder.field_declare(node),
            .fn_decl, .fn_proto => builder.function_declare(node),
            .var_decl => builder.variable_declare(node),
            else => {},
        }
    }

    fn after(builder: *Builder, node: u32, kind: Kind) void {
        assert(builder.kind_of(node) == kind);
        assert(builder.depth > 0);

        switch (kind) {
            .asm_output => builder.output_refer(node),
            .block, .@"switch" => builder.label_declare(node),
            .@"break", .@"continue" => builder.branch_refer(node),
            .builtin_call => builder.import_record(node),
            .fn_decl => builder.parameters_declare(node),
            .identifier_node => builder.name_refer(node),
            .@"catch", .@"errdefer", .@"if", .switch_case => builder.captures_declare(node),
            .@"for", .@"while" => {
                builder.label_declare(node);
                builder.captures_declare(node);
            },
            .test_decl => builder.test_refer(node),
            else => {},
        }
    }

    fn variable_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .var_decl);

        const name = builder.variable_name(node) orelse return;
        const keyword = builder.keyword_of(node, .{
            .first = .const_keyword,
            .second = .var_keyword,
        }).?;

        const kind: Rules.BindingKind = if (builder.at(keyword) == .const_keyword)
            .@"const"
        else
            .variable;

        const parent = builder.parent_of(node);
        const statement = if (builder.kind_of(parent) == .assign_destructure) parent.? else node;

        _ = builder.record(&.{
            .from = builder.end_of(statement),
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn variable_name(builder: *const Builder, node: u32) ?Span {
        assert(builder.kind_of(node) == .var_decl);

        const keyword = builder.keyword_of(node, .{
            .first = .const_keyword,
            .second = .var_keyword,
        }) orelse return null;
        const held = builder.own_next(.{ .from = keyword + 1, .node = node }) orelse return null;

        assert(held > keyword);

        if (builder.at(held) != .identifier) return null;

        return builder.span_at(held);
    }

    fn keyword_of(builder: *const Builder, node: u32, kinds: KindPair) ?u32 {
        assert(kinds.first.is_token());
        assert(kinds.second.is_token());
        assert(node < none);

        var own = builder.own_from(.{ .from = builder.tree.at(node).token_start, .node = node });

        for (0..own.step_count_max()) |_| {
            const position = own.next() orelse return null;
            const held = builder.at(position);

            if (held == kinds.first) return position;
            if (held == kinds.second) return position;
        }

        unreachable;
    }

    fn import_record(builder: *Builder, call: u32) void {
        assert(builder.kind_of(call) == .builtin_call);

        const name = builder.span_at(builder.tree.at(call).token_start);
        if (!std.mem.eql(u8, builder.text_of(name), "@import")) return;

        const specifier = builder.specifier_of(call) orelse return;
        const chain = builder.import_chain(call);
        const declaration = builder.parent_of(chain.outer);
        const placement = builder.import_placement();

        assert(specifier.end() <= builder.source.len);

        const named = builder.kind_of(declaration) == .var_decl and
            builder.tree.sibling_next_of(chain.outer) == null;

        if (!named) {
            builder.fact_push(&.{
                .binding = .none,
                .kind = .import_side_effect,
                .local = Span.empty,
                .placement = placement,
                .remote = Span.empty,
                .specifier = specifier,
            });

            return;
        }

        const local = builder.variable_name(declaration.?) orelse Span.empty;
        const remote = builder.import_remote(chain, specifier);

        builder.fact_push(&.{
            .binding = .of(builder.binding_of(declaration.?, local)),
            .kind = .import_named,
            .local = local,
            .placement = placement,
            .remote = remote,
            .specifier = specifier,
        });
    }

    fn import_chain(builder: *const Builder, call: u32) ImportChain {
        assert(builder.kind_of(call) == .builtin_call);
        assert(call < builder.tree.count());

        var first: ?u32 = null;
        var outer = call;

        for (0..builder.tree.count()) |_| {
            const parent = builder.parent_of(outer) orelse break;
            if (builder.kind_of(parent) != .field_access) break;
            if (builder.tree.child_first_of(parent) != outer) break;

            if (first == null) first = parent;

            outer = parent;
        }

        assert(outer < builder.tree.count());

        return .{ .first = first, .outer = outer };
    }

    fn import_remote(builder: *const Builder, chain: ImportChain, specifier: Span) Span {
        assert(specifier.end() <= builder.source.len);
        assert(chain.outer < builder.tree.count());

        const access_first = chain.first orelse return specifier;
        const head = builder.access_name(access_first);
        const tail = builder.access_name(chain.outer);

        if (head.length == 0) return Span.empty;
        if (tail.length == 0) return Span.empty;
        if (tail.end() < head.offset) return Span.empty;

        return .{ .offset = head.offset, .length = tail.end() - head.offset };
    }

    fn import_placement(builder: *const Builder) Fact.Placement {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        if (builder.depth == 1) return .module;

        for (builder.stack[1..builder.depth]) |scope| {
            if (builder.semantic.scope_at(scope).kind != .container) return .function_body;
        }

        return .class_body;
    }

    fn binding_of(builder: *const Builder, declaration: u32, name: Span) ?u32 {
        assert(builder.kind_of(declaration) == .var_decl);
        assert(name.end() <= builder.source.len);

        if (name.length == 0) return null;

        const text = builder.text_of(name);
        const scope = builder.scope_current();
        const found = builder.semantic.binding_newest_in(scope, .value, &.{
            .name = text,
            .source = builder.source,
        });
        const index = found orelse return null;

        if (builder.semantic.at(index).node != declaration) return null;

        return index;
    }

    fn access_name(builder: *const Builder, access: u32) Span {
        assert(builder.kind_of(access) == .field_access);

        const dot = builder.keyword_of(access, .{ .first = .dot, .second = .dot }) orelse
            return Span.empty;
        const field = builder.own_next(.{ .from = dot + 1, .node = access }) orelse
            return Span.empty;

        assert(field > dot);

        if (builder.at(field) != .identifier) return Span.empty;

        return builder.span_at(field);
    }

    fn specifier_of(builder: *const Builder, call: u32) ?Span {
        assert(builder.kind_of(call) == .builtin_call);

        var specifier: ?Span = null;
        var held = builder.children(call);

        for (0..builder.tree.count()) |_| {
            const inner = held.next() orelse break;
            if (builder.kind_of(inner) != .string_literal) continue;

            specifier = unquoted(builder.span_of(inner));
        }

        if (specifier) |span| assert(span.end() <= builder.source.len);

        return specifier;
    }

    fn function_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .fn_decl or builder.kind_of(node) == .fn_proto);

        const signature = builder.signature_of(node) orelse return;
        const keyword = builder.keyword_of(signature, .{
            .first = .fn_keyword,
            .second = .fn_keyword,
        }) orelse return;
        const held = builder.own_next(.{ .from = keyword + 1, .node = signature }) orelse return;

        assert(held > keyword);

        if (builder.at(held) != .identifier) return;

        _ = builder.record(&.{
            .from = builder.end_of(node),
            .kind = .function,
            .name = builder.span_at(held),
            .node = node,
        });
    }

    fn signature_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < none);

        const kind = builder.kind_of(node);

        assert(kind == .fn_decl or kind == .fn_proto);

        const signature = switch (kind) {
            .fn_decl => builder.proto_of(node),
            else => if (builder.kind_of(builder.parent_of(node)) == .fn_decl) null else node,
        };

        if (signature) |held| assert(builder.kind_of(held) == .fn_proto);

        return signature;
    }

    fn proto_of(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .fn_decl);

        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.kind_of(child) == .fn_proto) return child;
        }

        assert(held.node == null);

        return null;
    }

    fn parameters_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .fn_decl);

        const signature = builder.proto_of(node) orelse return;
        var own = builder.own_from(.{
            .from = builder.tree.at(signature).token_start,
            .node = signature,
        });
        var depth: i32 = 0;
        var pending: ?u32 = null;

        assert(builder.kind_of(signature) == .fn_proto);

        for (0..own.step_count_max()) |_| {
            const position = own.next() orelse return;
            const outer = depth == 1;

            switch (builder.at(position)) {
                .paren_open => depth += 1,
                .paren_close => {
                    if (outer) {
                        builder.parameter_declare(.{
                            .end = position,
                            .pending = pending,
                            .signature = signature,
                        });
                    }

                    pending = null;
                    depth -= 1;
                },
                .comma => if (outer) {
                    builder.parameter_declare(.{
                        .end = position,
                        .pending = pending,
                        .signature = signature,
                    });

                    pending = null;
                },
                .identifier => if (outer) {
                    if (builder.parameter_named(&own, position)) pending = position;
                },
                else => {},
            }
        }

        unreachable;
    }

    fn parameter_named(builder: *const Builder, own: *const Own, position: u32) bool {
        assert(builder.at(position) == .identifier);
        assert(own.position > position);

        var ahead = own.*;
        const after_name = ahead.next() orelse return false;

        return builder.at(after_name) == .colon;
    }

    fn parameter_declare(builder: *Builder, span: ParameterSpan) void {
        assert(builder.kind_of(span.signature) == .fn_proto);
        assert(builder.at(span.end) == .comma or builder.at(span.end) == .paren_close);
        if (span.pending) |held| assert(held < span.end);

        const position = span.pending orelse return;

        _ = builder.record(&.{
            .from = builder.span_at(span.end).offset,
            .kind = .parameter,
            .name = builder.span_at(position),
            .node = span.signature,
        });
    }

    fn captures_declare(builder: *Builder, node: u32) void {
        assert(node < none);
        assert(builder.opens(node) == .block);

        if (builder.else_of(node) != null) return;

        builder.captures_scan(.{
            .from = builder.tree.at(node).token_start,
            .node = node,
            .until = null,
        });
    }

    fn captures_scan(builder: *Builder, window: CaptureWindow) void {
        assert(window.node < none);
        if (window.until) |held| assert(window.from <= held);

        var own = builder.own_from(.{ .from = window.from, .node = window.node });

        for (0..own.step_count_max()) |_| {
            const pipes = builder.pipes_next(&own, window.until) orelse return;

            builder.captures_record(window.node, pipes);
        }

        unreachable;
    }

    fn pipes_next(builder: *const Builder, own: *Own, until: ?u32) ?Pipes {
        assert(own.position < none);
        if (until) |limit| assert(own.position <= limit);

        var open_at: ?u32 = null;

        for (0..own.step_count_max()) |_| {
            const held = own.next() orelse return null;

            if (until) |limit| {
                if (held >= limit) return null;
            }

            if (builder.at(held) != .pipe) continue;
            if (open_at) |opening| return .{ .open = opening, .close = held };

            open_at = held;
        }

        unreachable;
    }

    fn captures_record(builder: *Builder, node: u32, pipes: Pipes) void {
        assert(pipes.open < pipes.close);
        assert(builder.at(pipes.close) == .pipe);
        assert(node < none);

        const from = builder.span_at(pipes.close).offset + 1;
        var position = pipes.open + 1;

        while (position < pipes.close) : (position += 1) {
            if (builder.at(position) != .identifier) continue;

            _ = builder.record(&.{
                .from = from,
                .kind = .capture,
                .name = builder.span_at(position),
                .node = node,
            });
        }
    }

    fn field_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .container_field);

        const position = builder.field_name(node) orelse return;
        const name = builder.span_at(position);

        if (builder.is_enum_marker(node, name)) return;

        const binding = builder.record(&.{
            .from = 0,
            .kind = .field,
            .name = name,
            .node = node,
        });

        if (binding) |held| assert(builder.semantic.at(held).namespace == .field);
    }

    fn is_enum_marker(builder: *const Builder, node: u32, name: Span) bool {
        assert(builder.kind_of(node) == .container_field);
        assert(name.end() <= builder.source.len);

        if (!std.mem.eql(u8, builder.text_of(name), "_")) return false;

        const container = builder.parent_of(node) orelse return false;

        if (builder.kind_of(container) != .container_decl) return false;

        return builder.container_keyword(container) == .enum_keyword;
    }

    fn field_name(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .container_field);

        const start = builder.tree.at(node).token_start;
        const leading = builder.token_next(start) orelse return null;
        const position = if (builder.at(leading) == .comptime_keyword)
            builder.token_next(leading + 1) orelse return null
        else
            leading;

        assert(position >= start);

        if (builder.at(position) != .identifier) return null;

        const after_name = builder.token_next(position + 1);

        if (after_name) |held| {
            if (builder.at(held) == .colon) return position;
        }

        const container = builder.parent_of(node) orelse return position;

        if (builder.kind_of(container) != .container_decl) return position;
        if (builder.container_keyword(container) != .struct_keyword) return position;

        return null;
    }

    fn container_keyword(builder: *const Builder, container: u32) Kind {
        assert(builder.kind_of(container) == .container_decl);

        const start = builder.tree.at(container).token_start;
        const first = builder.token_next(start) orelse return .error_token;
        const layout = builder.at(first) == .extern_keyword or builder.at(first) == .packed_keyword;

        const keyword = if (layout)
            builder.token_next(first + 1) orelse return .error_token
        else
            first;

        assert(keyword >= start);
        assert(keyword < builder.raw.len);

        return builder.at(keyword);
    }

    fn token_next(builder: *const Builder, from: u32) ?u32 {
        assert(builder.raw.len == builder.tokens.len);
        assert(from < none);

        var position = from;

        for (0..step_max) |_| {
            if (position >= builder.raw.len) return null;
            if (!builder.at(position).is_trivia()) return position;

            position += 1;
        }

        return null;
    }

    fn label_declare(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const position = builder.label_of(node) orelse return;

        const binding = builder.record(&.{
            .from = 0,
            .kind = .label,
            .name = builder.span_at(position),
            .node = node,
        });

        if (binding) |held| assert(builder.semantic.at(held).namespace == .label);
    }

    fn label_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const kind = builder.kind_of(node);

        assert(kind == .block or kind == .@"for" or kind == .@"switch" or kind == .@"while");

        const position = builder.tree.at(node).token_start;
        if (builder.at(position) != .identifier) return null;

        const colon = builder.own_next(.{ .from = position + 1, .node = node }) orelse return null;
        if (builder.at(colon) != .colon) return null;

        assert(colon > position);

        return position;
    }

    fn branch_refer(builder: *Builder, node: u32) void {
        assert(node < none);

        var own = builder.own_from(.{ .from = builder.tree.at(node).token_start, .node = node });
        var colon = false;

        assert(builder.kind_of(node) == .@"break" or builder.kind_of(node) == .@"continue");
        assert(builder.depth > 0);

        for (0..own.step_count_max()) |_| {
            const position = own.next() orelse return;

            if (builder.at(position) == .colon) {
                colon = true;
            } else if (colon) {
                if (builder.at(position) == .identifier) {
                    const name = builder.span_at(position);

                    builder.reference_push(.{
                        .context = .load,
                        .name = name,
                        .namespace = .label,
                        .node = node,
                        .target = builder.label_target(node, name),
                    });

                    return;
                }
            } else {}
        }

        unreachable;
    }

    fn label_target(builder: *const Builder, node: u32, name: Span) u32 {
        assert(builder.kind_of(node) == .@"break" or builder.kind_of(node) == .@"continue");
        assert(name.end() <= builder.source.len);

        const continues = builder.kind_of(node) == .@"continue";
        const text = builder.text_of(name);
        var child = node;
        var current = builder.parent_of(node);

        for (0..step_max) |_| {
            const held = current orelse return none;

            switch (builder.kind_of(held)) {
                .container_decl,
                .@"defer",
                .@"errdefer",
                .error_set_decl,
                .fn_decl,
                .root,
                .tagged_union,
                => return none,
                .block, .@"for", .@"switch", .@"while" => {
                    if (builder.label_named(held, text)) {
                        const site: LabelSite = .{ .child = child, .construct = held };

                        switch (builder.label_reach(site, continues)) {
                            .hidden => {},
                            .reached => return held,
                            .refused => return none,
                        }
                    }
                },
                else => {},
            }

            child = held;
            current = builder.parent_of(held);
        }

        return none;
    }

    fn label_named(builder: *const Builder, node: u32, text: []const u8) bool {
        assert(text.len > 0);
        assert(node < builder.tree.count());

        const position = builder.label_of(node) orelse return false;

        return Rules.names_equal(&.{
            .left = builder.text_of(builder.span_at(position)),
            .right = text,
        });
    }

    fn label_reach(builder: *const Builder, site: LabelSite, continues: bool) Reach {
        assert(site.construct < builder.tree.count());
        assert(builder.parent_of(site.child) == site.construct);

        const kind = builder.kind_of(site.construct);

        assert(kind == .block or kind == .@"for" or kind == .@"switch" or kind == .@"while");

        if (kind == .block) return if (continues) .refused else .reached;

        const closed = builder.keyword_of(site.construct, .{
            .first = .paren_close,
            .second = .paren_close,
        });
        const head = closed orelse return .hidden;

        if (builder.tree.at(site.child).token_end <= head) return .hidden;
        if (!continues) return .reached;

        const otherwise = builder.else_of(site.construct) orelse return .reached;

        if (builder.tree.at(site.child).token_start > otherwise) return .refused;

        return .reached;
    }

    fn name_refer(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .identifier_node);
        assert(node > 0);

        const parent = builder.parent_of(node);

        if (builder.kind_of(parent) == .container_field) {
            const start = builder.tree.at(node).token_start;
            if (builder.field_name(parent.?) == start) return;
        }

        const name = builder.span_of(node);
        if (std.mem.eql(u8, builder.text_of(name), "_")) return;

        builder.reference_push(.{
            .context = if (builder.stores(node)) .store else .load,
            .name = name,
            .namespace = .value,
            .node = node,
            .target = none,
        });
    }

    fn test_refer(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .test_decl);

        const keyword = builder.keyword_of(node, .{
            .first = .test_keyword,
            .second = .test_keyword,
        }) orelse return;
        const position = builder.own_next(.{ .from = keyword + 1, .node = node }) orelse return;

        assert(position > keyword);

        if (builder.at(position) != .identifier) return;

        builder.reference_push(.{
            .context = .load,
            .name = builder.span_at(position),
            .namespace = .value,
            .node = node,
            .target = none,
        });
    }

    fn output_refer(builder: *Builder, node: u32) void {
        assert(node < none);

        var own = builder.own_from(.{ .from = builder.tree.at(node).token_start, .node = node });

        assert(builder.kind_of(node) == .asm_output);
        assert(builder.depth > 0);

        for (0..own.step_count_max()) |_| {
            const position = own.next() orelse return;

            if (builder.at(position) == .paren_open) break;
        } else unreachable;

        const operand = own.next() orelse return;
        if (builder.at(operand) != .identifier) return;

        const name = builder.span_at(operand);
        if (std.mem.eql(u8, builder.text_of(name), "_")) return;

        builder.reference_push(.{
            .context = .store,
            .name = name,
            .namespace = .value,
            .node = node,
            .target = none,
        });
    }

    fn stores(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const parent = builder.parent_of(node) orelse return false;
        const kind = builder.kind_of(parent);

        assert(parent < node);

        if (!assigns(kind)) return false;
        if (kind == .assign_destructure) return builder.tree.sibling_next_of(node) != null;

        return builder.tree.at(parent).child_first == node;
    }

    fn reference_push(builder: *Builder, referred: Referred) void {
        const scope = builder.scope_current();
        const reference_count_before = builder.semantic.reference_count();

        assert(referred.name.end() <= builder.source.len);

        const text = builder.text_of(referred.name);
        const primitive = referred.namespace == .value and primitive_bare(text);

        builder.semantic.refer(builder.source, &.{
            .context = referred.context,
            .dead_zone = false,
            .extension = .{ .primitive = primitive, .target = referred.target },
            .name = referred.name,
            .name_hash = 0,
            .namespace = referred.namespace,
            .node = referred.node,
            .resolution = .unresolved,
            .scope = scope,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .references };

                return;
            },
        };

        assert(builder.semantic.reference_count() == reference_count_before + 1);
    }

    fn fact_push(builder: *Builder, fact: *const Fact) void {
        assert(fact.local.end() <= builder.source.len);
        assert(fact.specifier.end() <= builder.source.len);

        builder.semantic.fact_push(fact.*) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .facts };
            },
        };
    }

    fn record(builder: *Builder, declared: *const Declared) ?u32 {
        const text = builder.text_of(declared.name);
        const semantic = builder.semantic;
        const scope = builder.scope_current();
        const ordered = semantic.scope_at(scope).kind.is_ordered();

        if (std.mem.eql(u8, text, "_")) {
            const kept = switch (declared.kind) {
                .@"const", .function, .variable => !ordered,
                .field, .label => true,
                .capture, .parameter => false,
            };

            if (!kept) return null;
        }

        const index = semantic.declare(builder.source, scope, &.{
            .dead_zone_end = none,
            .extension = {},
            .from = if (ordered) declared.from else 0,
            .kind = declared.kind,
            .name = declared.name,
            .node = declared.node,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .bindings };

                return null;
            },
        };

        assert(semantic.count() == index + 1);
        assert(semantic.at(index).scope == scope);

        return index;
    }
};

const BranchClose = struct {
    close: u32,
    node: u32,
};

const CaptureWindow = struct {
    from: u32,
    node: u32,
    until: ?u32,
};

const KindPair = struct {
    first: Kind,
    second: Kind,
};

const LabelSite = struct {
    child: u32,
    construct: u32,
};

const NodeStart = struct {
    from: u32,
    node: u32,
};

const ParameterSpan = struct {
    end: u32,
    pending: ?u32,
    signature: u32,
};

const Branch = struct {
    node: u32,
    otherwise: ?u32,
    then_first: ?u32,
};

const Children = struct {
    node: ?u32,
    tree: *const Tree,

    fn next(held: *Children) ?u32 {
        const node = held.node orelse return null;

        held.node = held.tree.sibling_next_of(node);

        if (held.node) |sibling| assert(sibling > node);

        return node;
    }
};

const Own = struct {
    child: ?u32,
    children: Children,
    end: u32,
    position: u32,
    raw: []const Kind,

    fn step_count_max(own: *const Own) u32 {
        assert(own.end <= own.raw.len);

        const count = (own.end -| own.position) + 1;

        assert(count >= 1);

        return count;
    }

    fn next(own: *Own) ?u32 {
        assert(own.end <= own.raw.len);

        const tree = own.children.tree;
        const bound = own.raw.len + tree.count() + 1;

        for (0..bound) |_| {
            if (own.position >= own.end) return null;

            if (own.child) |child| {
                const inner = tree.at(child);

                if (inner.token_end <= own.position) {
                    own.child = own.children.next();

                    continue;
                }

                if (inner.token_start <= own.position) {
                    own.position = inner.token_end;
                    own.child = own.children.next();

                    continue;
                }
            }

            const position = own.position;

            own.position += 1;

            if (!own.raw[position].is_trivia()) return position;
        }

        unreachable;
    }
};

const Declared = struct {
    from: u32,
    kind: Rules.BindingKind,
    name: Span,
    node: u32,
};

const NameBytes = struct {
    escapes: bool,
    index: u32,
    pending: [4]u8,
    pending_count: u8,
    pending_index: u8,
    text: []const u8,

    fn init(name: []const u8) NameBytes {
        assert(name.len <= std.math.maxInt(u32));

        const escapes = quoted(name);
        const text = if (escapes) name[2 .. name.len - 1] else name;

        assert(text.len <= name.len);

        return .{
            .escapes = escapes,
            .index = 0,
            .pending = undefined,
            .pending_count = 0,
            .pending_index = 0,
            .text = text,
        };
    }

    fn next(bytes: *NameBytes) ?u8 {
        assert(bytes.pending_index <= bytes.pending_count);
        assert(bytes.index <= bytes.text.len);

        if (bytes.pending_index < bytes.pending_count) {
            const pending = bytes.pending[bytes.pending_index];

            bytes.pending_index += 1;

            return pending;
        }

        if (bytes.index == bytes.text.len) return null;

        const byte = bytes.text[bytes.index];
        const escaped = bytes.escapes and byte == '\\';

        if (escaped) return bytes.escape_next();

        bytes.index += 1;

        return byte;
    }

    fn escape_next(bytes: *NameBytes) u8 {
        assert(bytes.escapes);
        assert(bytes.text[bytes.index] == '\\');

        const unicode = bytes.index + 1 < bytes.text.len and bytes.text[bytes.index + 1] == 'u';
        var offset: usize = bytes.index;

        const codepoint = switch (std.zig.string_literal.parseEscapeSequence(bytes.text, &offset)) {
            .success => |held| held,
            .failure => return bytes.escape_raw(),
        };

        assert(offset > bytes.index);
        assert(offset <= bytes.text.len);

        if (!unicode) {
            bytes.index = @intCast(offset);

            assert(codepoint <= std.math.maxInt(u8));

            return @intCast(codepoint);
        }

        const count = std.unicode.utf8Encode(codepoint, &bytes.pending) catch |err| switch (err) {
            error.CodepointTooLarge,
            error.Utf8CannotEncodeSurrogateHalf,
            => return bytes.escape_raw(),
        };

        assert(count >= 1);

        bytes.index = @intCast(offset);
        bytes.pending_count = @intCast(count);
        bytes.pending_index = 1;

        return bytes.pending[0];
    }

    fn escape_raw(bytes: *NameBytes) u8 {
        assert(bytes.escapes);
        assert(bytes.text[bytes.index] == '\\');

        bytes.index += 1;

        return '\\';
    }
};

const Pipes = struct {
    open: u32,
    close: u32,
};

const Reach = enum {
    hidden,
    reached,
    refused,
};

const Referred = struct {
    context: Context,
    name: Span,
    namespace: Rules.Namespace,
    node: u32,
    target: u32,
};

const Expected = struct {
    bindings: []const []const u8,
    facts: []const []const u8,
    references: []const []const u8,
    scopes: []const []const u8,
};

const Fixture = struct {
    events: Events,
    parser: *Parser,
    raw: ArrayType(Kind),
    semantic: Semantic,
    source: []const u8,
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture, limits: *const Semantic.Limits) !void {
        const gpa = std.testing.allocator;

        try fixture.events.init(gpa, fixture_event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, fixture_token_count_max);
        errdefer fixture.raw.deinit(gpa);

        try fixture.semantic.init(gpa, limits);
        errdefer fixture.semantic.deinit(gpa);

        fixture.tokens = try .init(
            gpa,
            fixture_token_count_max,
        );

        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = fixture_error_count_max,
            .node_count_max = fixture_token_count_max,
        });
        fixture.source = "";

        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());
        assert(fixture.semantic.count() == 0);
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = std.testing.allocator;

        assert(fixture.raw.capacity() == fixture_token_count_max);
        assert(fixture.tokens.items.capacity() == fixture_token_count_max);

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.semantic.deinit(gpa);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.events.deinit(gpa);
        fixture.* = undefined;
    }

    fn build(fixture: *Fixture, source: []const u8) !Structure {
        assert(source.len < fixture_token_count_max);

        return fixture.build_with(source, &universe_test);
    }

    fn build_with(
        fixture: *Fixture,
        source: []const u8,
        universe: []const []const u8,
    ) !Structure {
        assert(source.len < fixture_token_count_max);
        assert(universe.len <= std.math.maxInt(u32));

        fixture.source = source;

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        assert(fixture.tokens.count() == fixture.raw.count());

        const parsed = fixture.parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(.complete, parsed);

        return fixture.semantic.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.tree,
            universe,
        );
    }

    fn expect(fixture: *const Fixture, expected: *const Expected) !void {
        assert(expected.scopes.len > 0);
        assert(fixture.semantic.scope_slice().len > 0);

        try fixture.scopes_expect(expected.scopes);
        try fixture.bindings_expect(expected.bindings);
        try fixture.references_expect(expected.references);
        try fixture.facts_expect(expected.facts);
    }

    fn scopes_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const scopes = fixture.semantic.scope_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(scopes.len <= limits_fixture.scope_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, scopes.len);

        for (scopes, expected) |scope, row| {
            const kind = title_of(Rules.ScopeKind, scope.kind);

            const actual = if (scope.parent == none)
                try std.mem.print(&buffer, "{s} none", .{kind})
            else
                try std.mem.print(&buffer, "{s} under {d}", .{ kind, scope.parent });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn bindings_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const bindings = fixture.semantic.binding_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(bindings.len <= limits_fixture.binding_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, bindings.len);

        for (bindings, expected) |binding, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} scope {d} from {d}", .{
                title_of(Rules.BindingKind, binding.kind),
                binding.name.text(fixture.source),
                binding.scope,
                binding.from,
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn references_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const references = fixture.semantic.reference_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(references.len <= limits_fixture.reference_count_max);
        assert(fixture.source.len > 0);
        var bound: [row_bytes_max]u8 = undefined;

        try std.testing.expectEqual(expected.len, references.len);

        for (references, expected) |reference, row| {
            const resolution = switch (reference.resolution) {
                .bound => |index| try std.mem.print(&bound, "Bound({d})", .{index}),
                .builtin => "Builtin",
                .external => "External",
                .maybe => "Maybe",
                .unresolved => "Unresolved",
            };

            const actual = try std.mem.print(&buffer, "{s} {s} {s} scope {d}{s}", .{
                reference.name.text(fixture.source),
                title_of(Rules.Namespace, reference.namespace),
                resolution,
                reference.scope,
                if (reference.context == .store) " store" else "",
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn facts_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const facts = fixture.semantic.fact_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(facts.len <= limits_fixture.fact_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, facts.len);

        for (facts, expected) |fact, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} {s}", .{
                fact.kind.name(),
                fact.local.text(fixture.source),
                fact.specifier.text(fixture.source),
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }
};

const Landing = struct {
    binding: ?Mark,
    reference: Mark,
};

const Mark = struct {
    needle: []const u8,
    nth: u32,
};

const Events = EventsType(Kind);
const step_max: u32 = 1 << 15;
const fixture_error_count_max: u32 = 1 << 8;
const fixture_event_count_max: u32 = 1 << 16;
const fixture_token_count_max: u32 = 1 << 14;
const row_bytes_max = 128;

const limits_fixture: Semantic.Limits = .{
    .binding_count_max = 1 << 10,
    .fact_count_max = 1 << 10,
    .reference_count_max = 1 << 12,
    .scope_count_max = 1 << 10,
};

const limits_wide: Semantic.Limits = .{
    .binding_count_max = 1 << 12,
    .fact_count_max = 1 << 6,
    .reference_count_max = 1 << 12,
    .scope_count_max = 1 << 6,
};

const limits_starved: Semantic.Limits = .{
    .binding_count_max = 2,
    .fact_count_max = 2,
    .reference_count_max = 2,
    .scope_count_max = 2,
};

const universe_test = [_][]const u8{
    "bool",
    "false",
    "null",
    "true",
    "u8",
    "undefined",
    "usize",
    "void",
};

const blocks_bindings = [_][]const u8{
    "Function run scope 0 from 0",
    "Parameter one scope 1 from 17",
    "Const held scope 2 from 47",
    "Var kept scope 2 from 75",
    "Const held scope 3 from 109",
    "Const value scope 2 from 225",
    "Label blk scope 4 from 0",
    "Const inner scope 4 from 191",
    "Var index scope 2 from 252",
};

const blocks_facts = [_][]const u8{};

const blocks_references = [_][]const u8{
    "usize Value Builtin scope 1",
    "usize Value Builtin scope 1",
    "one Value Bound(1) scope 2",
    "usize Value Builtin scope 2",
    "held Value Bound(2) scope 2",
    "kept Value Bound(3) scope 3",
    "kept Value Bound(3) scope 3 store",
    "held Value Bound(4) scope 3",
    "kept Value Bound(3) scope 4",
    "blk Label Bound(6) scope 4",
    "inner Value Bound(7) scope 4",
    "usize Value Builtin scope 2",
    "index Value Bound(8) scope 5",
    "value Value Bound(5) scope 5",
    "index Value Bound(8) scope 5 store",
    "kept Value Bound(3) scope 6 store",
    "index Value Bound(8) scope 6",
    "kept Value Bound(3) scope 2",
    "value Value Bound(5) scope 2",
};

const blocks_scopes = [_][]const u8{
    "Container none",
    "Function under 0",
    "Block under 1",
    "Block under 2",
    "Block under 2",
    "Block under 2",
    "Block under 5",
};

const captures_bindings = [_][]const u8{
    "Function maybe scope 0 from 0",
    "Parameter value scope 1 from 21",
    "Function risky scope 0 from 0",
    "Parameter value scope 3 from 74",
    "Function teardown scope 0 from 0",
    "Parameter value scope 5 from 130",
    "Function run scope 0 from 0",
    "Parameter items scope 7 from 181",
    "Parameter seed scope 7 from 194",
    "Var held scope 8 from 223",
    "Capture value scope 9 from 254",
    "Capture err scope 11 from 320",
    "Capture item scope 13 from 425",
    "Capture index scope 13 from 425",
    "Capture value scope 15 from 496",
    "Capture other scope 18 from 594",
};

const captures_facts = [_][]const u8{};

const captures_references = [_][]const u8{
    "usize Value Builtin scope 1",
    "usize Value Builtin scope 1",
    "value Value Bound(1) scope 2",
    "usize Value Builtin scope 3",
    "usize Value Builtin scope 3",
    "value Value Bound(3) scope 4",
    "usize Value Builtin scope 5",
    "void Value Builtin scope 5",
    "value Value Bound(5) scope 6",
    "u8 Value Builtin scope 7",
    "usize Value Builtin scope 7",
    "usize Value Builtin scope 7",
    "seed Value Bound(8) scope 8",
    "maybe Value Bound(0) scope 9",
    "held Value Bound(9) scope 9",
    "held Value Bound(9) scope 10 store",
    "value Value Bound(10) scope 10",
    "held Value Bound(9) scope 8 store",
    "risky Value Bound(2) scope 11",
    "held Value Bound(9) scope 11",
    "teardown Value Bound(4) scope 12",
    "seed Value Bound(8) scope 12",
    "err Value Bound(11) scope 12",
    "items Value Bound(7) scope 13",
    "held Value Bound(9) scope 14 store",
    "item Value Bound(12) scope 14",
    "index Value Bound(13) scope 14",
    "maybe Value Bound(0) scope 15",
    "held Value Bound(9) scope 15",
    "held Value Bound(9) scope 16 store",
    "value Value Bound(14) scope 16",
    "held Value Bound(9) scope 8",
    "held Value Bound(9) scope 17 store",
    "held Value Bound(9) scope 18 store",
    "other Value Bound(15) scope 18",
    "held Value Bound(9) scope 8",
};

const captures_scopes = [_][]const u8{
    "Container none",
    "Function under 0",
    "Block under 1",
    "Function under 0",
    "Block under 3",
    "Function under 0",
    "Block under 5",
    "Function under 0",
    "Block under 7",
    "Block under 8",
    "Block under 9",
    "Block under 8",
    "Block under 11",
    "Block under 8",
    "Block under 13",
    "Block under 8",
    "Block under 15",
    "Block under 8",
    "Block under 8",
};

const containers_bindings = [_][]const u8{
    "Const Shade scope 0 from 0",
    "Field light scope 1 from 0",
    "Field dark scope 1 from 0",
    "Const Holder scope 0 from 0",
    "Field field scope 2 from 0",
    "Field shade scope 2 from 0",
    "Function build scope 2 from 0",
    "Parameter one scope 3 from 130",
    "Function read scope 2 from 0",
    "Parameter self scope 5 from 228",
    "Const Tagged scope 0 from 0",
    "Field light scope 7 from 0",
    "Field dark scope 7 from 0",
    "Const TOP scope 0 from 0",
    "Function top scope 0 from 0",
};

const containers_facts = [_][]const u8{};

const containers_references = [_][]const u8{
    "usize Value Builtin scope 2",
    "Shade Value Bound(0) scope 2",
    "usize Value Builtin scope 3",
    "Holder Value Bound(3) scope 3",
    "Holder Value Bound(3) scope 4",
    "one Value Bound(7) scope 4",
    "Holder Value Bound(3) scope 5",
    "usize Value Builtin scope 5",
    "self Value Bound(9) scope 6",
    "TOP Value Bound(13) scope 6",
    "Shade Value Bound(0) scope 7",
    "usize Value Builtin scope 7",
    "usize Value Builtin scope 7",
    "usize Value Builtin scope 0",
    "usize Value Builtin scope 8",
    "TOP Value Bound(13) scope 9",
};

const containers_scopes = [_][]const u8{
    "Container none",
    "Container under 0",
    "Container under 0",
    "Function under 2",
    "Block under 3",
    "Function under 2",
    "Block under 5",
    "Container under 0",
    "Function under 0",
    "Block under 8",
};

const deferred_bindings = [_][]const u8{
    "Function teardown scope 0 from 0",
    "Parameter value scope 1 from 24",
    "Function run scope 0 from 0",
    "Parameter seed scope 3 from 69",
    "Const held scope 4 from 100",
    "Const early scope 6 from 197",
    "Const one scope 7 from 278",
};

const deferred_facts = [_][]const u8{};

const deferred_references = [_][]const u8{
    "usize Value Builtin scope 1",
    "void Value Builtin scope 1",
    "value Value Bound(1) scope 2",
    "usize Value Builtin scope 3",
    "usize Value Builtin scope 3",
    "seed Value Bound(3) scope 4",
    "teardown Value Bound(0) scope 4",
    "held Value Bound(4) scope 4",
    "teardown Value Bound(0) scope 5",
    "held Value Bound(4) scope 5",
    "early Value Bound(5) scope 6",
    "held Value Bound(4) scope 4",
    "one Value Bound(6) scope 7",
};

const deferred_scopes = [_][]const u8{
    "Container none",
    "Function under 0",
    "Block under 1",
    "Function under 0",
    "Block under 3",
    "Block under 4",
    "Block under 4",
    "Block under 0",
};

const imports_bindings = [_][]const u8{
    "Const std scope 0 from 0",
    "Const builtin scope 0 from 0",
    "Const mem scope 0 from 0",
    "Function run scope 0 from 0",
    "Parameter one scope 1 from 108",
};

const imports_facts = [_][]const u8{
    "ImportNamed std std",
    "ImportNamed builtin builtin",
};

const imports_references = [_][]const u8{
    "std Value Bound(0) scope 0",
    "u8 Value Builtin scope 1",
    "usize Value Builtin scope 1",
    "mem Value Bound(2) scope 2",
    "one Value Bound(4) scope 2",
    "builtin Value Bound(1) scope 2",
};

const imports_scopes = [_][]const u8{
    "Container none",
    "Function under 0",
    "Block under 1",
};

comptime {
    assert(scope_depth_max < step_max);
}

fn scope_kind_of(kind: Kind) ?Rules.ScopeKind {
    assert(kind.is_node());

    const scope_kind: ?Rules.ScopeKind = switch (kind) {
        .container_decl, .error_set_decl, .tagged_union => .container,
        .fn_decl, .fn_proto => .function,
        .block, .@"catch", .@"errdefer", .@"for", .@"if", .switch_case, .@"while" => .block,
        else => null,
    };

    if (scope_kind != null) assert(kind.is_node());
    if (kind.is_token()) assert(scope_kind == null);

    return scope_kind;
}

fn assigns(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .assign,
        .assign_add,
        .assign_add_sat,
        .assign_add_wrap,
        .assign_bit_and,
        .assign_bit_or,
        .assign_bit_xor,
        .assign_destructure,
        .assign_div,
        .assign_mod,
        .assign_mul,
        .assign_mul_sat,
        .assign_mul_wrap,
        .assign_shl,
        .assign_shl_sat,
        .assign_shr,
        .assign_sub,
        .assign_sub_sat,
        .assign_sub_wrap,
        => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (kind.is_token()) assert(!result);

    return result;
}

fn primitive_bare(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (quoted(name)) return false;
    if (std.mem.eql(u8, name, "_")) return true;

    return std.zig.primitives.isPrimitive(name);
}

fn quoted(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (name.len < 3) return false;

    return name[0] == '@' and name[1] == '"' and name[name.len - 1] == '"';
}

fn unquoted(held: Span) Span {
    assert(held.length <= std.math.maxInt(u32) - held.offset);

    if (held.length < 2) return held;

    const inner: Span = .{ .offset = held.offset + 1, .length = held.length - 2 };

    assert(inner.end() + 1 == held.end());
    assert(inner.length + 2 == held.length);

    return inner;
}

fn title_of(comptime Enum: type, value: Enum) []const u8 {
    comptime assert(@typeInfo(@TypeOf(value)) == .@"enum");

    if (Enum == Rules.BindingKind) {
        if (value == .variable) return "Var";
    }

    const title: []const u8 = switch (value) {
        inline else => |tag| comptime camel_of(@tagName(tag)),
    };

    assert(title.len > 0);
    assert(std.ascii.isUpper(title[0]));

    return title;
}

fn binding_kind_count(fixture: *const Fixture, kind: Rules.BindingKind) u32 {
    const bindings = fixture.semantic.binding_slice();
    var count: u32 = 0;

    for (bindings) |binding| {
        if (binding.kind == kind) count += 1;
    }

    assert(count <= bindings.len);

    return count;
}

fn fixture_expect(source: []const u8, expected: *const Expected) !void {
    assert(source.len > 0);
    assert(expected.scopes.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);
    try fixture.expect(expected);
}

fn mark(needle: []const u8, nth: u32) Mark {
    assert(needle.len > 0);
    assert(nth < std.math.maxInt(u32));

    return .{ .needle = needle, .nth = nth };
}

fn mark_offset(source: []const u8, held: *const Mark) u32 {
    assert(held.needle.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    var from: u64 = 0;
    var found: u64 = 0;

    for (0..held.nth + 1) |_| {
        found = std.mem.findPos(u8, source, @intCast(from), held.needle).?;
        from = found + 1;
    }

    assert(found + held.needle.len <= source.len);

    return @intCast(found);
}

fn reference_find(fixture: *const Fixture, offset: u32) !Reference {
    assert(offset < fixture.source.len);
    assert(fixture.semantic.scope_count() > 0);

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.name.offset == offset) return reference;
    }

    return error.TestUnexpectedResult;
}

fn landings_expect(source: []const u8, landings: []const Landing) !void {
    assert(source.len > 0);
    assert(landings.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    for (landings) |landing| {
        const reference = try reference_find(&fixture, mark_offset(source, &landing.reference));

        const binding = switch (reference.resolution) {
            .bound => |index| fixture.semantic.at(index),
            .builtin, .external, .maybe => return error.TestUnexpectedResult,
            .unresolved => {
                try std.testing.expectEqual(null, landing.binding);

                continue;
            },
        };

        const expected = landing.binding orelse return error.TestUnexpectedResult;

        try std.testing.expectEqual(mark_offset(source, &expected), binding.name.offset);
    }
}

test "a local opens at the end of the statement that writes it" {
    try fixture_expect(blocks_source, &.{
        .bindings = &blocks_bindings,
        .facts = &blocks_facts,
        .references = &blocks_references,
        .scopes = &blocks_scopes,
    });
}

test "a capture names its payload for the body it guards" {
    try fixture_expect(captures_source, &.{
        .bindings = &captures_bindings,
        .facts = &captures_facts,
        .references = &captures_references,
        .scopes = &captures_scopes,
    });
}

test "a container declaration is read from anywhere in its container" {
    try fixture_expect(containers_source, &.{
        .bindings = &containers_bindings,
        .facts = &containers_facts,
        .references = &containers_references,
        .scopes = &containers_scopes,
    });
}

test "a defer body reads the scope that holds the defer" {
    try fixture_expect(deferred_source, &.{
        .bindings = &deferred_bindings,
        .facts = &deferred_facts,
        .references = &deferred_references,
        .scopes = &deferred_scopes,
    });
}

test "an import binds through the constant it is assigned to" {
    try fixture_expect(imports_source, &.{
        .bindings = &imports_bindings,
        .facts = &imports_facts,
        .references = &imports_references,
        .scopes = &imports_scopes,
    });
}

test "every reference resolves into a scope on its own chain" {
    const sources = [_][]const u8{
        blocks_source,
        captures_source,
        containers_source,
        deferred_source,
        imports_source,
    };

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    for (sources) |source| {
        const outcome = try fixture.build(source);

        try std.testing.expectEqual(.complete, outcome);

        const scopes = fixture.semantic.scope_slice();

        for (fixture.semantic.reference_slice()) |reference| {
            const index = switch (reference.resolution) {
                .bound => |held| held,
                .builtin, .external, .maybe, .unresolved => continue,
            };

            const binding = fixture.semantic.at(index);
            var scope = reference.scope;
            var walked = false;

            for (0..scope_depth_max + 1) |_| {
                if (scope == none) break;

                if (scope == binding.scope) {
                    walked = true;

                    break;
                }

                scope = scopes[scope].parent;
            }

            try std.testing.expect(walked);
        }
    }
}

test "a table that fills reports rather than grows" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_starved);
    defer fixture.deinit();

    const outcome = try fixture.build(containers_source);

    try std.testing.expect(outcome != .complete);
    try std.testing.expect(fixture.semantic.count() <= limits_starved.binding_count_max);
}

test "a zig binding kind maps onto the shared class" {
    const source = "fn run(one: usize) void {\n    _ = one;\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    const row = fixture.semantic.row(1);

    try std.testing.expectEqual(BindingClass.local, Rules.class_of(.capture));
    try std.testing.expectEqual(BindingClass.parameter, row.class);
    try std.testing.expectEqual(fixture.semantic.at(1).node, row.node);
    try std.testing.expectEqual(ScopeClass.type, fixture.semantic.scope_row(0).class);
    try std.testing.expectEqual(null, fixture.semantic.scope_row(0).parent);
    try std.testing.expectEqual(0, fixture.semantic.scope_row(1).parent.?);
}

test "a bare enum field is a declaration and not also a reference to itself" {
    const source = "const Colour = enum { red, green };\n";
    var fixture: Fixture = undefined;
    var fields: u32 = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    for (fixture.semantic.binding_slice()) |binding| {
        if (binding.kind != .field) continue;

        if (std.mem.eql(u8, binding.name.text(source), "red")) fields += 1;
    }

    try std.testing.expectEqual(1, fields);

    for (fixture.semantic.reference_slice()) |reference| {
        try std.testing.expect(!std.mem.eql(u8, reference.name.text(source), "red"));
    }
}

test "an asm output writes the variable it names" {
    const source = "fn run() u32 {\n" ++
        "    var held: u32 = undefined;\n" ++
        "    asm volatile (\"\"\n" ++
        "        : [_] \"=r\" (held),\n" ++
        "        : [_] \"r\" (held),\n" ++
        "    );\n" ++
        "    return held;\n" ++
        "}\n";

    var fixture: Fixture = undefined;
    var loads: u32 = 0;
    var stores: u32 = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "held")) continue;

        const index = switch (reference.resolution) {
            .bound => |held| held,
            .builtin, .external, .maybe, .unresolved => return error.TestUnexpectedResult,
        };

        try std.testing.expectEqualStrings("held", fixture.semantic.at(index).name.text(source));

        switch (reference.context) {
            .delete => return error.TestUnexpectedResult,
            .load => loads += 1,
            .store => stores += 1,
        }
    }

    try std.testing.expectEqual(1, stores);
    try std.testing.expectEqual(2, loads);
}

test "a loop or switch label binds the break and continue that name it" {
    const source = "fn run(items: []u8, held: u8) u8 {\n" ++
        "    outer: for (items) |item| {\n" ++
        "        inner: while (true) {\n" ++
        "            if (item == 0) continue :outer;\n" ++
        "            break :inner;\n" ++
        "        }\n" ++
        "    }\n" ++
        "    unrolled: inline for (items) |item| {\n" ++
        "        if (item == 0) continue :unrolled;\n" ++
        "    }\n" ++
        "    _ = looped: while (true) {\n" ++
        "        break :looped 1;\n" ++
        "    };\n" ++
        "    return chosen: switch (held) {\n" ++
        "        0 => continue :chosen 1,\n" ++
        "        else => break :chosen 2,\n" ++
        "    };\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("outer", 1), .binding = mark("outer", 0) },
        .{ .reference = mark("inner", 1), .binding = mark("inner", 0) },
        .{ .reference = mark("unrolled", 1), .binding = mark("unrolled", 0) },
        .{ .reference = mark("looped", 1), .binding = mark("looped", 0) },
        .{ .reference = mark("chosen", 1), .binding = mark("chosen", 0) },
        .{ .reference = mark("chosen", 2), .binding = mark("chosen", 0) },
    });
}

test "a loop label is hidden from the loop head" {
    const source = "fn run(flag: bool) void {\n" ++
        "    looped: while (head: {\n" ++
        "        break :looped flag;\n" ++
        "    }) {}\n" ++
        "}\n" ++
        "fn walk(items: []const u8) void {\n" ++
        "    walked: for (listed: {\n" ++
        "        break :walked items;\n" ++
        "    }) |_| {}\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("looped", 1), .binding = null },
        .{ .reference = mark("walked", 1), .binding = null },
    });
}

test "a then capture is hidden from the else branch" {
    const source = "fn branch(maybe: ?u8) u8 {\n" ++
        "    if (maybe) |value| {\n" ++
        "        return value;\n" ++
        "    } else {\n" ++
        "        return value;\n" ++
        "    }\n" ++
        "}\n" ++
        "fn loop(failing: anyerror!u8) void {\n" ++
        "    while (failing) |payload| {} else |failure| {\n" ++
        "        _ = failure;\n" ++
        "        _ = payload;\n" ++
        "    }\n" ++
        "}\n" ++
        "fn walk(items: []const u8) u8 {\n" ++
        "    return for (items) |item| {\n" ++
        "        break item;\n" ++
        "    } else item;\n" ++
        "}\n" ++
        "fn pick(failing: anyerror!u8) u16 {\n" ++
        "    return if (failing) |unwrapped| unwrapped else |code|" ++
        " @intFromError(code) + unwrapped;\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("value", 1), .binding = mark("value", 0) },
        .{ .reference = mark("value", 2), .binding = null },
        .{ .reference = mark("failure", 1), .binding = mark("failure", 0) },
        .{ .reference = mark("payload", 1), .binding = null },
        .{ .reference = mark("item;", 0), .binding = mark("item|", 0) },
        .{ .reference = mark("item;", 1), .binding = null },
        .{ .reference = mark("unwrapped", 1), .binding = mark("unwrapped", 0) },
        .{ .reference = mark("code", 1), .binding = mark("code", 0) },
        .{ .reference = mark("unwrapped", 2), .binding = null },
    });
}

test "a while capture reaches its continue expression" {
    const source = "fn run(maybe: ?u8) u8 {\n" ++
        "    var total: u8 = 0;\n" ++
        "    while (maybe) |value| : (total += value) {\n" ++
        "        return value;\n" ++
        "    } else |_| {}\n" ++
        "    return total;\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("value", 1), .binding = mark("value", 0) },
        .{ .reference = mark("value", 2), .binding = mark("value", 0) },
    });
}

test "a quoted identifier is the same name as its bare spelling" {
    const source = "const @\"alpha\" = 1;\n" ++
        "const beta = alpha;\n" ++
        "const gamma = @\"beta\";\n" ++
        "const @\"\\x64elta\" = 2;\n" ++
        "const epsilon = delta + @\"\\u{64}elta\";\n" ++
        "fn run(@\"held\": u8) u8 {\n" ++
        "    @\"marked\": {\n" ++
        "        break :marked;\n" ++
        "    }\n" ++
        "    return held;\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("alpha;", 0), .binding = mark("@\"alpha\"", 0) },
        .{ .reference = mark("@\"beta\"", 0), .binding = mark("beta", 0) },
        .{ .reference = mark("delta +", 0), .binding = mark("@\"\\x64", 0) },
        .{ .reference = mark("@\"\\u{64}", 0), .binding = mark("@\"\\x64", 0) },
        .{ .reference = mark("marked;", 0), .binding = mark("@\"marked\"", 0) },
        .{ .reference = mark("held;", 0), .binding = mark("@\"held\"", 0) },
    });
}

test "a bare primitive skips its quoted declaration while a label does not" {
    const source = "const @\"u8\" = 5;\n" ++
        "const @\"i7\" = 6;\n" ++
        "const @\"bool\" = 7;\n" ++
        "const kinds = .{ u8, i7, bool };\n" ++
        "const values = .{ @\"u8\", @\"i7\", @\"bool\" };\n";

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    const byte = try reference_find(&fixture, mark_offset(source, &mark("u8,", 0)));
    const signed = try reference_find(&fixture, mark_offset(source, &mark("i7,", 0)));
    const truth = try reference_find(&fixture, mark_offset(source, &mark("bool }", 0)));

    try std.testing.expect(byte.resolution == .builtin);
    try std.testing.expect(signed.resolution == .builtin);
    try std.testing.expect(truth.resolution == .builtin);

    try landings_expect(source, &.{
        .{ .reference = mark("@\"u8\"", 1), .binding = mark("@\"u8\"", 0) },
        .{ .reference = mark("@\"i7\"", 1), .binding = mark("@\"i7\"", 0) },
        .{ .reference = mark("@\"bool\"", 1), .binding = mark("@\"bool\"", 0) },
    });

    const labeled = "fn f() void {\n" ++
        "    @\"u8\": {\n" ++
        "        break :u8;\n" ++
        "    }\n" ++
        "}\n" ++
        "fn g() void {\n" ++
        "    u8: {\n" ++
        "        break :@\"u8\";\n" ++
        "    }\n" ++
        "}\n";

    try landings_expect(labeled, &.{
        .{ .reference = mark("u8;", 0), .binding = mark("@\"u8\":", 0) },
        .{ .reference = mark("@\"u8\";", 0), .binding = mark("u8:", 0) },
    });
}

test "a label is not reached across a function or container boundary" {
    const source = "fn run() void {\n" ++
        "    outer: {\n" ++
        "        const Nested = struct {\n" ++
        "            const early = inner: {\n" ++
        "                break :outer;\n" ++
        "            };\n" ++
        "            fn nested() void {\n" ++
        "                break :outer;\n" ++
        "            }\n" ++
        "        };\n" ++
        "        _ = Nested;\n" ++
        "        break :outer;\n" ++
        "    }\n" ++
        "}\n" ++
        "fn deferred() void {\n" ++
        "    kept: {\n" ++
        "        defer {\n" ++
        "            break :kept;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("outer", 1), .binding = null },
        .{ .reference = mark("outer", 2), .binding = null },
        .{ .reference = mark("outer", 3), .binding = mark("outer", 0) },
        .{ .reference = mark("kept", 1), .binding = null },
    });
}

test "a continue reaches only a loop or switch outside its else branch" {
    const source = "fn block() void {\n" ++
        "    while (true) {\n" ++
        "        plain: {\n" ++
        "            continue :plain;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "fn otherwise() void {\n" ++
        "    looped: while (true) {} else {\n" ++
        "        continue :looped;\n" ++
        "    }\n" ++
        "}\n" ++
        "fn broken() void {\n" ++
        "    walked: for (0..1) |_| {} else {\n" ++
        "        break :walked;\n" ++
        "    }\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("plain", 1), .binding = null },
        .{ .reference = mark("looped", 1), .binding = null },
        .{ .reference = mark("walked", 1), .binding = mark("walked", 0) },
    });
}

test "a parameter opens after its own type" {
    const source = "fn later(first: @TypeOf(second), second: u8) void {\n" ++
        "    _ = first;\n" ++
        "}\n" ++
        "fn itself(alone: @TypeOf(alone)) void {\n" ++
        "    _ = alone;\n" ++
        "}\n" ++
        "fn generic(comptime Element: type, element: Element) Element {\n" ++
        "    return element;\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("second", 0), .binding = null },
        .{ .reference = mark("first;", 0), .binding = mark("first", 0) },
        .{ .reference = mark("alone", 1), .binding = null },
        .{ .reference = mark("alone", 2), .binding = mark("alone", 0) },
        .{ .reference = mark("Element", 1), .binding = mark("Element", 0) },
        .{ .reference = mark("Element", 2), .binding = mark("Element", 0) },
        .{ .reference = mark("element;", 0), .binding = mark("element", 0) },
    });
}

test "a function type or a prototype without a body binds no parameter" {
    const source = "const Callback = fn (comptime Item: type, item: Item) void;\n" ++
        "extern fn external(code: u8) @TypeOf(code);\n" ++
        "fn run() void {\n" ++
        "    const Local = fn (local: u8) @TypeOf(local);\n" ++
        "    _ = Local;\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("Item", 1), .binding = null },
        .{ .reference = mark("code", 1), .binding = null },
        .{ .reference = mark("local", 1), .binding = null },
    });
}

test "a destructured name opens after the whole statement" {
    const source = "fn run() void {\n" ++
        "    const first, const second = .{ 1, first };\n" ++
        "    _ = second;\n" ++
        "    _ = first;\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("first", 1), .binding = null },
        .{ .reference = mark("second;", 0), .binding = mark("second", 0) },
        .{ .reference = mark("first;", 0), .binding = mark("first", 0) },
    });
}

test "a destructuring assignment writes every target" {
    const source = "fn run() void {\n" ++
        "    var first: u8 = 0;\n" ++
        "    var second: u8 = 0;\n" ++
        "    first, second = .{ 1, 2 };\n" ++
        "    _ = .{ first, second };\n" ++
        "}\n";

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    const stored = [_]Mark{ mark("first", 1), mark("second", 1) };
    const loaded = [_]Mark{ mark("first", 2), mark("second", 2) };

    for (&stored) |*held| {
        const reference = try reference_find(&fixture, mark_offset(source, held));

        try std.testing.expectEqual(Context.store, reference.context);
    }

    for (&loaded) |*held| {
        const reference = try reference_find(&fixture, mark_offset(source, held));

        try std.testing.expectEqual(Context.load, reference.context);
    }
}

test "a decltest name refers to the declaration it tests" {
    const source = "fn tested() void {}\n" ++
        "test tested {\n" ++
        "    tested();\n" ++
        "}\n" ++
        "test missing {}\n" ++
        "test \"named\" {}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("tested", 1), .binding = mark("tested", 0) },
        .{ .reference = mark("tested", 2), .binding = mark("tested", 0) },
        .{ .reference = mark("missing", 0), .binding = null },
    });
}

test "a tuple field is a type and a comptime field is a field" {
    const source = "const Element = u8;\n" ++
        "const Pair = struct { Element, Element };\n" ++
        "const Extern = extern struct { first: Element };\n" ++
        "const Held = struct {\n" ++
        "    comptime count: u8 = 3,\n" ++
        "    other: u8 = 0,\n" ++
        "};\n" ++
        "const Shade = enum { light, dark };\n" ++
        "const Choice = union(enum) { empty, full: u8 };\n";

    try landings_expect(source, &.{
        .{ .reference = mark("Element", 1), .binding = mark("Element", 0) },
        .{ .reference = mark("Element", 2), .binding = mark("Element", 0) },
        .{ .reference = mark("Element", 3), .binding = mark("Element", 0) },
    });

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);

    var fields: [8][]const u8 = undefined;
    var count: u32 = 0;

    for (fixture.semantic.binding_slice()) |binding| {
        if (binding.kind != .field) continue;

        fields[count] = binding.name.text(source);
        count += 1;
    }

    const expected = [_][]const u8{ "first", "count", "other", "light", "dark", "empty", "full" };

    try std.testing.expectEqual(expected.len, count);

    for (expected, fields[0..count]) |want, found| {
        try std.testing.expectEqualStrings(want, found);
    }
}

test "a wide enum binds every member and a wide tuple binds none" {
    const gpa = std.testing.allocator;
    const member_count = 2000;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(&limits_wide);
    defer fixture.deinit();

    try source.appendSlice(gpa, "const E = enum { m0");

    for (1..member_count) |index| try source.print(gpa, ",m{d}", .{index});

    try source.appendSlice(gpa, " };\n");

    const enum_outcome = try fixture.build(source.items);

    try std.testing.expectEqual(.complete, enum_outcome);
    try std.testing.expectEqual(member_count, binding_kind_count(&fixture, .field));

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "const T = struct { u8");

    for (1..member_count) |_| try source.appendSlice(gpa, ",u8");

    try source.appendSlice(gpa, " };\n");

    const tuple_outcome = try fixture.build(source.items);

    try std.testing.expectEqual(.complete, tuple_outcome);
    try std.testing.expectEqual(0, binding_kind_count(&fixture, .field));
}

test "a for loop and a parameter list longer than four thousand own tokens bind every name" {
    const gpa = std.testing.allocator;
    const name_count = 1500;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(&limits_wide);
    defer fixture.deinit();

    try source.appendSlice(gpa, "const a = [_]u8{1};\ntest {\n    for (a");

    for (1..name_count) |_| try source.appendSlice(gpa, ",a");

    try source.appendSlice(gpa, ") |v0");

    for (1..name_count) |index| try source.print(gpa, ",v{d}", .{index});

    try source.appendSlice(gpa, "| {}\n}\n");

    const loop_outcome = try fixture.build(source.items);

    try std.testing.expectEqual(.complete, loop_outcome);
    try std.testing.expectEqual(name_count, binding_kind_count(&fixture, .capture));

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "fn run(p0:u8");

    for (1..name_count) |index| try source.print(gpa, ",p{d}:u8", .{index});

    try source.appendSlice(gpa, ") void {}\n");

    const fn_outcome = try fixture.build(source.items);

    try std.testing.expectEqual(.complete, fn_outcome);
    try std.testing.expectEqual(name_count, binding_kind_count(&fixture, .parameter));
}

test "every import call with a literal path records a fact" {
    const source = "const std = @import(\"std\");\n" ++
        "const Widget = @import(\"lib.zig\").Widget;\n" ++
        "const Picked = if (true) @import(\"a.zig\") else @import(\"b.zig\");\n" ++
        "const Deep = @import(\"c.zig\").inner.Deep;\n" ++
        "const Typed: @import(\"d.zig\").Kind = undefined;\n" ++
        "test {\n" ++
        "    _ = @import(\"t.zig\");\n" ++
        "}\n" ++
        "comptime {\n" ++
        "    _ = @import(\"f.zig\");\n" ++
        "}\n";

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);
    try fixture.facts_expect(&.{
        "ImportNamed std std",
        "ImportNamed Widget lib.zig",
        "ImportSideEffect  a.zig",
        "ImportSideEffect  b.zig",
        "ImportNamed Deep c.zig",
        "ImportSideEffect  d.zig",
        "ImportSideEffect  t.zig",
        "ImportSideEffect  f.zig",
    });

    const facts = fixture.semantic.fact_slice();
    const widget = fixture.semantic.at(facts[1].binding.unwrap().?);
    const deep = fixture.semantic.at(facts[4].binding.unwrap().?);

    try std.testing.expectEqualStrings("std", facts[0].remote.text(source));
    try std.testing.expectEqualStrings("Widget", facts[1].remote.text(source));
    try std.testing.expectEqualStrings("Widget", widget.name.text(source));
    try std.testing.expectEqualStrings("inner.Deep", facts[4].remote.text(source));
    try std.testing.expectEqualStrings("Deep", deep.name.text(source));
    try std.testing.expectEqual(Fact.Placement.module, facts[4].placement);
    try std.testing.expectEqual(Fact.Placement.function_body, facts[6].placement);
    try std.testing.expectEqual(Fact.Placement.function_body, facts[7].placement);
}

test "a container declaration named underscore binds and quoted underscore reaches it" {
    const const_source = "const _ = 5;\n" ++
        "fn f() u8 {\n" ++
        "    return @\"_\";\n" ++
        "}\n" ++
        "test @\"_\" {}\n" ++
        "test _ {}\n";

    try landings_expect(const_source, &.{
        .{ .reference = mark("@\"_\"", 0), .binding = mark("_", 0) },
        .{ .reference = mark("@\"_\"", 1), .binding = mark("_", 0) },
        .{ .reference = mark("_", 3), .binding = null },
    });

    const fn_source = "fn _(x: u8) u8 {\n" ++
        "    return x + 1;\n" ++
        "}\n" ++
        "fn g() u8 {\n" ++
        "    return @\"_\"(1);\n" ++
        "}\n";

    try landings_expect(fn_source, &.{
        .{ .reference = mark("@\"_\"", 0), .binding = mark("_", 0) },
    });

    const variable_source = "var _: u8 = 5;\nfn f() u8 {\n    return @\"_\";\n}\n";

    try landings_expect(variable_source, &.{
        .{ .reference = mark("@\"_\"", 0), .binding = mark("_", 0) },
    });

    const nested_source = "const _ = 1;\n" ++
        "const S = struct {\n" ++
        "    const _ = 2;\n" ++
        "    fn f() u8 {\n" ++
        "        return @\"_\";\n" ++
        "    }\n" ++
        "};\n";

    try landings_expect(nested_source, &.{
        .{ .reference = mark("@\"_\"", 0), .binding = mark("_", 1) },
    });
}

test "parameter, capture, local, and non-exhaustive enum underscore stay discarded" {
    const source = "const _ = 5;\n" ++
        "const E = enum(u8) { a, _ };\n" ++
        "const S = struct { _: u8 };\n" ++
        "fn f(_: u8, maybe: ?u8) u8 {\n" ++
        "    const _ = 1;\n" ++
        "    if (maybe) |_| {\n" ++
        "        _ = 1;\n" ++
        "        return @\"_\";\n" ++
        "    }\n" ++
        "    _: {\n" ++
        "        break :_;\n" ++
        "    }\n" ++
        "    return @\"_\";\n" ++
        "}\n";

    try landings_expect(source, &.{
        .{ .reference = mark("@\"_\"", 0), .binding = mark("_", 0) },
        .{ .reference = mark("@\"_\"", 1), .binding = mark("_", 0) },
        .{ .reference = mark("_", 9), .binding = mark("_", 8) },
    });

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build(source);

    try std.testing.expectEqual(.complete, outcome);
    try std.testing.expectEqual(3, binding_kind_count(&fixture, .@"const"));
    try std.testing.expectEqual(0, binding_kind_count(&fixture, .capture));
    try std.testing.expectEqual(1, binding_kind_count(&fixture, .parameter));
    try std.testing.expectEqual(2, binding_kind_count(&fixture, .field));
    try std.testing.expectEqual(1, binding_kind_count(&fixture, .label));
}

test "primitives resolve builtin when globals are empty" {
    const source = "const a: u8 = 1;\n" ++
        "const b: u7 = 2;\n" ++
        "const c: i64 = 3;\n" ++
        "const d: i33 = 4;\n" ++
        "const e = true;\n" ++
        "const f = false;\n" ++
        "const g: ?u8 = null;\n" ++
        "const h: anyerror!void = undefined;\n" ++
        "const i: *const anyopaque = undefined;\n" ++
        "const j: comptime_int = 0;\n" ++
        "const k: comptime_float = 0.0;\n" ++
        "const l: c_int = 0;\n" ++
        "const m: type = noreturn;\n" ++
        "const @\"u8\" = 9;\n" ++
        "const n = .{ u8, @\"u8\", missing, @\"u7\" };\n";

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const outcome = try fixture.build_with(source, &.{});

    try std.testing.expectEqual(.complete, outcome);

    const builtins = [_]Mark{
        mark("u8 =", 0),
        mark("u7 =", 0),
        mark("i64 =", 0),
        mark("i33 =", 0),
        mark("true;", 0),
        mark("false;", 0),
        mark("null;", 0),
        mark("anyerror!", 0),
        mark("void =", 0),
        mark("undefined;", 0),
        mark("anyopaque =", 0),
        mark("comptime_int =", 0),
        mark("comptime_float =", 0),
        mark("c_int =", 0),
        mark("type =", 0),
        mark("noreturn;", 0),
        mark("u8, @", 0),
    };

    for (builtins) |item| {
        const reference = try reference_find(&fixture, mark_offset(source, &item));

        try std.testing.expectEqual(.builtin, reference.resolution);
    }

    const quoted_bound = try reference_find(&fixture, mark_offset(source, &mark("@\"u8\",", 0)));
    const missing = try reference_find(&fixture, mark_offset(source, &mark("missing,", 0)));
    const quoted_missing = try reference_find(&fixture, mark_offset(source, &mark("@\"u7\" }", 0)));

    try std.testing.expect(quoted_bound.resolution == .bound);
    try std.testing.expectEqual(.unresolved, missing.resolution);
    try std.testing.expectEqual(.unresolved, quoted_missing.resolution);
}

const blocks_source =
    \\fn run(one: usize) usize {
    \\    const held = one;
    \\    var kept: usize = held;
    \\
    \\    {
    \\        const held = kept;
    \\
    \\        kept = held;
    \\    }
    \\
    \\    const value = blk: {
    \\        const inner = kept;
    \\
    \\        break :blk inner;
    \\    };
    \\
    \\    var index: usize = 0;
    \\
    \\    while (index < value) : (index += 1) {
    \\        kept += index;
    \\    }
    \\
    \\    return kept + value;
    \\}
    \\
;

const captures_source =
    \\fn maybe(value: usize) ?usize {
    \\    return value;
    \\}
    \\
    \\fn risky(value: usize) !usize {
    \\    return value;
    \\}
    \\
    \\fn teardown(value: usize) void {
    \\    _ = value;
    \\}
    \\
    \\fn run(items: []const u8, seed: usize) usize {
    \\    var held = seed;
    \\
    \\    if (maybe(held)) |value| {
    \\        held = value;
    \\    }
    \\
    \\    held = risky(held) catch |err| {
    \\        teardown(seed);
    \\        _ = err;
    \\
    \\        return 0;
    \\    };
    \\
    \\    for (items, 0..) |item, index| {
    \\        held += item + index;
    \\    }
    \\
    \\    while (maybe(held)) |value| {
    \\        held = value;
    \\    }
    \\
    \\    switch (held) {
    \\        0 => held = 1,
    \\        else => |other| held = other,
    \\    }
    \\
    \\    return held;
    \\}
    \\
;

const containers_source =
    \\const Shade = enum {
    \\    light,
    \\    dark,
    \\};
    \\
    \\const Holder = struct {
    \\    field: usize,
    \\    shade: Shade,
    \\
    \\    fn build(one: usize) Holder {
    \\        return Holder{ .field = one, .shade = .light };
    \\    }
    \\
    \\    fn read(self: Holder) usize {
    \\        return self.field + TOP;
    \\    }
    \\};
    \\
    \\const Tagged = union(Shade) {
    \\    light: usize,
    \\    dark: usize,
    \\};
    \\
    \\const TOP: usize = 4;
    \\
    \\fn top() usize {
    \\    return TOP;
    \\}
    \\
;

const deferred_source =
    \\fn teardown(value: usize) void {
    \\    _ = value;
    \\}
    \\
    \\fn run(seed: usize) usize {
    \\    const held = seed;
    \\
    \\    defer teardown(held);
    \\    errdefer teardown(held);
    \\
    \\    comptime {
    \\        const early = 1;
    \\
    \\        _ = early;
    \\    }
    \\
    \\    return held;
    \\}
    \\
    \\test "named" {
    \\    const one = 1;
    \\
    \\    _ = one;
    \\}
    \\
;

const imports_source =
    \\const std = @import("std");
    \\const builtin = @import("builtin");
    \\const mem = std.mem;
    \\
    \\fn run(one: []const u8) usize {
    \\    return mem.len(one) + @intFromBool(builtin.is_test);
    \\}
    \\
;

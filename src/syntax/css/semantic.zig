const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const Facts = @import("../fact.zig").Facts;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Resource = @import("../tree.zig").Structure.Resource;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const camel_of = @import("../category.zig").camel_of;
const expression = @import("expression.zig");
const lex = @import("lex.zig").lex;
const raw_of = @import("../raw.zig").raw_of;
const walk = @import("../tree.zig").walk;
const word_in_folded = expression.word_in_folded;
const Tree = TreeType(Kind);

pub const Semantic = struct {
    bindings: ArrayType(Definition),
    facts: Facts,
    heads: ArrayType(u32),
    uses: ArrayType(Use),

    pub const Limits = struct {
        binding_count_max: u32,
        fact_count_max: u32,
        reference_count_max: u32,
        scope_count_max: u32,
    };

    pub fn init(
        semantic: *Semantic,
        gpa: std.mem.Allocator,
        limits: *const Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.binding_count_max > 0);
        assert(limits.fact_count_max > 0);
        assert(limits.reference_count_max > 0);
        assert(limits.scope_count_max > 0);

        semantic.bindings = try .init(gpa, limits.binding_count_max);
        errdefer semantic.bindings.deinit(gpa);

        semantic.facts = try .init(gpa, limits.fact_count_max);
        errdefer semantic.facts.deinit(gpa);

        semantic.heads = try .init(gpa, bucket_count_of(limits.binding_count_max));
        errdefer semantic.heads.deinit(gpa);

        semantic.uses = try .init(gpa, limits.reference_count_max);

        semantic.heads.fill(none);

        assert(semantic.heads.full());
        assert(semantic.count() == 0);
    }

    pub fn deinit(semantic: *Semantic, gpa: std.mem.Allocator) void {
        assert(semantic.heads.full());
        assert(std.math.isPowerOfTwo(semantic.heads.count()));

        semantic.uses.deinit(gpa);
        semantic.heads.deinit(gpa);
        semantic.facts.deinit(gpa);
        semantic.bindings.deinit(gpa);
        semantic.* = undefined;
    }

    pub fn build(
        semantic: *Semantic,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        tree: *const Tree,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        semantic.clear();

        var builder: Builder = .{
            .imports_closed = false,
            .outcome = .complete,
            .raw = raw,
            .semantic = semantic,
            .source = source,
            .tokens = tokens,
            .tree = tree,
        };

        builder.collect();
        semantic.resolve(source, tree);

        assert(semantic.count() <= tree.count());
        assert(semantic.uses.count() <= tree.count());

        return builder.outcome;
    }

    pub fn clear(semantic: *Semantic) void {
        assert(semantic.heads.full());

        @memset(semantic.heads.slice(), none);
        semantic.bindings.clear();
        semantic.facts.clear();
        semantic.uses.clear();

        assert(semantic.count() == 0);
        assert(semantic.uses.empty());
    }

    pub fn count(semantic: *const Semantic) u32 {
        const definition_count = semantic.bindings.count();

        assert(definition_count <= semantic.bindings.capacity());
        assert(definition_count < none);

        return definition_count;
    }

    pub fn definition_slice(semantic: *const Semantic) []const Definition {
        const definitions = semantic.bindings.const_slice();

        assert(definitions.len == semantic.count());
        if (definitions.len > 0) assert(definitions[definitions.len - 1].name.length > 0);

        return definitions;
    }

    pub fn fact_slice(semantic: *const Semantic) []const Fact {
        const facts = semantic.facts.slice();

        assert(facts.len <= semantic.facts.items.capacity());
        if (facts.len > 0) assert(facts[facts.len - 1].kind == .import_side_effect);

        return facts;
    }

    pub fn get(semantic: *const Semantic, index: ?u32) ?Definition {
        if (index) |held| assert(held < std.math.maxInt(u32));

        const held = index orelse return null;
        if (held >= semantic.count()) return null;

        const definition = semantic.bindings.get(held);

        assert(definition.name.length > 0);
        assert(definition.name_previous == none or definition.name_previous < held);

        return definition;
    }

    pub fn use_slice(semantic: *const Semantic) []const Use {
        const uses = semantic.uses.const_slice();

        assert(uses.len <= semantic.uses.capacity());
        if (uses.len > 0) assert(uses[uses.len - 1].definition_count <= semantic.count());

        return uses;
    }

    pub fn uses_of(semantic: *const Semantic, definition: ?u32) Uses {
        if (definition) |held| assert(held < semantic.count());

        assert(semantic.uses.count() <= semantic.uses.capacity());

        return .{ .definition = definition orelse none, .position = 0, .semantic = semantic };
    }

    fn bucket_of(semantic: *const Semantic, hash: u32) u32 {
        const bucket_count = semantic.heads.count();

        assert(std.math.isPowerOfTwo(bucket_count));

        const bucket = hash & (bucket_count - 1);

        assert(bucket < bucket_count);

        return bucket;
    }

    fn push_definition(semantic: *Semantic, definition: *const Definition) error{Truncated}!void {
        assert(definition.name_previous == none);
        assert(semantic.heads.full());

        if (definition.name.length == 0) return;
        if (semantic.bindings.full()) return error.Truncated;

        const index = semantic.count();
        const bucket = semantic.bucket_of(definition.name_hash);
        var held = definition.*;

        held.name_previous = semantic.heads.get(bucket);

        semantic.bindings.push(held);
        semantic.heads.slice()[bucket] = index;

        assert(semantic.count() == index + 1);
        assert(semantic.heads.get(bucket) == index);
    }

    fn resolve(semantic: *Semantic, source: []const u8, tree: *const Tree) void {
        assert(semantic.heads.full());
        assert(semantic.uses.count() <= semantic.uses.capacity());
        assert(source.len <= std.math.maxInt(u32));

        for (semantic.uses.slice()) |*use| {
            const collapse = use.kind == .font_family and tree.kind_at(use.node) != .string_value;
            const hash = name_hash_of(use.name.text(source), collapse);
            var position = semantic.heads.get(semantic.bucket_of(hash));
            var found: u32 = none;
            var match_count: u32 = 0;

            for (0..semantic.count() + 1) |_| {
                if (position == none) break;

                const definition = semantic.bindings.get(position);

                if (resolves(&definition, use, hash, source, tree)) {
                    found = position;
                    match_count += 1;
                }

                position = definition.name_previous;
            }

            assert(position == none);
            assert((found == none) == (match_count == 0));

            use.definition = found;
            use.definition_count = match_count;
        }
    }
};

pub const Definition = struct {
    kind: DefinitionKind,
    name: Span,
    name_hash: u32,
    name_previous: u32,
    node: u32,
};

pub const DefinitionKind = enum {
    class,
    custom_property,
    font_family,
    id,
    keyframes,

    pub fn reads(kind: DefinitionKind, use: UseKind) bool {
        const result = switch (kind) {
            .class, .id => false,
            .custom_property => use == .custom_property,
            .font_family => use == .font_family,
            .keyframes => use == .keyframes,
        };

        if (result) assert(std.mem.eql(u8, @tagName(kind), @tagName(use)));
        if (kind == .class) assert(!result);

        return result;
    }
};

pub const Use = struct {
    definition: u32,
    definition_count: u32,
    kind: UseKind,
    name: Span,
    node: u32,
};

pub const UseKind = enum {
    custom_property,
    font_family,
    keyframes,
};

const Uses = struct {
    definition: u32,
    position: u32,
    semantic: *const Semantic,

    pub fn next(uses: *Uses) ?u32 {
        const held = uses.semantic.use_slice();

        assert(uses.position <= held.len);

        for (uses.position..held.len) |index| {
            if (held[index].definition == uses.definition) {
                uses.position = @intCast(index + 1);

                assert(index < std.math.maxInt(u32));

                return @intCast(index);
            }
        }

        uses.position = @intCast(held.len);

        assert(uses.position == held.len);

        return null;
    }
};

const Builder = struct {
    imports_closed: bool,
    outcome: Structure,
    raw: []const Kind,
    semantic: *Semantic,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    const DeclarationNodes = struct {
        node: u32,
        property: u32,
    };

    const FontScan = struct {
        previous: ?u32 = null,
        saw_number: bool = false,
        saw_size: bool = false,
    };

    const FontStep = enum {
        advance,
        families_after,
        families_from,
        stop,
    };

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        var steps = walk(Tree, builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| builder.enter(node),
                .leave => {},
            }
        }

        assert(steps.node == null);
        assert(builder.semantic.count() <= builder.tree.count());
    }

    fn enter(builder: *Builder, node: u32) void {
        const definition_count = builder.semantic.count();

        assert(node < builder.tree.count());

        if (builder.kind_of(builder.parent_of(node)) == .stylesheet) {
            builder.track_import_position(node);
        }

        switch (builder.kind_of(node)) {
            .at_rule => builder.at_rule(node),
            .call_expression => builder.call(node),
            .class_name => builder.class(node),
            .declaration => builder.declaration(node),
            .id_name => builder.identifier(node),
            .import_statement => builder.import(node),
            .keyframes_name => builder.keyframes(node),
            else => {},
        }

        assert(builder.semantic.count() >= definition_count);
    }

    fn track_import_position(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.kind_of(builder.parent_of(node)) == .stylesheet);

        switch (builder.kind_of(node)) {
            .charset_statement, .import_statement => {},
            .at_rule => if (builder.child_of(node, .block) != null) {
                builder.imports_closed = true;
            },
            else => builder.imports_closed = true,
        }
    }

    fn keyword_is(builder: *const Builder, keyword: u32, word: []const u8) bool {
        assert(builder.kind_of(keyword) == .at_keyword);
        assert(word.len > 0);

        const text = builder.text_of(builder.span_of(keyword));

        assert(text[0] == '@');

        return expression.word_is(&.{ .text = text[1..], .word = word });
    }

    fn at_rule(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .at_rule);
        assert(node < builder.tree.count());

        const keyword = builder.child_of(node, .at_keyword) orelse return;
        if (!builder.keyword_is(keyword, "property")) return;

        const query = builder.child_of(node, .keyword_query) orelse return;
        const name = builder.span_of(query);
        if (!expression.is_custom_name(builder.text_of(name))) return;

        builder.define(.custom_property, name, query);
    }

    fn class(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .class_name);

        if (builder.kind_of(builder.parent_of(node)) != .class_selector) return;
        if (!builder.in_rule_selectors(node)) return;

        const name = builder.span_of(node);

        assert(name.end() <= builder.source.len);

        builder.define(.class, name, node);
    }

    fn identifier(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .id_name);

        if (builder.kind_of(builder.parent_of(node)) != .id_selector) return;
        if (!builder.in_rule_selectors(node)) return;

        const name = builder.span_of(node);

        assert(name.end() <= builder.source.len);

        builder.define(.id, name, node);
    }

    fn in_rule_selectors(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.tree.count() > 0);

        var held: ?u32 = builder.parent_of(node);

        for (0..builder.tree.count()) |_| {
            const current = held orelse return false;

            switch (builder.kind_of(current)) {
                .selector_query => return false,
                .selectors => return builder.kind_of(builder.parent_of(current)) == .rule_set,
                .block, .stylesheet => return false,
                else => held = builder.parent_of(current),
            }
        }

        return false;
    }

    fn keyframes(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .keyframes_name);

        const quoted = builder.child_of(node, .string_value);
        const name = if (quoted) |held| builder.unquoted(held) else builder.span_of(node);

        assert(name.end() <= builder.source.len);

        if (name.length == 0) return;

        if (quoted == null) {
            if (is_excluded_keyframes(builder.text_of(name))) return;
        }

        builder.define(.keyframes, name, node);
    }

    fn declaration(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .declaration);

        if (builder.rooted(node)) return;

        const held = builder.child_of(node, .property_name) orelse return;
        const name = builder.span_of(held);
        const property = builder.text_of(name);

        assert(held > node);

        if (expression.is_custom_name(property)) {
            builder.define(.custom_property, name, held);

            return;
        }

        const target: DeclarationNodes = .{ .node = node, .property = held };

        if (expression.word_is(&.{ .text = property, .word = "font-family" })) {
            builder.family(target);

            return;
        }

        if (expression.word_is(&.{ .text = property, .word = "font" })) {
            builder.font_shorthand(target);

            return;
        }

        if (expression.property_is(&.{ .text = property, .word = "animation-name" })) {
            builder.animation_names(target);

            return;
        }

        if (expression.property_is(&.{ .text = property, .word = "animation" })) {
            builder.animation_shorthand(target);
        }
    }

    fn family(builder: *Builder, target: DeclarationNodes) void {
        assert(builder.kind_of(target.node) == .declaration);
        assert(builder.kind_of(target.property) == .property_name);

        const defining = builder.faced(target.node);
        const held = builder.children(target.node);

        builder.family_list(&.{ .children = held, .defining = defining, .first = null });
    }

    fn font_shorthand(builder: *Builder, target: DeclarationNodes) void {
        assert(builder.kind_of(target.node) == .declaration);
        assert(builder.kind_of(target.property) == .property_name);

        if (builder.faced(target.node)) return;

        var held = builder.children(target.node);
        var scan: FontScan = .{};

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return;
            if (child == target.property) continue;

            switch (builder.font_shorthand_step(child, &scan)) {
                .advance => scan.previous = child,
                .families_after => {
                    builder.family_list(&.{ .children = held, .defining = false, .first = null });

                    return;
                },
                .families_from => {
                    builder.family_list(&.{ .children = held, .defining = false, .first = child });

                    return;
                },
                .stop => return,
            }
        }
    }

    fn font_shorthand_step(builder: *const Builder, child: u32, scan: *FontScan) FontStep {
        assert(child < builder.tree.count());

        const kind = builder.kind_of(child);

        assert(kind.is_node());

        if (kind == .important) return .stop;

        if (scan.previous) |before| {
            if (builder.has_slash_between(.{ .next = child, .previous = before })) {
                return .families_after;
            }
        }

        switch (kind) {
            .binary_expression => return .families_after,
            .call_expression => {
                scan.saw_size = true;

                return .advance;
            },
            .float_value, .integer_value => {
                if (builder.has_size_unit(child)) {
                    scan.saw_size = true;
                } else {
                    scan.saw_number = true;
                }

                return .advance;
            },
            .plain_value => return builder.font_shorthand_word(child, scan),
            .string_value => {
                const sized = scan.saw_size or scan.saw_number;
                if (!sized) return .stop;
                return .families_from;
            },
            else => return .advance,
        }
    }

    fn font_shorthand_word(builder: *const Builder, child: u32, scan: *FontScan) FontStep {
        assert(builder.kind_of(child) == .plain_value);
        assert(child < builder.tree.count());

        const word = builder.text_of(builder.span_of(child));
        if (std.mem.findScalar(u8, word, '/') != null) return .families_after;

        if (!scan.saw_size) {
            if (word_in_folded(&font_size_keywords, word)) {
                scan.saw_size = true;

                return .advance;
            }

            if (word_in_folded(&font_prefix_keywords, word)) return .advance;
            if (!scan.saw_number) return .stop;
        }

        return .families_from;
    }

    fn family_list(
        builder: *Builder,
        list: *const struct { children: Children, defining: bool, first: ?u32 },
    ) void {
        assert(builder.tree.count() > 0);
        if (list.first) |held| assert(held < builder.tree.count());

        const defining = list.defining;
        var held = list.children;
        var current: ?u32 = list.first orelse held.next();
        var run_start: ?u32 = null;
        var run_end: u32 = 0;

        for (0..builder.tree.count()) |_| {
            const child = current orelse break;

            current = held.next();

            switch (builder.kind_of(child)) {
                .plain_value => {
                    if (run_start) |start| {
                        if (builder.only_layout_between(.{ .next = child, .previous = run_end })) {
                            run_end = child;

                            continue;
                        }

                        builder.emit_family_run(.{ .first = start, .last = run_end }, defining);
                    }

                    run_start = child;
                    run_end = child;
                },
                .string_value => {
                    if (run_start) |start| {
                        builder.emit_family_run(.{ .first = start, .last = run_end }, defining);
                        run_start = null;
                    }

                    const name = builder.unquoted(child);
                    if (name.length == 0) continue;

                    if (defining) {
                        builder.define(.font_family, name, child);
                    } else {
                        builder.read(.font_family, name, child);
                    }
                },
                else => {
                    if (run_start) |start| {
                        builder.emit_family_run(.{ .first = start, .last = run_end }, defining);
                        run_start = null;
                    }
                },
            }
        }

        if (run_start) |start| {
            builder.emit_family_run(.{ .first = start, .last = run_end }, defining);
        }
    }

    fn emit_family_run(
        builder: *Builder,
        pair: struct { first: u32, last: u32 },
        defining: bool,
    ) void {
        assert(pair.first <= pair.last);
        assert(builder.kind_of(pair.first) == .plain_value);
        assert(builder.kind_of(pair.last) == .plain_value);

        const span_first = builder.span_of(pair.first);
        const span_last = builder.span_of(pair.last);
        if (span_last.end() <= span_first.offset) return;

        const name: Span = .{
            .length = span_last.end() - span_first.offset,
            .offset = span_first.offset,
        };

        if (pair.first == pair.last) {
            if (is_excluded_font_family(builder.text_of(name))) return;
        }

        if (defining) {
            builder.define(.font_family, name, pair.first);
        } else {
            builder.read(.font_family, name, pair.first);
        }
    }

    fn animation_names(builder: *Builder, target: DeclarationNodes) void {
        assert(builder.kind_of(target.node) == .declaration);
        assert(builder.kind_of(target.property) == .property_name);

        var held = builder.children(target.node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (child == target.property) continue;

            switch (builder.kind_of(child)) {
                .plain_value => {
                    const name = builder.span_of(child);
                    if (name.length == 0) continue;
                    if (is_excluded_keyframes(builder.text_of(name))) continue;

                    builder.read(.keyframes, name, child);
                },
                .string_value => {
                    const name = builder.unquoted(child);
                    if (name.length == 0) continue;

                    builder.read(.keyframes, name, child);
                },
                else => {},
            }
        }
    }

    fn animation_shorthand(builder: *Builder, target: DeclarationNodes) void {
        assert(builder.kind_of(target.node) == .declaration);
        assert(builder.kind_of(target.property) == .property_name);

        var held = builder.children(target.node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (child == target.property) continue;

            switch (builder.kind_of(child)) {
                .plain_value => {
                    const name = builder.span_of(child);
                    if (name.length == 0) continue;
                    if (is_animation_keyword(builder.text_of(name))) continue;

                    builder.read(.keyframes, name, child);
                },
                .string_value => {
                    const name = builder.unquoted(child);
                    if (name.length == 0) continue;

                    builder.read(.keyframes, name, child);
                },
                else => {},
            }
        }
    }

    fn has_size_unit(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const kind = builder.kind_of(node);

        assert(kind == .integer_value or kind == .float_value);

        const unit = builder.child_of(node, .unit_node) orelse return false;
        const text = builder.text_of(builder.span_of(unit));
        return !word_in_folded(&angle_units, text);
    }

    fn has_slash_between(builder: *const Builder, pair: struct { next: u32, previous: u32 }) bool {
        assert(pair.previous < pair.next);
        assert(pair.next < builder.tree.count());

        const start = builder.tree.at(pair.previous).token_end;
        const end = builder.tree.at(pair.next).token_start;

        assert(start <= end);
        assert(end <= builder.raw.len);

        for (start..end) |index| {
            if (builder.raw[index] == .slash) return true;
        }

        return false;
    }

    fn only_layout_between(
        builder: *const Builder,
        pair: struct { next: u32, previous: u32 },
    ) bool {
        assert(pair.previous < pair.next);
        assert(pair.next < builder.tree.count());

        const start = builder.tree.at(pair.previous).token_end;
        const end = builder.tree.at(pair.next).token_start;

        assert(start <= end);
        assert(end <= builder.raw.len);

        for (start..end) |index| {
            const kind = builder.raw[index];
            const layout = kind == .comment or kind == .newline;
            if (!layout) return false;
        }

        return true;
    }

    fn faced(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .declaration);

        const block = builder.parent_of(node);
        const rule = builder.parent_of(block);
        if (builder.kind_of(rule) != .at_rule) return false;

        const keyword = builder.child_of(rule, .at_keyword) orelse return false;
        return builder.keyword_is(keyword, "font-face");
    }

    fn rooted(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        var held: ?u32 = node;

        for (0..builder.tree.count()) |_| {
            const current = held orelse return false;

            if (builder.kind_of(current) == .declaration) {
                return builder.kind_of(builder.parent_of(current)) == .stylesheet;
            }

            held = builder.parent_of(current);
        }

        return false;
    }

    fn names(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const kind = builder.kind_of(node);
        const result = kind == .plain_value or kind == .string_value;

        if (result) assert(kind != .error_node);

        return result;
    }

    fn call(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .call_expression);

        if (builder.rooted(node)) return;

        const function = builder.child_of(node, .function_name) orelse return;

        if (!expression.word_is(&.{
            .text = builder.text_of(builder.span_of(function)),
            .word = "var",
        })) return;

        const arguments = builder.child_of(node, .arguments) orelse return;
        var held = builder.children(arguments);

        assert(arguments > node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return;
            if (builder.kind_of(child) != .plain_value) continue;

            const name = builder.span_of(child);
            if (!expression.is_custom_name(builder.text_of(name))) continue;

            builder.read(.custom_property, name, child);

            return;
        }
    }

    fn import(builder: *Builder, node: u32) void {
        const fact_count = builder.semantic.facts.count();

        assert(builder.kind_of(node) == .import_statement);

        if (builder.kind_of(builder.parent_of(node)) != .stylesheet) return;
        if (builder.imports_closed) return;

        const specifier = builder.specifier_of(node);
        if (std.meta.eql(specifier, Span.empty)) return;

        builder.semantic.facts.push(.{
            .binding = .none,
            .kind = .import_side_effect,
            .local = .empty,
            .remote = .empty,
            .specifier = specifier,
        }) catch |err| switch (err) {
            error.Truncated => builder.truncate(.facts),
        };

        if (builder.outcome == .complete) assert(builder.semantic.facts.count() == fact_count + 1);
    }

    fn specifier_of(builder: *const Builder, node: u32) Span {
        assert(builder.kind_of(node) == .import_statement);

        const first = builder.tree.child_first_of(node) orelse return .empty;

        switch (builder.kind_of(first)) {
            .string_value => return builder.unquoted(first),
            .call_expression => {
                const function = builder.child_of(first, .function_name) orelse return .empty;
                const name = builder.text_of(builder.span_of(function));
                if (!expression.word_is(&.{ .text = name, .word = "url" })) return .empty;

                const arguments = builder.child_of(first, .arguments) orelse return .empty;
                var held = builder.children(arguments);

                assert(arguments > first);

                for (0..builder.tree.count()) |_| {
                    const child = held.next() orelse break;
                    if (builder.names(child)) return builder.unquoted(child);
                }

                return .empty;
            },
            else => return .empty,
        }
    }

    fn define(builder: *Builder, kind: DefinitionKind, name: Span, node: u32) void {
        assert(name.end() <= builder.source.len);
        assert(node < builder.tree.count());

        const collapse = kind == .font_family and builder.kind_of(node) != .string_value;

        builder.semantic.push_definition(&.{
            .kind = kind,
            .name = name,
            .name_hash = name_hash_of(builder.text_of(name), collapse),
            .name_previous = none,
            .node = node,
        }) catch |err| switch (err) {
            error.Truncated => builder.truncate(.bindings),
        };
    }

    fn read(builder: *Builder, kind: UseKind, name: Span, node: u32) void {
        assert(name.end() <= builder.source.len);
        assert(node < builder.tree.count());

        if (builder.semantic.uses.full()) {
            builder.truncate(.references);

            return;
        }

        builder.semantic.uses.push(.{
            .definition = none,
            .definition_count = 0,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn truncate(builder: *Builder, resource: Resource) void {
        assert(builder.outcome != .too_deep);

        if (builder.outcome == .complete) builder.outcome = .{ .truncated = resource };

        assert(builder.outcome == .truncated);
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

    fn child_of(builder: *const Builder, node: ?u32, kind: Kind) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const parent = node orelse return null;

        assert(parent < builder.tree.count());
        assert(kind.is_node());

        var held = builder.children(parent);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return null;
            if (builder.kind_of(child) == kind) return child;
        }

        return null;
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

    fn text_of(builder: *const Builder, name: Span) []const u8 {
        assert(name.end() <= builder.source.len);

        const text = name.text(builder.source);

        assert(text.len == name.length);

        return text;
    }

    fn unquoted(builder: *const Builder, node: u32) Span {
        assert(node < none);

        const held = builder.span_of(node);
        if (builder.kind_of(node) != .string_value) return held;
        if (held.length < 2) return held;

        const inner: Span = .{ .length = held.length - 2, .offset = held.offset + 1 };

        assert(inner.end() < held.end());
        assert(inner.offset > held.offset);

        return inner;
    }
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

const NamePoints = struct {
    collapse: bool,
    name: expression.Name,

    fn init(text: []const u8, collapse: bool) NamePoints {
        assert(text.len <= std.math.maxInt(u32));
        assert(text.len < none);

        return .{ .collapse = collapse, .name = .{ .offset = 0, .text = text } };
    }

    fn next(points: *NamePoints) ?u21 {
        assert(points.name.offset <= points.name.text.len);
        assert(points.name.text.len < none);

        if (points.collapse) {
            const start = points.name.offset;

            points.skip_separators();

            if (points.name.offset > start) {
                if (points.name.offset == points.name.text.len) return null;
                return ' ';
            }
        }

        points.skip_continuations();

        return points.name.next();
    }

    fn skip_continuations(points: *NamePoints) void {
        const text = points.name.text;

        assert(points.name.offset <= text.len);

        for (points.name.offset..text.len) |_| {
            const offset = points.name.offset;
            const width = expression.continuation_width(text, offset);
            if (width == 0) return;

            points.name.offset += width;

            assert(points.name.offset <= text.len);
        }
    }

    fn skip_separators(points: *NamePoints) void {
        const text = points.name.text;

        assert(points.collapse);
        assert(points.name.offset <= text.len);

        for (points.name.offset..text.len + 1) |_| {
            if (points.name.offset == text.len) return;

            if (std.ascii.isWhitespace(text[points.name.offset])) {
                points.name.offset += 1;

                continue;
            }

            if (!std.mem.startsWith(u8, text[points.name.offset..], "/*")) return;

            points.skip_comment();
        }
    }

    fn skip_comment(points: *NamePoints) void {
        const text = points.name.text;
        const start = points.name.offset + 2;

        assert(points.collapse);
        assert(start <= text.len);

        const end = std.mem.findPos(u8, text, start, "*/") orelse {
            points.name.offset = @intCast(text.len);

            return;
        };

        points.name.offset = @intCast(end + 2);
    }
};

const angle_units = [_][]const u8{
    "deg",
    "grad",
    "rad",
    "turn",
};

const animation_keywords = [_][]const u8{
    "alternate",
    "alternate-reverse",
    "auto",
    "backwards",
    "both",
    "ease",
    "ease-in",
    "ease-in-out",
    "ease-out",
    "forwards",
    "infinite",
    "linear",
    "none",
    "normal",
    "paused",
    "reverse",
    "running",
    "step-end",
    "step-start",
};

const css_wide_keywords = [_][]const u8{
    "inherit",
    "initial",
    "revert",
    "revert-layer",
    "unset",
};

const font_prefix_keywords = [_][]const u8{
    "bold",
    "bolder",
    "condensed",
    "expanded",
    "extra-condensed",
    "extra-expanded",
    "italic",
    "lighter",
    "normal",
    "oblique",
    "semi-condensed",
    "semi-expanded",
    "small-caps",
    "ultra-condensed",
    "ultra-expanded",
};

const font_size_keywords = [_][]const u8{
    "large",
    "larger",
    "medium",
    "small",
    "smaller",
    "x-large",
    "x-small",
    "xx-large",
    "xx-small",
    "xxx-large",
};

const generic_font_families = [_][]const u8{
    "cursive",
    "emoji",
    "fangsong",
    "fantasy",
    "math",
    "monospace",
    "sans-serif",
    "serif",
    "system-ui",
    "ui-monospace",
    "ui-rounded",
    "ui-sans-serif",
    "ui-serif",
};

const bucket_count_min: u32 = 16;
const none: u32 = std.math.maxInt(u32);

comptime {
    assert(std.math.isPowerOfTwo(bucket_count_min));
    assert(bucket_count_min < none);
}

fn bucket_count_of(definition_count_max: u32) u32 {
    assert(definition_count_max > 0);
    assert(definition_count_max <= 1 << 31);

    const power = std.math.ceilPowerOfTwoAssert(u32, definition_count_max);
    const bucket_count = @max(power, bucket_count_min);

    assert(std.math.isPowerOfTwo(bucket_count));
    assert(bucket_count >= definition_count_max);

    return bucket_count;
}

fn name_hash_of(text: []const u8, collapse: bool) u32 {
    assert(text.len < none);

    var hasher = std.hash.Fnv1a_32.init();
    var points = NamePoints.init(text, collapse);
    var bytes: [4]u8 = undefined;

    for (0..text.len + 1) |_| {
        const point = points.next() orelse break;
        const width = std.unicode.utf8Encode(point, &bytes) catch unreachable;

        assert(width <= bytes.len);

        hasher.update(bytes[0..width]);
    }

    assert(points.name.offset == text.len);

    return hasher.final();
}

fn name_eql(options: *const struct {
    left: []const u8,
    left_collapse: bool,
    right: []const u8,
    right_collapse: bool,
}) bool {
    assert(options.left.len < none);
    assert(options.right.len < none);

    var left_points = NamePoints.init(options.left, options.left_collapse);
    var right_points = NamePoints.init(options.right, options.right_collapse);

    for (0..options.left.len + options.right.len + 1) |_| {
        const left_point = left_points.next();
        if (left_point != right_points.next()) return false;
        if (left_point == null) return true;
    }

    return false;
}

fn is_animation_keyword(word: []const u8) bool {
    assert(word.len <= std.math.maxInt(u32));
    assert(animation_keywords.len > 0);

    if (word_in_folded(&animation_keywords, word)) return true;
    return word_in_folded(&css_wide_keywords, word);
}

fn is_excluded_font_family(word: []const u8) bool {
    assert(word.len <= std.math.maxInt(u32));
    assert(generic_font_families.len > 0);

    if (word_in_folded(&generic_font_families, word)) return true;
    return word_in_folded(&css_wide_keywords, word);
}

fn is_excluded_keyframes(word: []const u8) bool {
    assert(word.len <= std.math.maxInt(u32));
    assert(css_wide_keywords.len > 0);

    if (expression.word_is(&.{ .text = word, .word = "none" })) return true;
    return word_in_folded(&css_wide_keywords, word);
}

pub fn names_match(
    definition: *const Definition,
    use: *const Use,
    source: []const u8,
    tree: *const Tree,
) bool {
    assert(definition.name.end() <= source.len);
    assert(use.name.end() <= source.len);

    const phrased = use.kind == .font_family;
    const left_collapse = phrased and tree.kind_at(definition.node) != .string_value;
    const right_collapse = phrased and tree.kind_at(use.node) != .string_value;

    return name_eql(&.{
        .left = definition.name.text(source),
        .left_collapse = left_collapse,
        .right = use.name.text(source),
        .right_collapse = right_collapse,
    });
}

fn resolves(
    definition: *const Definition,
    use: *const Use,
    hash: u32,
    source: []const u8,
    tree: *const Tree,
) bool {
    assert(definition.name.length > 0);
    assert(use.name.end() <= source.len);

    if (definition.name_hash != hash) return false;
    if (!definition.kind.reads(use.kind)) return false;
    return names_match(definition, use, source, tree);
}

test "a font face defines a family and a rule reads one" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_fonts));
    try fixture.expect_rows(.definitions, &.{ "FontFamily Scylla", "Class card" });
    try fixture.expect_rows(.uses, &.{"Scylla FontFamily reads 0 of 1"});
    try fixture.expect_rows(.facts, &.{});
}

test "a keyframes statement defines a name an animation name reads" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_keyframes));
    try fixture.expect_rows(.definitions, &.{ "Keyframes slide", "Class card", "Class panel" });
    try fixture.expect_rows(.uses, &.{ "slide Keyframes reads 0 of 1", "missing Keyframes none" });
    try fixture.expect_rows(.facts, &.{});
}

test "a custom property use reads every declaration of its name" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_properties));

    try fixture.expect_rows(.definitions, &.{
        "CustomProperty --brand",
        "CustomProperty --space",
        "Class card",
        "CustomProperty --brand",
    });

    try fixture.expect_rows(.uses, &.{
        "--brand CustomProperty reads 0 of 2",
        "--space CustomProperty reads 1 of 1",
        "--missing CustomProperty none",
    });

    try fixture.expect_rows(.facts, &.{});

    const missing_definition: ?u32 = null;
    var brand = fixture.semantic.uses_of(0);
    const brand_first = brand.next();
    const brand_second = brand.next();
    var missing = fixture.semantic.uses_of(missing_definition);
    const missing_first = missing.next();
    const missing_second = missing.next();

    try std.testing.expectEqual(0, brand_first.?);
    try std.testing.expectEqual(null, brand_second);
    try std.testing.expectEqual(2, missing_first.?);
    try std.testing.expectEqual(null, missing_second);
    try std.testing.expectEqual(0, fixture.semantic.get(3).?.name_previous);
    try std.testing.expectEqual(null, fixture.semantic.get(missing_definition));
    try std.testing.expectEqual(null, fixture.semantic.get(4));
}

test "a selector defines each class and id it names and no pseudo class" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_selectors));

    try fixture.expect_rows(.definitions, &.{
        "Class card",
        "Class inner",
        "Id main",
        "Class card",
        "Id footer",
    });

    try fixture.expect_rows(.uses, &.{});

    try fixture.expect_rows(.facts, &.{
        "ImportSideEffect reset.css",
        "ImportSideEffect theme.css",
    });
}

test "a family name keeps the space its escape holds" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_escape));

    try fixture.expect_rows(.definitions, &.{
        "FontFamily Font Awesome\\ 5 Brands",
        "Class fab",
    });

    try fixture.expect_rows(.uses, &.{"Font Awesome\\ 5 Brands FontFamily reads 0 of 1"});
}

test "a declaration outside every rule declares and reads nothing" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_rootless));
    try fixture.expect_rows(.definitions, &.{ "Class card", "CustomProperty --kept" });
    try fixture.expect_rows(.uses, &.{"--kept CustomProperty reads 1 of 1"});
}

test "a custom property holding a block defines its name and reads what the block reads" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_block_value));

    try fixture.expect_rows(.definitions, &.{
        "CustomProperty --theme",
        "CustomProperty --after",
        "CustomProperty --line",
    });

    try fixture.expect_rows(.uses, &.{"--line CustomProperty reads 2 of 1"});
}

test "a keyframes name that opens with an escape is defined and read" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_escaped_keyframes));
    try fixture.expect_rows(.definitions, &.{ "Keyframes \\@spin", "Class a" });
    try fixture.expect_rows(.uses, &.{"\\@spin Keyframes reads 0 of 1"});
}

test "a custom property whose name holds escapes is defined and read whole" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_escaped_property));

    try fixture.expect_rows(.definitions, &.{
        "CustomProperty --a\\.b\\.c",
        "CustomProperty --plain",
        "Class a",
    });

    try fixture.expect_rows(.uses, &.{"--a\\.b\\.c CustomProperty reads 0 of 1"});
}

test "a keyframes name written as a string is defined by what it quotes" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source_quoted_keyframes));
    try fixture.expect_rows(.definitions, &.{ "Keyframes fade", "Class a", "Class b" });

    try fixture.expect_rows(.uses, &.{
        "fade Keyframes reads 0 of 1",
        "fade Keyframes reads 0 of 1",
    });
}

test "every use that names a definition names one it can read" {
    for (every_fixture) |source| {
        var fixture: Fixture = undefined;

        try fixture.init(&limits_fixture);
        defer fixture.deinit();

        try std.testing.expectEqual(.complete, try fixture.build(source));

        for (fixture.semantic.use_slice()) |use| {
            if (use.definition == none) {
                try std.testing.expectEqual(0, use.definition_count);

                continue;
            }

            const definition = fixture.semantic.get(use.definition).?;

            try std.testing.expect(definition.kind.reads(use.kind));
            try std.testing.expect(names_match(&definition, &use, source, &fixture.tree));
            try std.testing.expect(use.definition_count > 0);
        }
    }
}

test "uppercase at rules, properties, and var calls resolve like lowercase" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const source =
        \\@IMPORT url(a.css);
        \\@KEYFRAMES spin { from { opacity: 0; } }
        \\@Font-Face { FONT-FAMILY: Scylla; }
        \\@PROPERTY --accent { syntax: "*"; }
        \\a {
        \\    ANIMATION-NAME: spin;
        \\    ANIMATION: 1s spin;
        \\    FONT-FAMILY: Scylla;
        \\    FONT: 12px/1.5 Scylla;
        \\    color: VAR(--accent);
        \\}
        \\
    ;

    try std.testing.expectEqual(.complete, try fixture.build(source));

    try fixture.expect_rows(.definitions, &.{
        "Keyframes spin",
        "FontFamily Scylla",
        "CustomProperty --accent",
    });

    try fixture.expect_rows(.uses, &.{
        "spin Keyframes reads 0 of 1",
        "spin Keyframes reads 0 of 1",
        "Scylla FontFamily reads 1 of 1",
        "Scylla FontFamily reads 1 of 1",
        "--accent CustomProperty reads 2 of 1",
    });

    try fixture.expect_rows(.facts, &.{"ImportSideEffect a.css"});
}

test "unquoted multi-word font families collapse whitespace and skip generic keywords" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const source =
        \\@font-face { font-family: My Font; }
        \\@font-face { font-family: "Other Font"; }
        \\a {
        \\    font-family:
        \\        "My Font",
        \\        My  Font,
        \\        Other  Font,
        \\        serif,
        \\        sans-serif,
        \\        monospace,
        \\        cursive,
        \\        fantasy,
        \\        system-ui,
        \\        ui-serif,
        \\        ui-sans-serif,
        \\        ui-monospace,
        \\        ui-rounded,
        \\        math,
        \\        emoji,
        \\        fangsong,
        \\        inherit,
        \\        initial,
        \\        unset,
        \\        revert,
        \\        revert-layer;
        \\}
        \\b { font-family: "serif", "inherit"; }
        \\c { animation-name: none, inherit, initial, unset, revert, revert-layer, "none"; }
        \\
    ;

    try std.testing.expectEqual(.complete, try fixture.build(source));

    try fixture.expect_rows(.definitions, &.{
        "FontFamily My Font",
        "FontFamily Other Font",
    });

    try fixture.expect_rows(.uses, &.{
        "My Font FontFamily reads 0 of 1",
        "My  Font FontFamily reads 0 of 1",
        "Other  Font FontFamily reads 1 of 1",
        "serif FontFamily none",
        "inherit FontFamily none",
        "none Keyframes none",
    });
}

test "animation and font shorthands and @property register and resolve names" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const source =
        \\@keyframes k { from { opacity: 0; } }
        \\@keyframes j { to { opacity: 1; } }
        \\@font-face { font-family: X; }
        \\@font-face { font-family: "My Font"; }
        \\@property --c { syntax: "<color>"; inherits: false; initial-value: red; }
        \\a {
        \\    animation: k 1s linear;
        \\    animation: 1s k, 2s j;
        \\    animation: 1s ease-in-out infinite alternate forwards running none;
        \\    animation: "k" 200ms steps(4, end) paused both reverse;
        \\    font: 12px/1.5 X, serif;
        \\    font: italic bold 14px/1.4 My  Font, sans-serif;
        \\    font: 700 italic 1rem "My Font", monospace;
        \\    font: menu;
        \\    font: caption;
        \\    font: inherit;
        \\    color: var(--c);
        \\}
        \\
    ;

    try std.testing.expectEqual(.complete, try fixture.build(source));

    try fixture.expect_rows(.definitions, &.{
        "Keyframes k",
        "Keyframes j",
        "FontFamily X",
        "FontFamily My Font",
        "CustomProperty --c",
    });

    try fixture.expect_rows(.uses, &.{
        "k Keyframes reads 0 of 1",
        "k Keyframes reads 0 of 1",
        "j Keyframes reads 1 of 1",
        "k Keyframes reads 0 of 1",
        "X FontFamily reads 2 of 1",
        "My  Font FontFamily reads 3 of 1",
        "My Font FontFamily reads 3 of 1",
        "--c CustomProperty reads 4 of 1",
    });
}

test "misplaced or malformed imports record no import facts while valid ones do" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const valid =
        \\@charset "utf-8";
        \\@layer reset, base;
        \\@import "a.css";
        \\@import url("b.css") layer(base);
        \\@import URL(c.css) screen;
        \\a { color: red; }
        \\@import "late.css";
        \\
    ;

    try std.testing.expectEqual(.complete, try fixture.build(valid));
    try fixture.expect_rows(.facts, &.{
        "ImportSideEffect a.css",
        "ImportSideEffect b.css",
        "ImportSideEffect c.css",
    });

    const invalid_cases = [_][]const u8{
        "a{} @import \"x.css\";",
        "a{@import \"x.css\";}",
        "@media screen{@import \"x.css\";}",
        "@layer base { a { color: red; } } @import \"x.css\";",
        "@import foo(x.css);",
        "@import layer(x);",
        "@import 1px \"x.css\";",
        "@import u;",
    };

    for (invalid_cases) |source| {
        try std.testing.expectEqual(.complete, try fixture.build(source));
        try fixture.expect_rows(.facts, &.{});
    }
}

test "a table that fills reports rather than grows" {
    var fixture: Fixture = undefined;

    try fixture.init(&.{
        .binding_count_max = 2,
        .fact_count_max = 1,
        .reference_count_max = 2,
        .scope_count_max = 1,
    });

    defer fixture.deinit();

    try std.testing.expect(try fixture.build(source_selectors) != .complete);
}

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

        fixture.tokens = try .init(gpa, fixture_token_count_max);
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
        assert(source.len > 0);

        fixture.source = source;

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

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
        );
    }

    fn expect_rows(fixture: *const Fixture, table: Table, expected: []const []const u8) !void {
        const row_count = switch (table) {
            .definitions => fixture.semantic.definition_slice().len,
            .facts => fixture.semantic.fact_slice().len,
            .uses => fixture.semantic.use_slice().len,
        };

        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, row_count);

        for (expected, 0..) |wanted, index| {
            var buffer: [row_bytes_max]u8 = undefined;
            const row = try fixture.row_of(table, @intCast(index), &buffer);

            try std.testing.expectEqualStrings(wanted, row);
        }
    }

    fn row_of(fixture: *const Fixture, table: Table, index: u32, buffer: []u8) ![]const u8 {
        assert(index < none);

        const source = fixture.source;

        assert(buffer.len == row_bytes_max);

        switch (table) {
            .definitions => {
                const definition = fixture.semantic.definition_slice()[index];
                const name = definition.name.text(source);

                return std.mem.print(buffer, "{s} {s}", .{ title_of(definition.kind), name });
            },
            .facts => {
                const fact = fixture.semantic.fact_slice()[index];
                const specifier = fact.specifier.text(source);

                return std.mem.print(buffer, "{s} {s}", .{ fact.kind.name(), specifier });
            },
            .uses => return fixture.use_row(index, buffer),
        }
    }

    fn use_row(fixture: *const Fixture, index: u32, buffer: []u8) ![]const u8 {
        assert(index < none);

        const use = fixture.semantic.use_slice()[index];
        const name = use.name.text(fixture.source);
        const title = title_of(use.kind);

        assert(buffer.len == row_bytes_max);

        if (use.definition == none) {
            assert(use.definition_count == 0);

            return std.mem.print(buffer, "{s} {s} none", .{ name, title });
        }

        return std.mem.print(buffer, "{s} {s} reads {d} of {d}", .{
            name,
            title,
            use.definition,
            use.definition_count,
        });
    }
};

const Events = EventsType(Kind);

const Table = enum {
    definitions,
    facts,
    uses,
};

const fixture_error_count_max: u32 = 1 << 8;
const fixture_event_count_max: u32 = 1 << 16;
const fixture_token_count_max: u32 = 1 << 14;
const row_bytes_max = 128;

const limits_fixture: Semantic.Limits = .{
    .binding_count_max = 1 << 10,
    .fact_count_max = 1 << 10,
    .reference_count_max = 1 << 10,
    .scope_count_max = 1 << 10,
};

const every_fixture = [_][]const u8{
    source_block_value,
    source_escaped_keyframes,
    source_escaped_property,
    source_fonts,
    source_keyframes,
    source_properties,
    source_quoted_keyframes,
    source_rootless,
    source_selectors,
};

const source_block_value =
    \\:root {
    \\    --theme: {
    \\        border: 1px solid var(--line);
    \\        font-family: Inner;
    \\    };
    \\    --after: {color: red;} --swallowed: blue;
    \\    --line: gray;
    \\}
    \\
;

const source_escaped_keyframes =
    \\@keyframes \@spin {
    \\    from {
    \\        opacity: 0;
    \\    }
    \\}
    \\
    \\.a {
    \\    animation-name: \@spin;
    \\}
    \\
;

const source_escaped_property =
    \\:root {
    \\    --a\.b\.c: #fcba03;
    \\    --plain: red;
    \\}
    \\
    \\.a {
    \\    color: var(--a\.b\.c);
    \\}
    \\
;

const source_escape = "@font-face { font-family: Font Awesome\\ 5 Brands; }\n" ++
    ".fab { font-family: Font Awesome\\ 5 Brands; }\n";

const source_fonts =
    \\@font-face {
    \\    font-family: "Scylla";
    \\    src: url(scylla.woff2);
    \\}
    \\
    \\.card {
    \\    font-family: "Scylla", serif;
    \\}
    \\
;

const source_keyframes =
    \\@keyframes slide {
    \\    from {
    \\        opacity: 0;
    \\    }
    \\
    \\    to {
    \\        opacity: 1;
    \\    }
    \\}
    \\
    \\.card {
    \\    animation-name: slide;
    \\}
    \\
    \\.panel {
    \\    animation-name: missing;
    \\}
    \\
;

const source_properties =
    \\:root {
    \\    --brand: #123456;
    \\    --space: 4px;
    \\}
    \\
    \\.card {
    \\    color: var(--brand);
    \\    padding: var(--space, 2px);
    \\    margin: var(--missing);
    \\    --brand: #654321;
    \\}
    \\
;

const source_quoted_keyframes =
    \\@keyframes "fade" {
    \\    from {
    \\        opacity: 0;
    \\    }
    \\}
    \\
    \\@keyframes "" {
    \\    to {
    \\        opacity: 1;
    \\    }
    \\}
    \\
    \\.a {
    \\    animation-name: fade;
    \\}
    \\
    \\.b {
    \\    animation-name: "fade";
    \\}
    \\
;

const source_rootless =
    \\--loose: red;
    \\color: var(--loose);
    \\
    \\.card {
    \\    --kept: blue;
    \\    color: var(--kept);
    \\}
    \\
;

const source_selectors =
    \\@import "reset.css";
    \\@import url("theme.css");
    \\
    \\.card > .inner,
    \\#main .card:hover {
    \\    color: red;
    \\}
    \\
    \\#footer::before {
    \\    content: "";
    \\}
    \\
;

fn title_of(value: anytype) []const u8 {
    comptime assert(@typeInfo(@TypeOf(value)) == .@"enum");

    const title: []const u8 = switch (value) {
        inline else => |tag| comptime camel_of(@tagName(tag)),
    };

    assert(title.len > 0);
    assert(std.ascii.isUpper(title[0]));

    return title;
}

test "a vendor prefix on an animation property still reads keyframes names" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const properties = [_][]const u8{
        "-webkit-animation-name:k",
        "-moz-animation-name:k",
        "-o-animation-name:k",
        "-WEBKIT-Animation-Name:k",
        "-webkit-animation:k 1s",
        "-moz-animation:1s k",
        "-o-animation:1s ease k",
        "animation-n\\61me:k",
    };

    for (properties) |property| {
        const parts = [_][]const u8{ "@-webkit-keyframes k{} a{", property, "}" };
        const source = try std.mem.concat(gpa, u8, &parts);
        defer gpa.free(source);

        try std.testing.expectEqual(.complete, try fixture.build(source));
        try fixture.expect_rows(.uses, &.{"k Keyframes reads 0 of 1"});
    }

    const others = [_][]const u8{
        "--animation:k",
        "--webkit-animation:k",
        "animation-names:k",
        "x-animation:k",
        "-animation:k",
    };

    for (others) |property| {
        const parts = [_][]const u8{ "@-webkit-keyframes k{} a{", property, "}" };
        const source = try std.mem.concat(gpa, u8, &parts);
        defer gpa.free(source);

        _ = try fixture.build(source);

        try fixture.expect_rows(.uses, &.{});
    }
}

test "one name spelled with different escapes keeps one hash" {
    const spellings = [_][]const u8{
        "aAb",
        "a\\41 b",
        "a\\41\nb",
        "a\\41\r\nb",
        "a\\41\rb",
        "a\\41\x0cb",
        "a\\41\tb",
        "a\\000041b",
        "\\61\\41\\62",
        "a\\41\\\nb",
    };

    for (spellings) |spelling| {
        try std.testing.expectEqual(name_hash_of("aAb", false), name_hash_of(spelling, false));

        try std.testing.expect(name_eql(&.{
            .left = "aAb",
            .left_collapse = false,
            .right = spelling,
            .right_collapse = false,
        }));
    }

    const others = [_][]const u8{ "aab", "a\\41  b", "a\\41", "a\\62", "aA b", "a\\410b" };

    for (others) |spelling| {
        try std.testing.expect(name_hash_of("aAb", false) != name_hash_of(spelling, false));

        try std.testing.expect(!name_eql(&.{
            .left = "aAb",
            .left_collapse = false,
            .right = spelling,
            .right_collapse = false,
        }));
    }

    try std.testing.expect(name_eql(&.{
        .left = "A\\20 B",
        .left_collapse = true,
        .right = "A /**/  B",
        .right_collapse = true,
    }));

    try std.testing.expect(name_eql(&.{
        .left = "A B",
        .left_collapse = false,
        .right = "A\tB",
        .right_collapse = true,
    }));

    try std.testing.expect(!name_eql(&.{
        .left = "A  B",
        .left_collapse = false,
        .right = "A  B",
        .right_collapse = true,
    }));
}

test "an escaped spelling reaches the definition it names" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    const source =
        \\@keyframes \66 ade {}
        \\@pr\6f perty --\63  {}
        \\@f\6f nt-face { font-family: Sc\79 lla; }
        \\a { animation: f\61 de 1s; color: v\61 r(--c); }
        \\b { font-family: "Scyll\61 "; }
    ;

    try std.testing.expectEqual(.complete, try fixture.build(source));

    try fixture.expect_rows(.uses, &.{
        "f\\61 de Keyframes reads 0 of 1",
        "--c CustomProperty reads 1 of 1",
        "Scyll\\61  FontFamily reads 2 of 1",
    });
}

test "an import after a statement at rule is still a dependency" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    _ = try fixture.build(
        "@foo; @import \"b.css\"; @layer x; @import url(c.css); a{} @import \"d.css\";",
    );

    try std.testing.expectEqual(2, fixture.semantic.facts.count());
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Span = @import("../../../stdx.zig").bounded.Span;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const nodes = @import("../check_ecmascript.zig").nodes;
const suppression = @import("../check_ecmascript.zig").suppression;
const Tree = TreeType(Kind);

pub const AccessorKind = enum {
    none,
    get,
    set,
};

const DecodedASCII = struct {
    byte: u8,
    next: u32,
};

pub const Descent = struct {
    position: ?u32,
    root: u32,
    tree: *const Tree,

    pub fn init(tree: *const Tree, root: u32) Descent {
        assert(root < tree.count());
        assert(tree.count() < std.math.maxInt(u32));

        return .{ .position = root, .root = root, .tree = tree };
    }

    pub fn next(descent: *Descent) ?u32 {
        const node = descent.position orelse return null;
        const after = node + 1;

        assert(node >= descent.root);
        assert(node < descent.tree.count());

        descent.position = if (descent.holds(after)) after else null;

        return node;
    }

    pub fn skip(descent: *Descent, tree: *const Tree, node: u32) void {
        assert(node >= descent.root);
        assert(node < tree.count());

        var current = node;

        descent.position = null;

        for (0..tree.count()) |_| {
            if (current == descent.root) return;

            if (tree.sibling_next_of(current)) |sibling| {
                descent.position = sibling;

                return;
            }

            current = tree.parent_of(current).?;
        }

        unreachable;
    }

    fn holds(descent: *const Descent, node: u32) bool {
        assert(node > descent.root);
        assert(node <= descent.tree.count());

        if (node == descent.tree.count()) return false;

        const parent = descent.tree.parent_of(node) orelse return false;

        return parent >= descent.root;
    }
};

pub const ModifierTokens = struct {
    decorator: ?u32,
    end: u32,
    position: u32,

    pub fn init(tree: *const Tree, parameter: u32) ModifierTokens {
        assert(parameter < tree.count());

        const pattern = nodes.parameter_pattern_node(tree, parameter);
        const end = if (pattern) |held| tree.at(held).token_start else tree.at(parameter).token_end;

        assert(end <= tree.at(parameter).token_end);

        return .{
            .decorator = decorator_from(tree, tree.child_first_of(parameter)),
            .end = end,
            .position = tree.at(parameter).token_start,
        };
    }

    pub fn next(modifiers: *ModifierTokens, tree: *const Tree) ?u32 {
        for (0..tree.count()) |_| {
            const decorator = modifiers.decorator orelse break;

            assert(modifiers.position <= tree.at(decorator).token_start);

            if (modifiers.position < tree.at(decorator).token_start) break;

            modifiers.position = tree.at(decorator).token_end;
            modifiers.decorator = decorator_from(tree, tree.sibling_next_of(decorator));
        }

        if (modifiers.position >= modifiers.end) return null;

        const position = modifiers.position;

        modifiers.position += 1;

        assert(modifiers.position <= modifiers.end);

        return position;
    }

    fn decorator_from(tree: *const Tree, first: ?u32) ?u32 {
        assert(tree.count() > 0);
        assert(first == null or first.? < tree.count());

        var child = first;

        for (0..tree.count()) |_| {
            const held = child orelse return null;
            if (tree.kind_at(held) == .decorator) return held;

            child = tree.sibling_next_of(held);
        }

        return null;
    }
};

const predefined_names = [_][]const u8{
    "any",
    "bigint",
    "boolean",
    "never",
    "number",
    "object",
    "string",
    "symbol",
    "undefined",
    "unknown",
    "void",
};

const strict_reserved_names = [_][]const u8{
    "implements",
    "interface",
    "let",
    "package",
    "private",
    "protected",
    "public",
    "static",
    "yield",
};

pub fn record_early(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    kind: Diagnostic.Kind,
    position: u32,
) void {
    assert(context.tokens.len == context.raw.len);
    assert(position <= context.tokens.len);
    assert(!kind.includes_found());

    if (context.drops_diagnostic(tree)) return;

    if (position < context.tokens.len) {
        const offset = context.tokens[position].offset;

        if (context.recorded_at(tree, offset)) |existing| {
            const placeholder = existing.kind == .unexpected_token and
                existing.detail == 0 and
                existing.expected == null;

            if (placeholder) existing.kind = kind;
            if (!context.is_semantic) existing.is_semantic = false;

            return;
        }
    }

    if (is_suppressed(context, tree, position)) return;

    context.record_at(tree, outcome, kind, position);
}

pub fn record_semantic(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    kind: Diagnostic.Kind,
    position: u32,
) void {
    assert(context.dialect.typed());
    assert(!context.is_semantic);
    assert(position <= context.tokens.len);

    var semantic = context.*;
    semantic.is_semantic = true;

    record_early(&semantic, tree, outcome, kind, position);
}

fn is_suppressed(context: *const Context, tree: *const Tree, position: u32) bool {
    assert(position <= context.tokens.len);
    assert(context.raw.len == context.tokens.len);

    if (!context.dialect.typed()) return false;
    if (position == context.tokens.len) return false;
    if (tree.diagnostics.full()) return false;

    return suppression.holds(context, context.tokens[position].offset);
}

pub fn significant_next(context: *const Context, bounds: struct { from: u32, limit: u32 }) ?u32 {
    assert(bounds.from <= bounds.limit);
    assert(bounds.limit <= context.tokens.len);

    var index = bounds.from;

    while (index < bounds.limit) : (index += 1) {
        if (context.raw[index] != .comment) return index;
    }

    return null;
}

pub fn significant_previous(
    context: *const Context,
    bounds: struct { floor: u32, from: u32 },
) ?u32 {
    assert(bounds.floor <= bounds.from);
    assert(bounds.from <= context.tokens.len);

    var index = bounds.from;

    while (index > bounds.floor) {
        index -= 1;

        if (context.raw[index] != .comment) return index;
    }

    return null;
}

pub fn line_break_between(context: *const Context, pair: struct { first: u32, second: u32 }) bool {
    assert(pair.first < pair.second);
    assert(pair.second < context.tokens.len);

    const start = context.tokens[pair.first].end();
    const end = context.tokens[pair.second].offset;

    assert(start <= end);
    assert(end <= context.source.len);

    const gap = context.source[start..end];
    if (std.mem.findAny(u8, gap, "\n\r") != null) return true;
    if (std.mem.find(u8, gap, "\u{2028}") != null) return true;
    return std.mem.find(u8, gap, "\u{2029}") != null;
}

pub fn token_in_range(
    context: *const Context,
    bounds: struct { end: u32, start: u32 },
    kind: Kind,
) ?u32 {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= context.tokens.len);
    assert(kind.is_token());

    for (bounds.start..bounds.end) |index| {
        const position: u32 = @intCast(index);
        if (context.raw[position] == kind) {
            assert(position < bounds.end);

            return position;
        }
    }

    return null;
}

pub fn word_in_range(
    context: *const Context,
    bounds: struct { end: u32, start: u32 },
    text: []const u8,
) ?u32 {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= context.tokens.len);
    assert(text.len > 0);

    for (bounds.start..bounds.end) |index| {
        const position: u32 = @intCast(index);
        if (context.raw[position] == .comment) continue;
        if (std.mem.eql(u8, context.token_text(position), text)) {
            assert(position < bounds.end);

            return position;
        }
    }

    return null;
}

pub fn child_last(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var held = tree.child_first_of(node) orelse return null;

    assert(held > node);

    for (0..tree.count()) |_| {
        held = tree.sibling_next_of(held) orelse return held;
    }

    return held;
}

pub fn member_modifiers_start(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    var start = tree.at(node).token_start;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        if (tree.kind_at(held) != .decorator) break;

        start = tree.at(held).token_end;
        child = tree.sibling_next_of(held);
    }

    return start;
}

pub fn child_at(tree: *const Tree, options: struct { node: u32, target: u32 }) ?u32 {
    assert(options.node < tree.count());
    assert(options.target < tree.count());

    var index: u32 = 0;
    var child = tree.child_first_of(options.node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (index == options.target) return held;

        index += 1;
        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn child_of_kind(tree: *const Tree, node: u32, kind: Kind) ?u32 {
    assert(node < tree.count());
    assert(kind.is_node());

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (tree.kind_at(held) == kind) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn export_is_default(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const span = tree.at(node);

    const second = significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse
        return false;

    return context.raw[second] == .default_keyword;
}

pub fn has_child_kind(tree: *const Tree, node: u32, kind: Kind) bool {
    assert(node < tree.count());
    assert(kind.is_node());

    return child_of_kind(tree, node, kind) != null;
}

pub fn is_predefined_name(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var buffer: [32]u8 = undefined;
    const word = decode_ascii_ident(text, &buffer) orelse return false;

    for (predefined_names) |name| {
        if (std.mem.eql(u8, word, name)) return true;
    }

    return false;
}

pub fn is_bigint_literal(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;
    return text[text.len - 1] == 'n';
}

pub fn unquote_string(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return text;

    const first = text[0];
    const last = text[text.len - 1];
    const quoted = (first == '"' and last == '"') or
        (first == '\'' and last == '\'') or
        (first == '`' and last == '`');

    if (!quoted) return text;
    return text[1 .. text.len - 1];
}

pub fn is_relative_module_name(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, text, ".")) return true;
    if (std.mem.eql(u8, text, "..")) return true;
    if (std.mem.startsWith(u8, text, "./")) return true;
    if (std.mem.startsWith(u8, text, "../")) return true;
    if (std.mem.startsWith(u8, text, ".\\")) return true;
    if (std.mem.startsWith(u8, text, "..\\")) return true;
    if (std.mem.startsWith(u8, text, "/")) return true;
    if (std.mem.startsWith(u8, text, "\\")) return true;

    if (text.len >= 3) {
        if (std.ascii.isAlphabetic(text[0])) {
            if (text[1] == ':') return text[2] == '/' or text[2] == '\\';
        }
    }

    return false;
}

pub fn member_key_node(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        assert(held > node);

        switch (tree.kind_at(held)) {
            .accessibility_modifier, .decorator, .override_modifier => {},
            .computed_property_name,
            .number_node,
            .private_property_identifier,
            .property_identifier,
            .string_node,
            => return held,
            else => return null,
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn accessor_kind(context: *const Context, tree: *const Tree, node: u32) AccessorKind {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const key = member_key_node(tree, node) orelse return .none;
    const start = tree.at(node).token_start;
    const key_start = tree.at(key).token_start;

    assert(start <= key_start);

    if (word_in_range(context, .{ .end = key_start, .start = start }, "get") != null) return .get;
    if (word_in_range(context, .{ .end = key_start, .start = start }, "set") != null) return .set;
    return .none;
}

pub fn is_constructor_member(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parent = tree.parent_of(node) orelse return false;
    if (tree.kind_at(parent) != .class_body) return false;

    return nodes.member_is_constructor(context, tree, node);
}

pub fn has_declare_modifier(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const key = member_key_node(tree, node) orelse return false;
    const start = member_modifiers_start(tree, node);
    const key_start = tree.at(key).token_start;

    assert(start <= key_start);

    return word_in_range(context, .{ .end = key_start, .start = start }, "declare") != null;
}

pub fn in_ambient_context(context: *const Context, tree: *const Tree, node: u32) bool {
    comptime assert(Kind.ambient_declaration.is_boundary());
    comptime assert(Kind.public_field_definition.is_boundary());

    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (context.ambient) return true;
    if (context.ambient_ranges) |ranges| return in_ambient_range(ranges, node);
    return is_below_ambient(context, tree, node);
}

pub fn ambient_ranges(context: *const Context, tree: *const Tree) ?[]const Span {
    const scratch = context.scratch;
    const used = scratch.used;

    assert(context.ambient_ranges == null);
    assert(context.tokens.len == context.raw.len);

    if (context.ambient) return null;
    if (!context.dialect.typed()) return null;

    var node: u32 = 0;

    for (0..tree.count()) |_| {
        if (node == tree.count()) break;

        if (!opens_ambient(context, tree, node)) {
            node += 1;

            continue;
        }

        const next = tree.descendant_last_of(node) + 1;
        const range: Span = .{ .length = next - node, .offset = node };

        _ = scratch.create(Span, range) orelse {
            scratch.release(used);

            return null;
        };

        node = next;
    }

    return scratch.items_from(Span, used);
}

pub fn is_below_ambient(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(!context.ambient);

    var current: ?u32 = node;

    for (0..tree.count()) |_| {
        const held = current orelse return false;
        if (opens_ambient(context, tree, held)) return true;

        current = tree.parent_of(tree.rise_of(held).top);
    }

    return false;
}

fn in_ambient_range(ranges: []const Span, node: u32) bool {
    assert(node < std.math.maxInt(u32));
    assert(ranges.len < std.math.maxInt(u32));

    var low: u32 = 0;
    var high: u32 = @intCast(ranges.len);

    for (0..33) |_| {
        if (low == high) break;

        const middle = low + (high - low) / 2;

        if (ranges[middle].offset <= node) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    assert(low == high);

    return low > 0 and node < ranges[low - 1].end();
}

fn opens_ambient(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(!context.ambient);

    return switch (tree.kind_at(node)) {
        .ambient_declaration => true,
        .public_field_definition => has_declare_modifier(context, tree, node),
        else => false,
    };
}

pub fn declarations_auto_exported(
    context: *const Context,
    tree: *const Tree,
    container: u32,
) bool {
    assert(container < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(container)) {
        .program => {},
        .statement_block => {
            const owner = tree.parent_of(container) orelse return false;

            switch (tree.kind_at(owner)) {
                .internal_module => {},
                .module => if (module_is_global(context, tree, owner)) return false,
                else => return false,
            }
        },
        else => return false,
    }

    if (!in_ambient_context(context, tree, container)) return false;
    return !holds_export_clause(context, tree, container);
}

pub fn holds_export_clause(context: *const Context, tree: *const Tree, container: u32) bool {
    assert(container < tree.count());
    assert(context.tokens.len == context.raw.len);

    var child = tree.child_first_of(container);

    for (0..tree.count()) |_| {
        const held = child orelse return false;

        if (tree.kind_at(held) == .export_statement) {
            if (!is_export_as_namespace(context, tree, held)) {
                if (!exports_declaration(tree, held)) return true;
            }
        }

        child = tree.sibling_next_of(held);
    }

    unreachable;
}

fn exports_declaration(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return false;

        switch (tree.kind_at(held)) {
            .abstract_class_declaration,
            .ambient_declaration,
            .class,
            .class_declaration,
            .enum_declaration,
            .function_declaration,
            .function_expression,
            .function_signature,
            .generator_function,
            .generator_function_declaration,
            .import_alias,
            .interface_declaration,
            .internal_module,
            .lexical_declaration,
            .module,
            .type_alias_declaration,
            .variable_declaration,
            => return true,
            .decorator => {},
            .expression_statement => {
                const inner = tree.child_first_of(held) orelse return false;
                return tree.kind_at(inner) == .internal_module;
            },
            else => return false,
        }

        child = tree.sibling_next_of(held);
    }

    return false;
}

pub fn module_is_global(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    const span = tree.at(node);

    const first = significant_next(context, .{
        .from = span.token_start,
        .limit = span.token_end,
    }) orelse return false;

    return context.raw[first] == .identifier and
        std.mem.eql(u8, context.token_text(first), "global");
}

pub fn is_export_as_namespace(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const span = tree.at(node);

    const first = significant_next(context, .{
        .from = span.token_start,
        .limit = span.token_end,
    }) orelse return false;

    if (context.raw[first] != .export_keyword) return false;

    const second = significant_next(context, .{
        .from = first + 1,
        .limit = span.token_end,
    }) orelse return false;

    if (!std.mem.eql(u8, context.token_text(second), "as")) return false;

    const third = significant_next(context, .{
        .from = second + 1,
        .limit = span.token_end,
    }) orelse return false;

    return std.mem.eql(u8, context.token_text(third), "namespace");
}

pub fn is_export_assignment(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const span = tree.at(node);

    const first = significant_next(context, .{
        .from = span.token_start,
        .limit = span.token_end,
    }) orelse return false;

    if (context.raw[first] != .export_keyword) return false;

    const second = significant_next(context, .{
        .from = first + 1,
        .limit = span.token_end,
    }) orelse return false;

    return context.raw[second] == .equal;
}

pub fn is_module_file(context: *const Context, tree: *const Tree) bool {
    assert(context.tokens.len == context.raw.len);
    assert(tree.count() <= std.math.maxInt(u32));

    if (tree.count() == 0) return false;

    var child = tree.child_first_of(0);

    for (0..tree.count()) |_| {
        const held = child orelse return false;
        const kind = tree.kind_at(held);

        if (kind == .import_statement) return true;

        if (kind == .export_statement) {
            if (!is_export_as_namespace(context, tree, held)) return true;
        }

        child = tree.sibling_next_of(held);
    }

    return false;
}

pub fn has_import_meta(context: *const Context) bool {
    assert(context.tokens.len == context.raw.len);
    assert(context.tokens.len <= std.math.maxInt(u32));

    if (context.goal != .module) return false;

    const limit: u32 = @intCast(context.raw.len);

    for (context.raw, 1..) |kind, next| {
        if (kind != .import_keyword) continue;

        const dot = significant_next(context, .{
            .from = @intCast(next),
            .limit = limit,
        }) orelse return false;

        if (context.raw[dot] != .dot) continue;

        const word = significant_next(context, .{
            .from = dot + 1,
            .limit = limit,
        }) orelse return false;

        if (std.mem.eql(u8, context.token_text(word), "meta")) return true;
    }

    return false;
}

pub fn unwrap_parens(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .parenthesized_expression) return held;

        held = tree.child_first_of(held) orelse return held;
    }

    assert(held < tree.count());

    return held;
}

pub fn unwrap_type_parens(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .parenthesized_type) return held;

        held = tree.child_first_of(held) orelse return held;
    }

    assert(held < tree.count());

    return held;
}

pub fn optionally_chained(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .call_expression, .member_expression => {},
            .non_null_expression, .subscript_expression => {},
            else => return false,
        }

        if (has_child_kind(tree, held, .optional_chain)) return true;

        held = tree.child_first_of(held) orelse return false;
    }

    return false;
}

pub fn is_strict_reserved(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var buffer: [32]u8 = undefined;
    const word = decode_ascii_ident(text, &buffer) orelse return false;

    assert(word.len <= buffer.len);

    for (strict_reserved_names) |reserved| {
        if (std.mem.eql(u8, word, reserved)) return true;
    }

    return false;
}

pub fn ident_eql_ascii(options: *const struct { target: []const u8, text: []const u8 }) bool {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.target.len > 0);

    var buffer: [32]u8 = undefined;
    const word = decode_ascii_ident(options.text, &buffer) orelse return false;

    return std.mem.eql(u8, word, options.target);
}

fn decode_ascii_ident(text: []const u8, buffer: *[32]u8) ?[]const u8 {
    assert(text.len <= std.math.maxInt(u32));
    assert(buffer.len == 32);

    if (std.mem.findScalar(u8, text, '\\') == null) {
        if (text.len > buffer.len) return null;
        return text;
    }

    var cursor: usize = 0;
    var count: usize = 0;

    for (0..text.len) |_| {
        if (cursor >= text.len) break;
        if (count >= buffer.len) return null;

        if (text[cursor] != '\\') {
            if (text[cursor] >= 0x80) return null;

            buffer[count] = text[cursor];
            count += 1;
            cursor += 1;

            continue;
        }

        const decoded = decode_escape_ascii(text, cursor) orelse return null;

        buffer[count] = decoded.byte;
        count += 1;
        cursor = decoded.next;
    }

    return buffer[0..count];
}

fn decode_escape_ascii(text: []const u8, start: usize) ?DecodedASCII {
    assert(start < text.len);
    assert(text[start] == '\\');

    if (start + 2 >= text.len) return null;
    if (text[start + 1] != 'u') return null;

    if (text[start + 2] == '{') {
        var cursor = start + 3;
        var value: u32 = 0;
        var digits: u32 = 0;

        while (cursor < text.len) : (cursor += 1) {
            if (text[cursor] == '}') break;

            const digit = std.fmt.charToDigit(text[cursor], 16) catch |err| switch (err) {
                error.InvalidCharacter => return null,
            };

            value = (value << 4) | digit;
            digits += 1;

            if (value >= 0x80) return null;
        }

        if (digits == 0) return null;
        if (cursor >= text.len) return null;
        return .{ .byte = @intCast(value), .next = @intCast(cursor + 1) };
    }

    if (start + 6 > text.len) return null;

    var value: u32 = 0;

    for (0..4) |step| {
        const digit = std.fmt.charToDigit(text[start + 2 + step], 16) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        value = (value << 4) | digit;
    }

    if (value >= 0x80) return null;
    return .{ .byte = @intCast(value), .next = @intCast(start + 6) };
}

pub fn in_strict_context(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (context.dialect.typed()) {
        if (!context.ambient) return true;
    }
    if (context.goal == .module) return true;
    if (is_module_file(context, tree)) return true;

    var current: ?u32 = node;

    for (0..tree.count()) |_| {
        const held = current orelse return false;

        switch (tree.kind_at(held)) {
            .abstract_class_declaration, .class, .class_declaration => return true,
            .program => return body_has_use_strict(context, tree, held),
            .arrow_function,
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            .method_definition,
            => {
                if (child_of_kind(tree, held, .statement_block)) |body| {
                    if (body_has_use_strict(context, tree, body)) return true;
                }
            },
            else => {},
        }

        current = tree.parent_of(held);
    }

    return false;
}

pub fn in_async_context(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var current: ?u32 = node;

    for (0..tree.count()) |_| {
        const held = current orelse return false;

        switch (tree.kind_at(held)) {
            .class_static_block => return true,
            .arrow_function,
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            => return function_has_async(context, tree, held),
            .method_definition => {
                const key = member_key_node(tree, held) orelse return false;
                const start = member_modifiers_start(tree, held);

                return token_in_range(
                    context,
                    .{ .end = tree.at(key).token_start, .start = start },
                    .async_keyword,
                ) != null;
            },
            .field_definition, .public_field_definition => return false,
            else => {},
        }

        current = tree.parent_of(held);
    }

    return false;
}

fn function_has_async(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const span = tree.at(node);

    const first = significant_next(context, .{
        .from = span.token_start,
        .limit = span.token_end,
    }) orelse return false;

    return context.raw[first] == .async_keyword;
}

pub fn in_module_top_level(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (context.goal != .module) {
        if (!is_module_file(context, tree)) return false;
    }

    var current: ?u32 = node;

    for (0..tree.count()) |_| {
        const held = current orelse return true;

        switch (tree.kind_at(held)) {
            .abstract_method_signature,
            .ambient_declaration,
            .arrow_function,
            .call_signature,
            .class_body,
            .class_static_block,
            .construct_signature,
            .function_declaration,
            .function_expression,
            .function_signature,
            .generator_function,
            .generator_function_declaration,
            .internal_module,
            .method_definition,
            .method_signature,
            .module,
            .property_signature,
            => return false,
            .index_signature => {
                if (!has_child_kind(tree, held, .mapped_type_clause)) return false;
            },
            else => {},
        }

        current = tree.parent_of(held);
    }

    return true;
}

pub fn in_generator_context(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var current: ?u32 = node;

    for (0..tree.count()) |_| {
        const held = current orelse return false;

        switch (tree.kind_at(held)) {
            .generator_function, .generator_function_declaration => return true,
            .method_definition => {
                const key = member_key_node(tree, held) orelse return false;
                const start = member_modifiers_start(tree, held);

                return token_in_range(
                    context,
                    .{ .end = tree.at(key).token_start, .start = start },
                    .star,
                ) != null;
            },
            .arrow_function,
            .class_static_block,
            .field_definition,
            .function_declaration,
            .function_expression,
            .public_field_definition,
            => return false,
            else => {},
        }

        current = tree.parent_of(held);
    }

    return false;
}

fn body_has_use_strict(context: *const Context, tree: *const Tree, container: u32) bool {
    assert(container < tree.count());
    assert(tree.kind_at(container) == .program or tree.kind_at(container) == .statement_block);

    var child = tree.child_first_of(container);

    for (0..tree.count()) |_| {
        const held = child orelse return false;
        if (tree.kind_at(held) != .expression_statement) return false;

        const expression = tree.child_first_of(held) orelse return false;
        if (tree.sibling_next_of(expression) != null) return false;
        if (tree.kind_at(expression) != .string_node) return false;

        const text = context.node_text(tree, expression);
        if (std.mem.eql(u8, text, "'use strict'")) return true;
        if (std.mem.eql(u8, text, "\"use strict\"")) return true;

        child = tree.sibling_next_of(held);
    }

    return false;
}

const std = @import("std");
const assert = std.debug.assert;
const Container = javascript.Container;
const Front = @import("../front.zig").Front;
const Span = @import("../../stdx.zig").bounded.Span;
const TypeOrigin = javascript.TypeOrigin;
const View = @import("../view.zig").View;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const is_namespace_kind = javascript.is_namespace_kind;
const is_script = javascript.is_script;
const is_valid_ident_span = javascript.is_valid_ident_span;
const javascript = @import("javascript.zig");
const js_semantic = @import("../javascript.zig").semantic;
const semantic_core = @import("../semantic.zig");
const span_trim = javascript.span_trim;
const types_named = @import("type_names.zig").types_named;

pub const Parts = struct {
    count: u32,
    front: *const Front,
    header: Segments,
    namespace: View,
    owner: ?u32,

    const Part = struct {
        is_last: bool,
        name: Span,
        node: u32,
        owner: ?u32,
    };

    pub fn of(front: *const Front, namespace: View) ?Parts {
        assert(is_namespace_kind(namespace.javascript.kind()));
        assert(namespace.index() < front.node_count());

        return .{
            .count = 0,
            .front = front,
            .header = header_of(front, namespace) orelse return null,
            .namespace = namespace,
            .owner = owner_of(front, namespace),
        };
    }

    pub fn next(parts: *Parts) ?Part {
        assert(parts.header.count > 0);
        assert(parts.count <= parts.header.count);

        const count = parts.count;
        if (count == parts.header.count) return null;

        const front = parts.front;
        const part = part_of(parts.namespace, parts.header.count - count - 1) orelse return null;
        const node = canonical_node_of(front, part);
        const owner = parts.owner;

        parts.count = count + 1;
        parts.owner = node;

        return .{
            .is_last = parts.count == parts.header.count,
            .name = parts.header.items[count],
            .node = node,
            .owner = owner,
        };
    }
};

pub const Segments = struct {
    count: u32,
    items: [segment_count_max]Span,

    pub fn of(span: Span, source: []const u8) ?Segments {
        assert(span.end() <= source.len);
        assert(source.len <= std.math.maxInt(u32));

        const trimmed = span_trim(span, source);
        const text = trimmed.text(source);
        if (text.len == 0) return null;

        var result: Segments = .{ .count = 0, .items = undefined };
        var start: u32 = 0;

        for (text, 0..) |byte, index| {
            if (byte != '.') continue;
            if (result.count >= segment_count_max) return null;

            const part = span_trim(
                .between(.{
                    .start = trimmed.offset + start,
                    .stop = trimmed.offset + @as(u32, @intCast(index)),
                }),
                source,
            );
            if (!is_valid_ident_span(part, source)) return null;

            result.items[result.count] = part;
            result.count += 1;
            start = @as(u32, @intCast(index)) + 1;
        }

        if (result.count >= segment_count_max) return null;

        const tail = span_trim(
            .between(.{ .start = trimmed.offset + start, .stop = trimmed.end() }),
            source,
        );
        if (!is_valid_ident_span(tail, source)) return null;

        result.items[result.count] = tail;
        result.count += 1;
        return result;
    }
};

const climb_steps_min: u32 = 32;
pub const segment_count_max: u32 = 16;

pub fn canonical_node_of(front: *const Front, part: View) u32 {
    assert(is_script(front.language));
    assert(part.index() < front.node_count());

    const paths = if (front.namespace_paths) |*held| held else return part.index();
    if (paths.canonical_of(part.index())) |first| return first;

    const namespace = namespace_named_by(part) orelse return part.index();
    if (namespace.index() == part.index()) return part.index();

    const header = header_of(front, namespace) orelse return part.index();
    const named = Segments.of(part.span(), front.source).?;

    assert(named.count <= header.count);

    return paths.canonical_beside(.{
        .dropped = header.count - named.count,
        .namespace = namespace.index(),
    }) orelse part.index();
}

pub fn container_named_by(front: *const Front, namespace: View, name: Span) Container {
    assert(is_namespace_kind(namespace.javascript.kind()));
    assert(name.end() <= front.source.len);

    const parts = Parts.of(front, namespace);

    if (parts) |held| {
        var each = held;

        for (0..segment_count_max) |_| {
            const part = each.next() orelse break;
            if (part.name.offset != name.offset) continue;
            return .{ .anonymous = false, .name = name, .node = part.node };
        }
    }

    return .{ .anonymous = false, .name = name, .node = canonical_node_of(front, namespace) };
}

fn has_namespace_binding_in_chain(
    semantic: *const js_semantic.Semantic,
    start_scope: u32,
    options: *const struct { name: []const u8, source: []const u8 },
) bool {
    assert(start_scope < semantic.scope_count());
    assert(options.name.len > 0);

    var climb: js_semantic.Semantic.Climb = .{};
    var scope = start_scope;

    for (0..semantic_core.scope_depth_max + 1) |_| {
        var cursor = semantic.binding_newest_in(scope, .value, &.{
            .name = options.name,
            .source = options.source,
        });

        for (0..semantic.count() + 1) |_| {
            const index = cursor orelse break;
            const held = semantic.at(index);
            if (held.kind == .namespace) return true;
            if (held.name_previous == semantic_core.none) break;

            cursor = held.name_previous;
        }

        scope = semantic.scope_after(scope, &climb);
        if (scope == semantic_core.none) return false;
    }

    return false;
}

pub fn header_of(front: *const Front, namespace: View) ?Segments {
    assert(is_script(front.language));
    assert(is_namespace_kind(namespace.javascript.kind()));

    const first = namespace.child_first() orelse return null;
    const kind = first.javascript.kind();
    const is_name = kind == .identifier_node or kind == .nested_identifier;
    if (!is_name) return null;
    return .of(first.span(), front.source);
}

pub fn is_part(node: View) bool {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    return namespace_named_by(node) != null;
}

pub fn is_scope(node: View) bool {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    const kind = node.javascript.kind();

    return kind == .program or kind == .statement_block;
}

fn may_name_a_namespace(front: *const Front, name: Span) bool {
    assert(is_script(front.language));
    assert(name.end() <= front.source.len);

    const bindings = front.bindings();
    const index = bindings.reference_bound_named(name) orelse return true;
    const reference = bindings.reference_at(index);

    const semantic = switch (bindings) {
        .javascript => |held| held,
        else => return true,
    };

    if (reference.resolution == .bound) {
        const binding = bindings.at(reference.resolution.bound);
        if (binding.class == .import) return false;
        if (binding.class == .parameter) return false;
        if (semantic.at(reference.resolution.bound).kind == .namespace) return true;
    }

    const scope = semantic.reference_at(index).scope;

    return has_namespace_binding_in_chain(semantic, scope, &.{
        .name = name.text(front.source),
        .source = front.source,
    });
}

pub fn namespace_around(node: View) ?View {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    return namespace_filled_by(scope_parent_of(node) orelse return null);
}

pub fn namespace_filled_by(scope: View) ?View {
    assert(scope == .javascript);
    assert(scope.index() < scope.node_count());

    if (scope.javascript.kind() != .statement_block) return null;

    const namespace = scope.parent() orelse return null;

    return if (is_namespace_kind(namespace.javascript.kind())) namespace else null;
}

pub fn namespace_name_of(front: *const Front, namespace: View) ?Span {
    assert(is_script(front.language));
    assert(is_namespace_kind(namespace.javascript.kind()));

    const first = namespace.child_first() orelse return null;
    const tokens = front.tokens();

    if (first.javascript.kind() == .identifier_node) {
        var positions = first.javascript.positions();
        const position = positions.next() orelse return null;

        assert(position < tokens.len);

        return tokens[position].span();
    }

    if (first.javascript.kind() != .nested_identifier) return null;

    var last: ?Span = null;
    var current = first;

    for (0..frame_depth_max) |_| {
        const right = current.children().last() orelse break;

        if (right.javascript.kind() == .identifier_node) {
            var positions = right.javascript.positions();
            if (positions.next()) |position| last = tokens[position].span();

            break;
        }

        current = right;
    }

    return last;
}

pub fn namespace_named_by(part: View) ?View {
    assert(part == .javascript);
    assert(part.index() < part.node_count());

    var current = part;

    for (0..segment_count_max + 1) |_| {
        const kind = current.javascript.kind();
        if (is_namespace_kind(kind)) return current;

        switch (kind) {
            .identifier_node, .member_expression, .nested_identifier => {},
            else => return null,
        }

        current = current.parent() orelse return null;
    }

    return null;
}

pub fn nested_member_container(
    front: *const Front,
    owner_node: u32,
    wanted: []const u8,
) ?Container {
    assert(is_script(front.language));
    assert(owner_node < front.node_count());
    assert(wanted.len > 0);

    const owner = front.view(owner_node) orelse return null;
    if (!is_part(owner)) return null;

    var members = types_named(front, &.{
        .name = wanted,
        .role = .member,
        .scope = canonical_node_of(front, owner),
    });
    const member = members.next() orelse return null;

    assert(member.node < front.node_count());

    return .{ .anonymous = false, .name = member.name, .node = member.node };
}

pub fn owner_of(front: *const Front, node: View) ?u32 {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    const namespace = namespace_around(node) orelse return null;

    return canonical_node_of(front, namespace);
}

fn owner_nearest(front: *const Front, path: []const Span, offset: u32) ?u32 {
    assert(path.len > 0);
    assert(offset <= front.source.len);

    const paths = if (front.namespace_paths) |*held| held else return null;
    const sought = paths.sought_of(front, path) orelse return null;
    var current = front.enclosing(.block, offset) orelse front.root();

    for (0..@max(climb_steps_min, sought.parts.len)) |_| {
        const held = current orelse return null;

        if (is_scope(held)) {
            if (owner_seen_from(front, path, held)) |owner| return owner;
        }

        current = held.parent();
    }

    return paths.owner_around(front, &sought, current orelse return null);
}

fn owner_seen_from(front: *const Front, path: []const Span, scope: View) ?u32 {
    assert(path.len > 0);
    assert(is_scope(scope));

    const paths = &front.namespace_paths.?;

    if (namespace_filled_by(scope)) |namespace| {
        if (header_of(front, namespace)) |header| {
            for (0..header.count) |dropped| {
                const around = paths.canonical_beside(.{
                    .dropped = @intCast(dropped),
                    .namespace = namespace.index(),
                }) orelse return null;

                const found = paths.owner_of_path(front, &.{
                    .path = path,
                    .scope = around,
                });

                if (found) |owner| return owner;
            }

            return null;
        }
    }

    return paths.owner_of_path(front, &.{ .path = path, .scope = scope.index() });
}

pub fn part_of(namespace: View, dropped: u32) ?View {
    assert(is_namespace_kind(namespace.javascript.kind()));
    assert(dropped < segment_count_max);

    if (dropped == 0) return namespace;

    var current = namespace.child_first() orelse return null;

    for (0..dropped) |_| current = current.child_first() orelse return null;

    assert(current.index() > namespace.index());

    return current;
}

fn qualified_owner_of(front: *const Front, segments: *const Segments, offset: u32) ?u32 {
    assert(is_script(front.language));
    assert(segments.count > 1);
    assert(offset <= front.source.len);

    if (front.language == .javascript) return null;

    const path = segments.items[0 .. segments.count - 1];
    const owner = owner_nearest(front, path, offset) orelse return null;

    return if (may_name_a_namespace(front, path[0])) owner else null;
}

pub fn resolve_qualified_container(front: *const Front, span: Span) ?Container {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    const segments = Segments.of(span, front.source) orelse return null;
    if (segments.count < 2) return null;

    const owner = qualified_owner_of(front, &segments, span.offset) orelse return null;
    const tail = segments.items[segments.count - 1].text(front.source);

    return nested_member_container(front, owner, tail);
}

pub fn resolve_qualified_type_alias(front: *const Front, span: Span) ?TypeOrigin {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    const segments = Segments.of(span, front.source) orelse return null;
    if (segments.count < 2) return null;

    const owner = qualified_owner_of(front, &segments, span.offset) orelse return null;

    var aliases = types_named(front, &.{
        .name = segments.items[segments.count - 1].text(front.source),
        .role = .member_alias,
        .scope = owner,
    });
    const alias = aliases.next() orelse return null;
    const node = front.view(alias.node) orelse return null;

    return javascript.type_alias_rhs(front, node);
}

pub fn scope_parent_of(node: View) ?View {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    var current = node;

    for (0..frame_depth_max) |_| {
        const parent = current.parent() orelse return null;

        switch (parent.javascript.kind()) {
            .ambient_declaration, .export_statement, .expression_statement => current = parent,
            else => return parent,
        }
    }

    return null;
}

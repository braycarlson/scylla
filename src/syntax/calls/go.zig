const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Bound = calls_module.Bound;
const Calls = calls_module.Calls;
const Front = @import("../front.zig").Front;
const GoView = @import("../go.zig").View;
const MemberLookup = calls_module.MemberLookup;
const Members = @import("members.zig").Members;
const Place = @import("../go.zig").semantic.Place;
const Semantic = @import("../go.zig").semantic.Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const View = @import("../view.zig").View;
const calls_module = @import("../calls.zig");
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const none = @import("../semantic.zig").none;

const Body = union(enum) {
    absent,
    literal: GoView,
    unknown,
};

const Embedded = struct {
    is_repeated: bool,
    node: u32,
};

const Level = struct {
    end: u32,
    first: u32,
};

pub const Found = union(enum) {
    field: GoView,
    method: u32,
};

const Member = union(enum) {
    absent,
    found: ?Found,
    unknown,
};

pub const Named = union(enum) {
    declared: GoView,
    elsewhere,
    imported,
    nameless,
};

pub const Results = struct {
    node: u32,
    types: ArrayType(u32),
    values: ArrayType(u32),

    pub fn create(
        gpa: std.mem.Allocator,
        node_count_max: u32,
    ) std.mem.Allocator.Error!*Results {
        comptime assert(result_count_max > 0);
        assert(node_count_max > 0);

        const results = try gpa.create(Results);
        errdefer gpa.destroy(results);

        var types: ArrayType(u32) = try .init(gpa, result_count_max);
        errdefer types.deinit(gpa);

        results.* = .{ .node = none, .types = types, .values = try .init(gpa, node_count_max) };

        assert(results.types.empty());

        return results;
    }

    pub fn destroy(results: *Results, gpa: std.mem.Allocator) void {
        assert(results.types.capacity() == result_count_max);
        assert(results.types.count() <= results.types.capacity());

        results.values.deinit(gpa);
        results.types.deinit(gpa);
        gpa.destroy(results);
    }

    pub fn begin(results: *Results, node_count: u32) void {
        assert(results.values.empty());
        assert(node_count <= results.values.capacity());

        for (0..node_count) |_| results.values.push(value_unread);

        assert(results.values.count() == node_count);
    }

    pub fn clear(results: *Results) void {
        assert(results.types.capacity() == result_count_max);

        results.node = none;
        results.types.clear();
        results.values.clear();

        assert(results.types.empty());
    }

    pub fn type_at(results: *Results, returns: View, position: u32) ?View {
        assert(returns == .go);
        assert(returns.index() < returns.node_count());
        assert(position < none);

        if (returns.go.kind() != .field_list) return if (position == 0) returns else null;
        if (returns.index() != results.node) results.collect(returns.go);
        if (position >= results.types.count()) return null;

        return .{ .go = returns.go.at(results.types.get(position)) };
    }

    pub fn value_at(results: *const Results, node: u32) ?u32 {
        assert(node > 0);
        if (node >= results.values.count()) return null;

        const value = results.values.get(node);
        return if (value == value_unread) null else value;
    }

    pub fn value_put(results: *Results, read: struct { node: u32, value: u32 }) void {
        assert(read.node > 0);
        assert(read.value != value_unread);
        if (read.node >= results.values.count()) return;

        results.values.slice()[read.node] = read.value;
    }

    fn collect(results: *Results, returns: GoView) void {
        assert(returns.kind() == .field_list);
        assert(returns.node != results.node);

        results.types.clear();
        results.node = returns.node;

        var fields = returns.children_of(.field);

        for (0..child_count_max) |_| {
            const field = (fields.next() orelse return).as_field().?;
            const spelled = field.type_of() orelse return;
            const result_count = @max(field.names().remaining, 1);

            for (0..result_count) |_| {
                if (results.types.full()) return;

                results.types.push(spelled.node);
            }
        }
    }
};

const Search = struct {
    calls: *const Calls,
    count: u32,
    depth: u32,
    front: *const Front,
    items: [embedded_count_max]Embedded,
    name: []const u8,
    unknown_depth: u32,

    fn run(search: *Search) ?Found {
        assert(search.count == 1);
        assert(search.depth == 0);

        var level: Level = .{ .end = 1, .first = 0 };

        for (0..embedded_count_max) |_| {
            if (level.first == level.end) return null;

            switch (search.member_among(level)) {
                .absent => {},
                .found => |found| return if (search.unknown_depth < search.depth) null else found,
                .unknown => search.unknown_depth = @min(search.unknown_depth, search.depth),
            }

            if (search.calls.truncated.fields) return null;

            const seen_count = level.end;

            search.depth += 1;

            for (level.first..seen_count) |position| {
                const item = search.items[position];
                if (!search.fields_push(item, seen_count)) return null;
            }

            level = .{ .end = search.count, .first = seen_count };
        }

        return null;
    }

    fn member_among(search: *const Search, level: Level) Member {
        assert(level.first < level.end);
        assert(level.end == search.count);

        var member: Member = .absent;

        for (search.items[level.first..level.end]) |item| {
            switch (search.member_of(item.node)) {
                .absent => {},
                .found => |found| {
                    if (item.is_repeated) return .{ .found = null };
                    if (member == .found) return .{ .found = null };

                    member = .{ .found = found };
                },
                .unknown => if (member == .absent) {
                    member = .unknown;
                },
            }
        }

        return member;
    }

    fn member_of(search: *const Search, node: u32) Member {
        assert(node < search.front.node_count());
        assert(search.name.len > 0);

        const named = search.front.view_as(GoView, node);

        if (named.kind() == .type_spec) {
            if (search.method_of(named)) |row| return .{ .found = .{ .method = row } };
        }

        const literal = switch (body_of(search.front, named)) {
            .absent => return .absent,
            .literal => |held| held,
            .unknown => return .unknown,
        };

        if (search.field_of(literal)) |field| return .{ .found = .{ .field = field } };
        if (literal.kind() != .interface_type) return .absent;

        var embedded = search.calls.members_promoted.rows_of(.at_container(literal.node));

        for (0..search.calls.members_promoted.entries.count()) |_| {
            const node_field = embedded.next() orelse return .absent;
            const field = search.front.view_as(GoView, node_field).as_field() orelse continue;
            if (holder_of(field.view) == literal.node) return .unknown;
        }

        return .absent;
    }

    fn method_of(search: *const Search, specification: GoView) ?u32 {
        const calls = search.calls;
        const front = search.front;

        assert(specification.kind() == .type_spec);
        assert(search.name.len > 0);

        if (!is_package_level(specification)) return null;

        const name = specification.child_first().?.text(front.source);
        const lookup: MemberLookup = .{ .held = name, .name = search.name };
        if (calls.method_direct_in(front, &lookup)) |row| return row;

        const rows = calls.rows.const_slice();
        const member: Members.Member = .{ .language = .go, .name = search.name };
        var aliased = calls.members_promoted.rows_of(.within(member, specification.node));

        for (0..calls.members_promoted.entries.count()) |_| {
            const row = aliased.next() orelse return null;
            if (row >= rows.len) continue;

            const function = &rows[row];
            if (!std.mem.eql(u8, function.name.text(front.source), search.name)) continue;

            const container = function.container orelse continue;
            const held = aliased_by(calls, front, container) orelse continue;
            if (held.node == specification.node) return row;
        }

        return null;
    }

    fn field_of(search: *const Search, literal: GoView) ?GoView {
        const front = search.front;

        assert(literal.kind() == .interface_type or literal.kind() == .struct_type);
        assert(search.name.len > 0);

        const member: Members.Member = .{ .language = .go, .name = search.name };
        var held = search.calls.members_promoted.rows_of(.within(member, literal.node));

        for (0..search.calls.members_promoted.entries.count()) |_| {
            const node = held.next() orelse return null;
            const name = front.view_as(GoView, node);
            if (name.kind() != .ident) continue;
            if (!std.mem.eql(u8, name.text(front.source), search.name)) continue;

            const field = field_above(name) orelse continue;
            if (holder_of(field) == literal.node) return field;
        }

        return null;
    }

    fn fields_push(search: *Search, item: Embedded, seen_count: u32) bool {
        const front = search.front;

        assert(item.node < front.node_count());
        assert(seen_count <= search.count);

        const literal = switch (body_of(front, front.view_as(GoView, item.node))) {
            .absent, .unknown => return true,
            .literal => |held| held,
        };
        if (literal.kind() != .struct_type) return true;

        var embedded = search.calls.members_promoted.rows_of(.at_container(literal.node));

        for (0..embedded_count_max) |_| {
            const node = embedded.next() orelse return true;
            const field = front.view_as(GoView, node).as_field() orelse continue;
            if (holder_of(field.view) != literal.node) continue;

            const spelled = field.type_of() orelse continue;
            if (!search.type_push(spelled, item.is_repeated, seen_count)) return false;
        }

        return embedded.next() == null;
    }

    fn type_push(search: *Search, spelled: GoView, is_repeated: bool, seen_count: u32) bool {
        const front = search.front;

        assert(spelled.node < front.node_count());
        assert(seen_count <= search.count);
        assert(search.count <= embedded_count_max);

        const specification = switch (unaliased_of(front, spelled_type_of(front, spelled))) {
            .declared => |held| held,
            .elsewhere => {
                if (std.mem.eql(u8, spelled.text(front.source), "error")) {
                    if (!std.mem.eql(u8, search.name, "Error")) return true;
                }

                search.unknown_depth = @min(search.unknown_depth, search.depth);

                return true;
            },
            .imported => {
                if (is_exported(search.name)) {
                    search.unknown_depth = @min(search.unknown_depth, search.depth);
                }

                return true;
            },
            .nameless => return true,
        };

        for (search.items[0..search.count], 0..) |*item, position| {
            if (item.node != specification.node) continue;
            if (position >= seen_count) item.is_repeated = true;

            return true;
        }

        if (search.count == embedded_count_max) return false;

        search.items[search.count] = .{
            .is_repeated = is_repeated,
            .node = specification.node,
        };
        search.count += 1;

        return true;
    }
};

const alias_count_max: u32 = 32;
const embedded_count_max: u32 = 64;
const result_count_max: u32 = 1 << 12;
const value_unread: u32 = 0;

pub fn embedded_name_token(member: View) ?u32 {
    assert(member == .go);
    assert(member.index() < member.node_count());

    const field = member.go.as_field() orelse return null;
    const list = field.view.parent() orelse return null;
    const holder = list.parent() orelse return null;
    if (holder.kind() != .struct_type) return null;

    const spelled = field.type_of() orelse return null;
    const name = type_name_of(spelled) orelse return null;

    assert(name.node > member.go.node);

    return name.token_start();
}

pub fn function_valued_of(front: *const Front, binding: u32) ?View {
    assert(front.language == .go);
    assert(binding < front.bindings().count());

    const placed = place_of(front, binding);
    if (placed.value_node == none) return null;
    if (placed.position != 0) return null;

    const value = front.view(placed.value_node) orelse return null;
    return if (value.as_function() == null) null else value;
}

pub fn guarded_type_of(bound: *const Bound) ?GoView {
    const switched = bound.declaring.go.parent().?;

    assert(switched.kind() == .type_switch_stmt);
    assert(bound.reference.index() > switched.node);

    var clause = bound.reference.go;

    for (0..frame_depth_max) |_| {
        const above = clause.parent() orelse return null;
        const outer = above.parent() orelse return null;
        if (outer.node == switched.node) break;

        clause = above;
    }

    if (clause.kind() != .case_clause) return null;

    const spelled = clause.child_first() orelse return null;
    var positions = clause.positions();

    for (0..clause.raw.len) |_| {
        const position = positions.next() orelse return null;

        switch (clause.token_kind(position)) {
            .colon => return if (spelled.token_end() <= position) spelled else null,
            .comma => return null,
            else => {},
        }
    }

    return null;
}

pub fn guards_a_switch(declaring: GoView) bool {
    assert(declaring.node < declaring.tree.count());
    assert(declaring.tokens.len == declaring.raw.len);

    if (declaring.kind() != .assign_stmt) return false;

    const above = declaring.parent() orelse return false;
    if (above.kind() != .type_switch_stmt) return false;

    const value = declaring.children().last() orelse return false;
    if (value.kind() != .type_assert_expr) return false;
    return value.holds(.type_keyword);
}

pub fn member_found(
    calls: *const Calls,
    front: *const Front,
    query: struct { held: GoView, name: []const u8 },
) ?Found {
    assert(front.language == .go);
    assert(query.held.node < front.node_count());

    if (query.name.len == 0) return null;

    const current = query.held.unparenthesized();

    switch (current.kind()) {
        .interface_type, .struct_type => {
            return searched(calls, front, &.{ .name = query.name, .node = current.node });
        },
        else => {},
    }

    const name = type_name_of(current) orelse return null;
    const lookup: MemberLookup = .{ .held = name.text(front.source), .name = query.name };

    return found_in(calls, front, spelled_type_of(front, current), &lookup);
}

pub fn method_row_of(calls: *const Calls, front: *const Front, lookup: *const MemberLookup) ?u32 {
    assert(front.language == .go);
    assert(lookup.container_node == null);

    if (lookup.held.len == 0) return null;
    if (lookup.name.len == 0) return null;

    const named = held_type_of(calls, front, lookup.held);

    return switch (found_in(calls, front, named, lookup) orelse return null) {
        .field => null,
        .method => |row| row,
    };
}

pub fn named_type_of(front: *const Front, name: GoView) Named {
    assert(name.kind() == .ident);
    assert(name.node < front.node_count());

    if (name.parent()) |above| {
        if (above.kind() == .type_spec) {
            if (above.child_first().?.node == name.node) return .{ .declared = above };
        }
    }

    const bindings = front.bindings();
    const index = bindings.reference_declared_named(name.span()) orelse return .elsewhere;

    return declared_type_of(front, bindings.reference_at(index).declared().?);
}

pub fn place_of(front: *const Front, binding: u32) Place {
    assert(front.language == .go);
    assert(binding < front.bindings().count());

    return semantic_of(front).extension.places[binding];
}

pub fn promoted_collect(calls: *Calls, front: *const Front) void {
    assert(front.language == .go);
    assert(calls.members_promoted.entries.empty());

    var is_aliased = false;

    for (front.nodes_of(.@"struct")) |position| {
        const holder = front.view_as(GoView, position);

        if (holder.kind() == .type_spec) {
            if (holder.holds(.equal)) is_aliased = true;

            continue;
        }

        const list = holder.child_first_of(.field_list) orelse continue;
        var fields = list.children_of(.field);

        for (0..child_count_max) |_| {
            const field = fields.next() orelse break;

            field_collect(calls, front, .{ .field = field, .holder = position }) catch {
                calls.truncated.fields = true;

                return;
            };
        }
    }

    if (is_aliased) aliased_collect(calls, front);
}

pub fn semantic_of(front: *const Front) *const Semantic {
    assert(front.language == .go);

    return switch (front.bindings()) {
        .go => |held| held,
        else => unreachable,
    };
}

pub fn spelled_type_of(front: *const Front, spelled: GoView) Named {
    assert(spelled.node < front.node_count());
    assert(front.language == .go);

    const name = type_name_of(spelled) orelse return .nameless;
    const above = name.parent() orelse return .nameless;
    if (above.kind() == .selector_expr) return .imported;

    return named_type_of(front, name);
}

pub fn type_name_of(spelled: GoView) ?GoView {
    assert(spelled.node < spelled.tree.count());
    assert(spelled.tokens.len == spelled.raw.len);

    var current = spelled;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .ident => return current,
            .index_expr, .index_list_expr, .paren_expr, .star_expr => {
                current = current.child_first() orelse return null;
            },
            .selector_expr => return current.children_of(.ident).last(),
            else => return null,
        }
    }

    return null;
}

fn aliased_by(calls: *const Calls, front: *const Front, container: Span) ?GoView {
    assert(front.language == .go);
    assert(container.end() <= front.source.len);

    const named = held_type_of(calls, front, container.text(front.source));

    return switch (unaliased_of(front, named)) {
        .declared => |held| if (held.node == named.declared.node) null else held,
        .elsewhere, .imported, .nameless => null,
    };
}

fn aliased_collect(calls: *Calls, front: *const Front) void {
    assert(front.language == .go);
    assert(calls.rows.count() <= calls.rows.capacity());

    for (calls.rows.const_slice(), 0..) |*function, row| {
        const container = function.container orelse continue;
        const name = function.name.text(front.source);
        if (name.len == 0) continue;

        const held = aliased_by(calls, front, container) orelse continue;

        if (calls.members_promoted.entries.full()) {
            calls.truncated.fields = true;

            return;
        }

        const member: Members.Member = .{ .language = .go, .name = name };

        calls.members_promoted.push(.within(member, held.node), @intCast(row));
    }
}

fn body_of(front: *const Front, named: GoView) Body {
    assert(front.language == .go);
    assert(named.node < front.node_count());

    if (named.kind() != .type_spec) return .{ .literal = named };

    var current = named;

    for (0..alias_count_max) |_| {
        const held = current.as_specification().?.type_spelled() orelse return .absent;
        const spelled = held.unparenthesized();

        switch (spelled.kind()) {
            .ident, .index_expr, .index_list_expr, .selector_expr => {},
            .interface_type, .struct_type => return .{ .literal = spelled },
            else => return .absent,
        }

        current = switch (unaliased_of(front, spelled_type_of(front, spelled))) {
            .declared => |declared| declared,
            .elsewhere, .imported => return .unknown,
            .nameless => return .absent,
        };
    }

    return .unknown;
}

fn declared_type_of(front: *const Front, binding: u32) Named {
    assert(binding < front.bindings().count());
    assert(front.language == .go);

    const name = front.view_as(GoView, semantic_of(front).at(binding).node);
    const above = name.parent() orelse return .nameless;
    if (above.kind() != .type_spec) return .nameless;
    if (above.child_first().?.node != name.node) return .nameless;

    return .{ .declared = above };
}

fn field_above(name: GoView) ?GoView {
    assert(name.kind() == .ident);
    assert(name.node > 0);

    var current = name;

    for (0..frame_depth_max) |_| {
        current = current.parent() orelse return null;
        if (current.kind() == .field) return current;
    }

    return null;
}

fn field_collect(
    calls: *Calls,
    front: *const Front,
    held: struct { field: GoView, holder: u32 },
) error{Truncated}!void {
    assert(held.field.kind() == .field);
    assert(held.field.node > held.holder);

    var names = held.field.as_field().?.names();
    var name_count: u32 = 0;

    for (0..child_count_max) |_| {
        const name = names.next() orelse break;

        name_count += 1;

        try name_collect(calls, front, .{ .holder = held.holder, .name = name });
    }

    if (name_count > 0) return;

    const spelled = held.field.as_field().?.type_of() orelse return;
    const name = type_name_of(spelled) orelse return;

    try name_collect(calls, front, .{ .holder = held.holder, .name = name });

    if (calls.members_promoted.entries.full()) return error.Truncated;

    calls.members_promoted.push(.at_container(held.holder), held.field.node);
}

fn found_in(
    calls: *const Calls,
    front: *const Front,
    named: Named,
    lookup: *const MemberLookup,
) ?Found {
    assert(front.language == .go);
    assert(lookup.name.len > 0);
    if (named == .declared) assert(named.declared.node < front.node_count());

    const is_spelled = switch (named) {
        .declared => |held| is_package_level(held),
        .elsewhere => true,
        .imported, .nameless => false,
    };

    if (is_spelled) {
        if (calls.method_direct_in(front, lookup)) |row| return .{ .method = row };
    }

    const specification = switch (unaliased_of(front, named)) {
        .declared => |held| held,
        .elsewhere, .imported, .nameless => return null,
    };

    return searched(calls, front, &.{ .name = lookup.name, .node = specification.node });
}

fn held_type_of(calls: *const Calls, front: *const Front, held: []const u8) Named {
    assert(held.len > 0);
    assert(front.language == .go);

    if (calls.source_offset_of(held)) |offset| {
        if (front.view_at(.name, offset)) |name| {
            if (name.span().length == held.len) return named_type_of(front, name.go);
        }
    }

    if (front.bindings() == .empty) return .elsewhere;

    const index = front.bindings().binding_newest(0, &.{
        .name = held,
        .source = front.source,
    }) orelse return .elsewhere;

    return declared_type_of(front, index);
}

fn holder_of(field: GoView) ?u32 {
    assert(field.kind() == .field);
    assert(field.node > 0);

    const list = field.parent() orelse return null;
    const holder = list.parent() orelse return null;

    return switch (holder.kind()) {
        .interface_type, .struct_type => holder.node,
        else => null,
    };
}

fn is_exported(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return std.ascii.isUpper(name[0]) or !std.ascii.isAscii(name[0]);
}

fn is_package_level(specification: GoView) bool {
    assert(specification.kind() == .type_spec);
    assert(specification.node > 0);

    const declaration = specification.parent() orelse return false;
    const above = declaration.parent() orelse return false;

    return above.kind() == .file;
}

fn name_collect(
    calls: *Calls,
    front: *const Front,
    held: struct { holder: u32, name: GoView },
) error{Truncated}!void {
    assert(held.name.node > held.holder);
    assert(held.name.node < front.node_count());

    const text = held.name.text(front.source);
    if (text.len == 0) return;
    if (calls.members_promoted.entries.full()) return error.Truncated;

    const member: Members.Member = .{ .language = .go, .name = text };

    calls.members_promoted.push(.within(member, held.holder), held.name.node);
}

fn searched(
    calls: *const Calls,
    front: *const Front,
    query: *const struct { name: []const u8, node: u32 },
) ?Found {
    assert(query.name.len > 0);
    assert(query.node < front.node_count());

    var search: Search = .{
        .calls = calls,
        .count = 1,
        .depth = 0,
        .front = front,
        .items = undefined,
        .name = query.name,
        .unknown_depth = none,
    };

    search.items[0] = .{ .is_repeated = false, .node = query.node };

    return search.run();
}

fn unaliased_of(front: *const Front, named: Named) Named {
    assert(front.language == .go);
    if (named == .declared) assert(named.declared.kind() == .type_spec);

    var current = named;

    for (0..alias_count_max) |_| {
        const specification = switch (current) {
            .declared => |held| held,
            .elsewhere, .imported, .nameless => return current,
        };
        if (!specification.holds(.equal)) return current;

        const spelled = specification.as_specification().?.type_spelled() orelse return current;
        if (type_name_of(spelled) == null) return current;

        current = spelled_type_of(front, spelled);
    }

    return .nameless;
}

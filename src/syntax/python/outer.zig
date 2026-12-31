const std = @import("std");
const assert = std.debug.assert;
const BindingKind = @import("semantic.zig").BindingKind;
const Kind = @import("kind.zig").Kind;
const Position = @import("../semantic.zig").Position;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Resolution = @import("../semantic.zig").Resolution;
const Rules = @import("semantic.zig").Rules;
const ScopeKind = @import("semantic.zig").ScopeKind;
const Scoping = @import("semantic.zig").Scoping;
const Semantic = @import("semantic.zig").Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Tree = @import("../tree.zig").TreeType(Kind);
const View = @import("ast.zig").View;
const attribute_depth_max = @import("semantic.zig").attribute_depth_max;
const capture_cell = @import("inlining.zig").capture_cell;
const capture_class = @import("inlining.zig").capture_class;
const capture_global = @import("inlining.zig").capture_global;
const chain_note = @import("semantic.zig").chain_note;
const identifier = @import("identifier.zig");
const none = @import("../semantic.zig").none;
const scope_depth_max = @import("semantic.zig").scope_depth_max;
const spelling_of = @import("semantic.zig").spelling_of;
const stdlib = @import("stdlib.zig");
const Binding = Semantic.Binding;
const Reference = Semantic.Reference;

pub const NameQuery = struct {
    name: []const u8,
    source: []const u8,
};

const BindingPair = struct {
    binding: u32,
    stored: u32,
};

const BlockHit = struct {
    is_classed: bool,
    scope: u32,
};

const BlockOutcome = union(enum) {
    hit: BlockHit,
    next,
    stop,
};

const ScopeBound = struct {
    bound: u32,
    scope: u32,
};

pub const ClassCell = enum {
    class,
    classdict,
    conditional_annotations,

    pub fn is_dropped(cell: ClassCell, version: PythonVersion) bool {
        const result = switch (cell) {
            .class => version.at_least(.py312),
            .classdict, .conditional_annotations => version.at_least(.py313),
        };

        if (result) assert(version.at_least(.py312));

        return result;
    }

    pub fn is_filled(cell: ClassCell) bool {
        const result = cell != .class;

        assert(cell.text().len > 0);

        return result;
    }

    pub fn is_masked(cell: ClassCell, version: PythonVersion) bool {
        const result = cell != .classdict or !version.at_least(.py314);

        if (!result) assert(cell.is_owned(version));

        return result;
    }

    pub fn is_owned(cell: ClassCell, version: PythonVersion) bool {
        const result = switch (cell) {
            .class => true,
            .classdict => version.at_least(.py312),
            .conditional_annotations => version.at_least(.py314),
        };

        if (cell == .class) assert(result);

        return result;
    }

    pub fn of(name: []const u8) ?ClassCell {
        assert(name.len > 0);
        assert(name.len <= std.math.maxInt(u32));

        return for (std.enums.values(ClassCell)) |cell| {
            if (identifier.equal(name, cell.text())) break cell;
        } else null;
    }

    pub fn text(cell: ClassCell) []const u8 {
        const result = switch (cell) {
            .class => "__class__",
            .classdict => "__classdict__",
            .conditional_annotations => "__conditional_annotations__",
        };

        assert(identifier.is_ascii(result));

        return result;
    }
};

pub const AllTouch = enum {
    direct,
    indirect,
    none,
};

const ExportMark = struct {
    is_assigned: bool,
    is_explicit: bool,
};

const exports_readers = [_][]const u8{
    "all",
    "any",
    "bool",
    "dict",
    "enumerate",
    "filter",
    "frozenset",
    "isinstance",
    "iter",
    "len",
    "list",
    "map",
    "max",
    "min",
    "print",
    "repr",
    "reversed",
    "set",
    "sorted",
    "str",
    "sum",
    "tuple",
    "type",
    "zip",
};

pub fn block_scopes(semantic: *Semantic, source: []const u8, options: *const Rules.Options) void {
    const captures = options.captures;

    assert(source.len <= std.math.maxInt(u32));
    assert(semantic.scope_count() > 0);

    captures_apply(semantic, source, options);
    variables_link(semantic);

    for (semantic.references.slice(), 0..) |*reference, index| {
        if (reference.context == .store) continue;

        const is_captured = captures.len > 0 and captures[index] != none;
        if (is_captured) continue;

        const hit = block_hit_of(semantic, source, reference) orelse continue;

        const resolution = if (hit.is_classed)
            global_resolution(semantic, source, reference, options)
        else
            local_resolution(semantic, source, reference, hit.scope);

        resolution_replace(semantic, reference, resolution);
        reference.dead_zone = !hit.is_classed and resolution == .bound;
    }

    type_scopes_settle(semantic);
}

fn variables_link(semantic: *Semantic) void {
    const bindings = semantic.binding_slice();
    const links = &semantic.reference_first;

    assert(links.empty());
    assert(bindings.len <= links.capacity());

    for (bindings, 0..) |*held, index| {
        const first = if (held.name_previous == none) none else links.get(held.name_previous);

        links.push(variable_first(semantic, .{ .first = first, .index = @intCast(index) }));
    }

    assert(links.count() == bindings.len);
}

fn variable_first(semantic: *const Semantic, pair: struct { first: u32, index: u32 }) u32 {
    assert(pair.index < semantic.count());
    if (pair.first != none) assert(pair.first < pair.index);

    const held = semantic.at(pair.index);

    if (!is_variable(semantic, &held)) return pair.first;
    if (pair.first == none) return pair.index;

    const is_earlier = held.extension.order < semantic.at(pair.first).extension.order;

    return if (is_earlier) pair.index else pair.first;
}

fn is_variable(semantic: *const Semantic, held: *const Binding) bool {
    assert(held.scope < semantic.scope_count());

    if (held.kind == .comprehension_variable) return true;
    if (semantic.scope_at(held.scope).kind == .comprehension) return false;
    return held.kind.binds();
}

fn type_scopes_settle(semantic: *Semantic) void {
    const scopes = semantic.scopes.slice();

    assert(scopes.len > 0);
    assert(scopes[0].kind == .module);

    const is_hidden = for (scopes) |*scope| {
        if (scope.extension.class_lookup == .hidden) break true;
    } else false;

    if (!is_hidden) return;

    for (semantic.reference_slice()) |*reference| {
        if (reference.extension.flags.forward) continue;

        const binding = switch (reference.resolution) {
            .bound => |index| semantic.at(index),
            .builtin, .external, .maybe, .unresolved => continue,
        };

        if (binding.kind != .type_parameter) continue;
        if (binding.scope == reference.scope) continue;

        const extension = &scopes[binding.scope].extension;
        if (extension.class_lookup == .hidden) extension.class_lookup = .missing;
    }
}

fn captures_apply(semantic: *Semantic, source: []const u8, options: *const Rules.Options) void {
    const captures = options.captures;

    assert(source.len <= std.math.maxInt(u32));

    if (captures.len == 0) return;

    const references = semantic.references.slice();

    assert(captures.len == references.len);

    for (captures, references) |capture, *reference| {
        if (capture == none) continue;
        if (capture != capture_global) assert(options.version.at_least(.py312));

        switch (capture) {
            capture_cell => {
                resolution_replace(semantic, reference, .builtin);
                reference.dead_zone = false;
            },
            capture_class => class_resolve(semantic, source, reference),
            capture_global => {
                const resolution = global_resolution(semantic, source, reference, options);

                resolution_replace(semantic, reference, resolution);
                reference.dead_zone = false;
            },
            else => variable_resolve(semantic, reference, capture),
        }
    }
}

fn variable_resolve(semantic: *Semantic, reference: *Reference, index: u32) void {
    assert(index < semantic.count());

    const variable = semantic.at(index);

    assert(variable.kind == .comprehension_variable);
    assert(variable.name_hash == reference.name_hash);

    resolution_replace(semantic, reference, .{ .bound = index });
    reference.dead_zone = reference.context != .store and
        !variable.extension.flags.stored_outside;
}

fn class_resolve(semantic: *Semantic, source: []const u8, reference: *Reference) void {
    assert(source.len <= std.math.maxInt(u32));

    const class = enclosing_class_of(semantic, reference.scope).?;

    assert(reference.context == .load);
    assert(semantic.scope_at(reference.scope).kind == .type);

    const index = semantic.match_in(source, reference, reference.namespace, class, .{
        .crossed_function = false,
        .from_type = true,
        .redirected = false,
        .start = false,
    }) orelse return;

    if (!semantic.at(index).kind.binds()) return;

    resolution_replace(semantic, reference, .{ .bound = index });
    reference.dead_zone = false;
}

pub fn enclosing_class_of(semantic: *const Semantic, start: u32) ?u32 {
    assert(start < semantic.scope_count());
    assert(semantic.scope_count() > 0);

    var scope = start;

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return null;

        const held = semantic.scope_at(scope);

        switch (held.kind) {
            .class => return scope,
            .type, .type_alias => {},
            else => return null,
        }

        if (held.parent != none) assert(held.parent < scope);

        scope = held.parent;
    }

    return null;
}

fn block_hit_of(
    semantic: *const Semantic,
    source: []const u8,
    reference: *const Reference,
) ?BlockHit {
    assert(reference.scope < semantic.scope_count());
    assert(reference.name.end() <= source.len);

    const bound = switch (reference.resolution) {
        .bound => |index| semantic.at(index).scope,
        .builtin, .external, .maybe, .unresolved => none,
    };

    const query: NameQuery = .{
        .name = spelling_of(semantic, source, reference),
        .source = source,
    };

    const start = Rules.start_scope(semantic, source, reference);

    if (start != reference.scope) {
        if (start == 0) return null;
        if (start == bound) return null;
        if (!local_in(semantic, &query, start)) return null;
        return .{ .is_classed = false, .scope = start };
    }

    switch (block_class_first(semantic, &query, reference, bound)) {
        .hit => |hit| return hit,
        .next => {},
        .stop => return null,
    }

    if (bound == reference.scope) return null;

    var scope = reference.scope;
    var position: Position = .{ .crossed_function = false, .redirected = false, .start = true };

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return null;

        const held = semantic.scope_at(scope);

        if (!Rules.skips(held.kind, position)) {
            if (scope == bound) return null;

            switch (block_scope_hit(semantic, &query, .{ .bound = bound, .scope = scope })) {
                .hit => |found| return found,
                .next => {},
                .stop => return null,
            }
        }

        if (reference.context == .delete) return null;

        position.from_type = (position.start or position.from_type) and Rules.types(held.kind);
        position.start = false;
        position.crossed_function = position.crossed_function or Rules.crosses(held.kind);
        scope = held.parent;
    }

    return null;
}

fn block_class_first(
    semantic: *const Semantic,
    query: *const NameQuery,
    reference: *const Reference,
    bound: u32,
) BlockOutcome {
    assert(query.source.len <= std.math.maxInt(u32));
    assert(query.name.len > 0);
    assert(reference.scope < semantic.scope_count());
    assert(bound == none or bound < semantic.scope_count());

    if (!reference.extension.flags.class_first) return .next;

    const class_scope = enclosing_class_of(semantic, reference.scope) orelse return .next;
    if (class_scope == bound) return .stop;
    return block_class_hit(semantic, query, .{ .bound = bound, .scope = class_scope });
}

fn block_class_hit(
    semantic: *const Semantic,
    query: *const NameQuery,
    target: ScopeBound,
) BlockOutcome {
    assert(target.scope < semantic.scope_count());
    assert(target.scope != target.bound);
    assert(semantic.scope_at(target.scope).kind == .class);
    assert(target.bound == none or target.bound < semantic.scope_count());

    const is_owned = local_in(semantic, query, target.scope) or
        declared_in(semantic, query, target.scope) == .global;

    if (!is_owned) return .next;

    return switch (target.bound) {
        0, none => .stop,
        else => .{ .hit = .{ .is_classed = true, .scope = target.scope } },
    };
}

fn block_scope_hit(
    semantic: *const Semantic,
    query: *const NameQuery,
    target: ScopeBound,
) BlockOutcome {
    assert(target.scope < semantic.scope_count());
    assert(target.scope != target.bound);
    assert(target.bound == none or target.bound < semantic.scope_count());

    switch (semantic.scope_at(target.scope).kind) {
        .class => return block_class_hit(semantic, query, target),
        .comprehension, .function, .lambda, .type, .type_alias => {},
        .module => return .next,
    }

    if (!local_in(semantic, query, target.scope)) return .next;
    return .{ .hit = .{ .is_classed = false, .scope = target.scope } };
}

fn crosses_to_module(semantic: *const Semantic, scope: u32) bool {
    assert(scope < semantic.scope_count());

    var held = scope;

    for (0..scope_depth_max + 1) |_| {
        if (held == none) return false;

        const enclosing = semantic.scope_at(held);
        if (Rules.crosses(enclosing.kind)) return true;

        held = enclosing.parent;
    }

    return false;
}

fn global_resolution(
    semantic: *const Semantic,
    source: []const u8,
    reference: *const Reference,
    options: *const Rules.Options,
) Resolution {
    assert(reference.scope < semantic.scope_count());
    assert(reference.name.end() <= source.len);

    const position: Position = .{
        .crossed_function = crosses_to_module(semantic, reference.scope),
        .redirected = false,
        .start = false,
    };

    const bound = semantic.match_in(source, reference, reference.namespace, 0, position);

    if (bound) |index| return .{ .bound = index };
    if (Rules.is_builtin(spelling_of(semantic, source, reference), options)) return .builtin;
    if (semantic.scope_at(0).dynamic) return .maybe;

    return .unresolved;
}

fn local_in(semantic: *const Semantic, query: *const NameQuery, scope: u32) bool {
    assert(query.source.len <= std.math.maxInt(u32));
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);

    const newest = semantic.binding_newest(scope, &.{
        .name = query.name,
        .source = query.source,
    }) orelse return false;

    return semantic.at(newest).extension.declared == null;
}

fn local_resolution(
    semantic: *const Semantic,
    source: []const u8,
    reference: *const Reference,
    scope: u32,
) Resolution {
    assert(scope < semantic.scope_count());
    assert(reference.name.end() <= source.len);

    const name = spelling_of(semantic, source, reference);

    const newest = semantic.binding_newest(scope, &.{
        .name = name,
        .source = source,
    }) orelse return .unresolved;

    const first = semantic.reference_first.get(newest);

    return if (first == none) .unresolved else .{ .bound = first };
}

fn resolution_replace(semantic: *Semantic, reference: *Reference, resolution: Resolution) void {
    assert(reference.scope < semantic.scope_count());
    if (resolution == .bound) assert(resolution.bound < semantic.count());

    const bindings = semantic.bindings.slice();

    switch (reference.resolution) {
        .bound => |index| {
            assert(bindings[index].reference_count > 0);

            bindings[index].reference_count -= 1;
        },
        .builtin, .external, .maybe, .unresolved => {},
    }

    switch (resolution) {
        .bound => |index| bindings[index].reference_count += 1,
        .builtin, .external, .maybe, .unresolved => {},
    }

    reference.resolution = resolution;
}

pub fn answers_in(
    semantic: *const Semantic,
    query: *const NameQuery,
    scope: u32,
) bool {
    assert(query.source.len <= std.math.maxInt(u32));
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);

    return answering_newest(semantic, query, scope) != null;
}

fn answering_newest(semantic: *const Semantic, query: *const NameQuery, scope: u32) ?u32 {
    assert(scope < semantic.scope_count());
    assert(semantic.extension.links.count() == semantic.count());

    const newest = semantic.binding_newest(scope, &.{
        .name = query.name,
        .source = query.source,
    }) orelse return null;

    const index = semantic.extension.links.get(newest).answering;
    if (index == none) return null;

    assert(semantic.at(index).kind.answers());

    return index;
}

fn answering_older(semantic: *const Semantic, held: *const Binding) ?u32 {
    assert(held.kind.answers());
    assert(semantic.extension.links.count() == semantic.count());

    if (held.name_previous == none) return null;

    const index = semantic.extension.links.get(held.name_previous).answering;

    return if (index == none) null else index;
}

pub fn declared_in(
    semantic: *const Semantic,
    query: *const NameQuery,
    scope: u32,
) ?BindingKind {
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));

    const newest = semantic.binding_newest(scope, &.{
        .name = query.name,
        .source = query.source,
    }) orelse return null;

    const declared = semantic.at(newest).extension.declared orelse return null;

    assert(declared == .global or declared == .nonlocal);

    return declared;
}

pub fn deleted_before(
    semantic: *const Semantic,
    source: []const u8,
    reference: *const Reference,
) bool {
    assert(reference.scope < semantic.scope_count());
    assert(reference.name.end() <= source.len);

    if (reference.context == .store) return false;

    const name = spelling_of(semantic, source, reference);
    var index = semantic.binding_newest(reference.scope, &.{ .name = name, .source = source });

    for (0..semantic.count() + 1) |_| {
        const held = semantic.at(index orelse return false);

        if (held.from <= reference.name.offset) {
            if (held.extension.declared == null) return false;
            if (held.kind != .deletion) return false;
            return !held.extension.flags.restored;
        }

        index = if (held.name_previous == none) null else held.name_previous;
    }

    return false;
}

pub fn global_above(
    semantic: *const Semantic,
    query: *const NameQuery,
    scope: u32,
) ?u32 {
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));

    if (is_held_in(semantic, query, scope)) return null;

    var from_type = Rules.types(semantic.scope_at(scope).kind);
    var held = semantic.scope_at(scope).parent;

    for (0..scope_depth_max + 1) |_| {
        if (held == none) return null;

        const enclosing = semantic.scope_at(held);

        switch (enclosing.kind) {
            .class => if (from_type) {
                if (declared_in(semantic, query, held) == .global) return held;
                if (is_held_in(semantic, query, held)) return null;
            },
            .module => return null,
            .comprehension, .function, .lambda, .type, .type_alias => {
                const newest = semantic.binding_newest(held, &.{
                    .name = query.name,
                    .source = query.source,
                });

                if (newest) |index| {
                    if (semantic.at(index).extension.declared == .global) return held;
                }

                if (is_held_in(semantic, query, held)) return null;
            },
        }

        from_type = from_type and Rules.types(enclosing.kind);
        held = enclosing.parent;
    }

    return null;
}

fn is_held_in(semantic: *const Semantic, query: *const NameQuery, scope: u32) bool {
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);

    if (local_in(semantic, query, scope)) return true;
    return answers_in(semantic, query, scope);
}

pub fn redirect_of(
    semantic: *const Semantic,
    query: *const NameQuery,
    scope: u32,
) u32 {
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));

    const declared = declared_in(semantic, query, scope) orelse return scope;
    if (declared == .global) return 0;

    var held = semantic.scope_at(scope).parent;

    for (0..scope_depth_max + 1) |_| {
        if (held == none) break;

        const enclosing = semantic.scope_at(held);

        switch (enclosing.kind) {
            .class, .comprehension, .lambda, .module, .type_alias => {},
            .function, .type => if (local_in(semantic, query, held)) return held,
        }

        held = enclosing.parent;
    }

    return scope;
}

pub fn implicit_cell_of(
    semantic: *const Semantic,
    query: *const NameQuery,
    scope: u32,
    version: PythonVersion,
) ?u32 {
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));

    if (declared_in(semantic, query, scope) != .nonlocal) return null;
    if (!is_class_cell(query.name, version)) return null;

    var held = semantic.scope_at(scope).parent;

    for (0..scope_depth_max + 1) |_| {
        if (held == none) return null;

        const enclosing = semantic.scope_at(held);

        switch (enclosing.kind) {
            .class => return held,
            .function, .type => if (local_in(semantic, query, held)) return null,
            .module => return null,
            .comprehension, .lambda, .type_alias => {},
        }

        held = enclosing.parent;
    }

    return null;
}

pub fn deletions_declare(semantic: *Semantic, source: []const u8) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(semantic.scope_count() > 0);

    for (semantic.reference_slice()) |*reference| {
        if (reference.context != .delete) continue;
        if (reference.scope == 0) continue;

        const name = spelling_of(semantic, source, reference);

        const newest = semantic.binding_newest(reference.scope, &.{
            .name = name,
            .source = source,
        });

        if (newest != null) continue;

        const index = try semantic.declare(source, reference.scope, &.{
            .dead_zone_end = none,
            .extension = .{
                .branch = reference.extension.branch,
                .declared = null,
                .flags = .{
                    .mangled = reference.extension.flags.mangled,
                    .private = name[0] == '_',
                    .type_checking = reference.extension.flags.type_checking,
                },
                .order = reference.extension.order,
            },
            .from = none,
            .kind = .deletion,
            .name = reference.name,
            .node = reference.node,
        });

        chain_note(semantic, index);
    }
}

pub fn settle(
    semantic: *Semantic,
    source: []const u8,
    scoping: Scoping,
    version: PythonVersion,
) void {
    assert(source.len > 0);
    assert(semantic.count() > 0);
    assert(semantic.reference_first.empty());

    if (stores_moved(semantic, source, scoping, version)) bindings_rebuild(semantic, source);

    const repeated = stores_repeated(semantic, source);

    stores_keep(semantic);

    if (repeated) bindings_rebuild(semantic, source);

    semantic.reference_first.clear();

    assert(semantic.count() > 0);
}

fn scopes_marked(semantic: *Semantic) []u32 {
    const marks = &semantic.reference_first;

    marks.clear();

    for (semantic.binding_slice()) |held| marks.push(held.scope);

    assert(marks.count() == semantic.count());

    return marks.slice();
}

fn stores_moved(
    semantic: *Semantic,
    source: []const u8,
    scoping: Scoping,
    version: PythonVersion,
) bool {
    const bindings = semantic.bindings.slice();
    const marks = scopes_marked(semantic);

    assert(marks.len == bindings.len);
    assert(source.len <= std.math.maxInt(u32));

    var moved = references_moved(semantic, source, marks, version);

    for (bindings, 0..) |*held, position| {
        if (held.scope == 0) continue;

        if (held.kind == .deletion) {
            if (deletion_moved(semantic, source, held, marks, position, scoping, version)) {
                moved = true;
            }

            continue;
        }

        if (binding_non_store_moved(semantic, source, held, marks, position, version)) {
            moved = true;
        }
    }

    return moved;
}

fn references_moved(
    semantic: *Semantic,
    source: []const u8,
    marks: []u32,
    version: PythonVersion,
) bool {
    const bindings = semantic.bindings.slice();
    const captures = semantic.reference_next.const_slice();
    var index: u32 = 0;
    var moved = false;

    assert(source.len <= std.math.maxInt(u32));
    assert(marks.len == bindings.len);
    if (captures.len > 0) assert(captures.len == semantic.reference_count());

    for (semantic.reference_slice(), 0..) |*reference, position| {
        if (reference.context != .store) continue;

        const query: NameQuery = .{
            .name = spelling_of(semantic, source, reference),
            .source = source,
        };

        index = binding_stored(bindings, reference, index);

        const capture = if (captures.len == 0) none else captures[position];
        const is_captured = capture < bindings.len;

        if (!is_captured) {
            if (implicit_cell_of(semantic, &query, reference.scope, version) != null) {
                bindings[index].extension.flags.implicit_cell = true;
                index += 1;

                continue;
            }
        }

        if (semantic.scope_at(marks[index]).kind == .comprehension) {
            assert(bindings[index].kind == .named);

            index += 1;

            continue;
        }

        const scope = if (is_captured)
            bindings[capture].scope
        else
            redirect_of(semantic, &query, reference.scope);

        if (is_captured) bindings[index].from = none;

        moved = moved or scope != marks[index];
        marks[index] = scope;
        bindings[index].extension.flags.redirected = scope != reference.scope;
        index += 1;
    }

    assert(index <= bindings.len);

    return moved;
}

fn deletion_moved(
    semantic: *const Semantic,
    source: []const u8,
    held: *const Binding,
    marks: []u32,
    position: usize,
    scoping: Scoping,
    version: PythonVersion,
) bool {
    assert(held.kind == .deletion);
    assert(position < marks.len);
    assert(source.len <= std.math.maxInt(u32));

    if (scoping == .flow) return false;

    const query: NameQuery = .{
        .name = spelling_of(semantic, source, held),
        .source = source,
    };

    const implicit = implicit_cell_of(semantic, &query, held.scope, version) != null;

    if (!implicit) {
        const scope = redirect_of(semantic, &query, held.scope);
        if (scope == marks[position]) return false;
    }

    marks[position] = none;

    return true;
}

fn binding_non_store_moved(
    semantic: *const Semantic,
    source: []const u8,
    held: *Binding,
    marks: []u32,
    position: usize,
    version: PythonVersion,
) bool {
    assert(position < marks.len);
    assert(source.len <= std.math.maxInt(u32));

    if (held.extension.flags.implicit_cell) return false;
    if (held.extension.flags.redirected) return false;

    const query: NameQuery = .{
        .name = spelling_of(semantic, source, held),
        .source = source,
    };

    if (held.kind.imports()) {
        if (held.kind == .import_star) return false;
        if (held.kind == .future_import) return false;

        if (implicit_cell_of(semantic, &query, held.scope, version) != null) {
            marks[position] = none;

            return true;
        }

        const scope = redirect_of(semantic, &query, held.scope);
        if (scope == marks[position]) return false;

        marks[position] = scope;
        held.extension.flags.redirected = true;

        return true;
    }

    const non_store = switch (held.kind) {
        .class_definition,
        .except_variable,
        .function_definition,
        .match_capture,
        .type_alias,
        => true,
        else => false,
    };

    if (!non_store) return false;
    if (implicit_cell_of(semantic, &query, held.scope, version) == null) return false;

    held.from = none;
    held.kind = .annotation;

    return true;
}

fn stores_repeated(semantic: *Semantic, source: []const u8) bool {
    assert(source.len <= std.math.maxInt(u32));

    const marks = scopes_marked(semantic);
    var repeated = false;

    for (0..marks.len) |position| {
        const index: u32 = @intCast(position);
        const held = semantic.at(index);
        const name = spelling_of(semantic, source, &held);
        const newest = semantic.binding_newest(held.scope, &.{ .name = name, .source = source });

        if (newest.? == index) repeated = chain_repeats(semantic, index, marks) or repeated;
    }

    for (0..marks.len) |position| {
        if (semantic.at(@intCast(position)).extension.flags.implicit_cell) {
            marks[position] = none;
            repeated = true;
        }
    }

    return repeated;
}

fn chain_repeats(semantic: *Semantic, newest: u32, marks: []u32) bool {
    assert(marks.len == semantic.count());
    assert(newest < semantic.count());

    var current = newest;
    var kept: ?u32 = null;
    var store_count: u32 = 0;
    var stored: ?u32 = null;

    for (0..semantic.count()) |_| {
        const held = semantic.at(current);

        if (writes(&held)) {
            marks[current] = none;
            store_count += 1;
            stored = current;
        } else if (held.kind.binds()) {
            kept = current;
        } else {}

        if (held.name_previous == none) break;

        current = held.name_previous;
    }

    const first = stored orelse return false;

    if (kept) |index| {
        visible_since(semantic, .{ .binding = index, .stored = first });

        return true;
    }

    marks[first] = semantic.at(first).scope;

    return store_count > 1;
}

fn visible_since(semantic: *Semantic, pair: BindingPair) void {
    assert(pair.binding != pair.stored);
    assert(pair.binding < semantic.count());
    assert(pair.stored < semantic.count());

    const store = semantic.at(pair.stored);
    const held = &semantic.bindings.slice()[pair.binding];

    assert(store.scope == held.scope);

    if (held.scope != 0) return;

    held.extension.order = @min(held.extension.order, store.extension.order);
    held.from = @min(held.from, store.from);
}

fn writes(held: *const Binding) bool {
    assert(held.name.length > 0);

    if (!held.extension.flags.redirected) return false;
    if (!held.kind.binds()) return false;
    return held.kind.class_of() == .local;
}

fn stores_keep(semantic: *Semantic) void {
    const bindings = semantic.binding_slice();
    const captures = semantic.reference_next.slice();
    const marks = semantic.reference_first.const_slice();
    const references = semantic.references.slice();
    var index: u32 = 0;
    var kept: u32 = 0;

    assert(marks.len == bindings.len);
    if (captures.len > 0) assert(captures.len == references.len);

    for (0..references.len) |position| {
        const reference = references[position];

        if (reference.context == .store) {
            index = binding_stored(bindings, &reference, index) + 1;

            if (marks[index - 1] != none) continue;
        }

        if (captures.len > 0) captures[kept] = captures[position];

        references[kept] = reference;
        kept += 1;
    }

    if (captures.len > 0) semantic.reference_next.truncate(kept);

    semantic.references.truncate(kept);

    assert(semantic.reference_count() == kept);
}

fn binding_stored(bindings: []const Binding, reference: *const Reference, start: u32) u32 {
    assert(reference.context == .store);
    assert(start < bindings.len);

    for (bindings[start..], start..) |*held, index| {
        if (held.node != reference.node) continue;
        if (held.name.offset != reference.name.offset) continue;
        if (!held.kind.binds()) continue;

        assert(index >= start);

        return @intCast(index);
    }

    unreachable;
}

pub fn bindings_rebuild(semantic: *Semantic, source: []const u8) void {
    assert(source.len <= std.math.maxInt(u32));

    const marks = semantic.reference_first.slice();
    const bindings = semantic.bindings_take();

    semantic.extension.links.clear();

    assert(marks.len == bindings.len);

    for (0..bindings.len) |position| {
        const held = bindings[position];

        if (marks[position] == none) {
            marks[position] = if (held.name_previous == none) none else marks[held.name_previous];
        } else {
            marks[position] = binding_again(semantic, source, &held, marks[position]);
        }
    }

    for (semantic.facts.items.slice()) |*fact| {
        const binding = fact.binding.unwrap() orelse continue;

        fact.binding = .of(if (marks[binding] == none) null else marks[binding]);
    }

    for (semantic.reference_next.slice()) |*capture| {
        if (capture.* >= marks.len) continue;

        capture.* = marks[capture.*];

        assert(semantic.at(capture.*).kind == .comprehension_variable);
    }

    assert(semantic.count() <= marks.len);
}

fn binding_again(
    semantic: *Semantic,
    source: []const u8,
    held: *const Binding,
    scope: u32,
) u32 {
    assert(held.name.end() <= source.len);
    assert(held.reference_count == 0);
    assert(scope < semantic.scope_count());

    var extension = held.extension;

    extension.declared = null;
    extension.flags.deleted = false;
    extension.flags.shadowed = false;

    const index = semantic.declare(source, scope, &.{
        .dead_zone_end = held.dead_zone_end,
        .extension = extension,
        .from = held.from,
        .kind = held.kind,
        .name = held.name,
        .node = held.node,
    }) catch |err| switch (err) {
        error.Truncated => unreachable,
    };

    chain_note(semantic, index);

    return index;
}

pub fn start_of(
    semantic: *const Semantic,
    query: *const NameQuery,
    reference: *const Reference,
) u32 {
    assert(reference.scope < semantic.scope_count());
    assert(reference.name.end() <= query.source.len);
    assert(query.name.len > 0);

    if (reference.extension.flags.forward) {
        if (!bound_in_type_scope(semantic, query, reference.scope)) {
            if (forwarded(semantic, query)) return 0;
        }
    }

    const start = redirect_of(semantic, query, reference.scope);

    if (start == reference.scope) {
        const declaring = global_above(semantic, query, start) orelse return start;
        if (answers_in(semantic, query, declaring)) return declaring;
        return 0;
    }

    if (reference.extension.flags.deleted) return reference.scope;
    return start;
}

pub fn bound_in(
    semantic: *const Semantic,
    query: *const NameQuery,
    reference: *const Reference,
) ?u32 {
    assert(query.source.len <= std.math.maxInt(u32));
    assert(query.name.len > 0);

    const start = start_of(semantic, query, reference);
    var scope = start;

    var position: Position = .{
        .crossed_function = start != reference.scope,
        .redirected = start != reference.scope,
        .start = true,
    };

    assert(reference.scope < semantic.scope_count());
    assert(reference.namespace == .value);

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) break;

        const held = semantic.scope_at(scope);

        if (!Rules.skips(held.kind, position)) {
            const found = visible_in(semantic, query, reference, scope, position);
            if (found) |index| return index;
        }

        position.from_type = (position.start or position.from_type) and Rules.types(held.kind);
        position.start = false;
        position.crossed_function = position.crossed_function or Rules.crosses(held.kind);
        scope = held.parent;
    }

    return null;
}

pub fn visible_in(
    semantic: *const Semantic,
    query: *const NameQuery,
    reference: *const Reference,
    scope: u32,
    position: Position,
) ?u32 {
    assert(query.source.len <= std.math.maxInt(u32));
    assert(query.name.len > 0);
    assert(scope < semantic.scope_count());
    if (position.redirected) assert(position.crossed_function);

    const kind = semantic.scope_at(scope).kind;
    var index = answering_newest(semantic, query, scope);

    assert(reference.namespace == .value);

    for (0..semantic.count() + 1) |_| {
        const current = index orelse return null;
        const held = semantic.at(current);

        assert(Rules.binds_in(held.kind, reference.namespace));

        if (Rules.visible(&held, reference, kind, position)) return current;

        index = answering_older(semantic, &held);
    }

    return null;
}

pub fn builtin_named(name: []const u8, options: *const Rules.Options) bool {
    assert(name.len > 0);
    assert(options.builtins.len <= std.math.maxInt(u32));

    if (options.package_init) {
        if (std.mem.eql(u8, name, "__path__")) return true;
    }

    if (options.version.at_least(.py314)) {
        if (options.module_conditional_annotations) {
            if (std.mem.eql(u8, name, "__conditional_annotations__")) return true;

            if (options.future_annotations) {
                if (std.mem.eql(u8, name, "__annotations__")) return true;
            }
        }

        const annotates = options.module_annotations and !options.future_annotations;

        if (annotates) {
            if (std.mem.eql(u8, name, "__annotate__")) return true;
        }
    }

    for (options.builtins) |builtin| {
        if (std.mem.eql(u8, builtin, name)) return true;
    }

    return stdlib.is_builtin(name, options.version);
}

pub fn implicit_names(semantic: *Semantic, source: []const u8, options: *const Rules.Options) void {
    const captures = options.captures;
    const references = semantic.references.slice();
    const version = options.version;

    assert(source.len <= std.math.maxInt(u32));
    if (captures.len > 0) assert(captures.len == references.len);

    for (references, 0..) |*reference, position| {
        if (captures.len > 0) {
            if (captures[position] != none) continue;
        }

        const owner = switch (reference.context) {
            .load => implicit_owner(semantic, source, reference, version),
            .delete, .store => implicit_cell_of(
                semantic,
                &.{
                    .name = spelling_of(semantic, source, reference),
                    .source = source,
                },
                reference.scope,
                version,
            ),
        } orelse continue;

        assert(owner <= reference.scope);
        assert(semantic.scope_at(owner).kind == .class);

        resolution_replace(semantic, reference, .builtin);
        reference.dead_zone = false;
    }
}

pub fn mark_exports(semantic: *Semantic, source: []const u8) void {
    assert(source.len <= std.math.maxInt(u32));

    const exports = semantic.extension.exports.const_slice();
    const origins = semantic.extension.exports_origin.const_slice();

    assert(exports.len <= semantic.extension.exports.capacity());
    assert(origins.len == exports.len);

    for (exports, origins) |span, origin| {
        mark_export(semantic, source, span, .{
            .is_assigned = origin == .assignment,
            .is_explicit = true,
        });
    }

    for (semantic.extension.exports_removed.const_slice()) |span| {
        mark_export(semantic, source, span, .{ .is_assigned = true, .is_explicit = false });
    }

    for (semantic.facts.items.slice()) |*fact| {
        if (fact.kind != .export_named) continue;

        fact.binding = .of(export_binding_of(semantic, source, fact.local));
    }
}

fn mark_export(semantic: *Semantic, source: []const u8, span: Span, mark: ExportMark) void {
    assert(span.end() <= source.len);
    assert(mark.is_assigned or mark.is_explicit);

    if (span.length == 0) return;

    const text = span.text(source);
    if (!identifier.is_normalized(text)) return;

    var index = semantic.binding_newest(0, &.{ .name = text, .source = source }) orelse
        return;

    for (0..semantic.count()) |_| {
        const held = &semantic.bindings.slice()[index];
        const flags = &held.extension.flags;

        assert(held.scope == 0);

        const is_new = (mark.is_assigned and !flags.export_assigned) or
            (mark.is_explicit and !flags.export_explicit);

        if (!is_new) return;

        flags.export_assigned = flags.export_assigned or mark.is_assigned;
        flags.export_explicit = flags.export_explicit or mark.is_explicit;

        if (held.name_previous == none) return;

        index = held.name_previous;
    }
}

fn bound_in_type_scope(
    semantic: *const Semantic,
    query: *const NameQuery,
    start: u32,
) bool {
    assert(start < semantic.scope_count());
    assert(query.source.len <= std.math.maxInt(u32));
    assert(query.name.len > 0);

    var scope = start;

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return false;

        const held = semantic.scope_at(scope);

        if (Rules.types(held.kind)) {
            if (semantic.binding_newest(scope, &.{
                .name = query.name,
                .source = query.source,
            }) != null) {
                return true;
            }
        }

        scope = held.parent;
    }

    return false;
}

fn forwarded(semantic: *const Semantic, query: *const NameQuery) bool {
    assert(semantic.scope_count() > 0);
    assert(query.name.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));

    const newest = semantic.binding_newest(0, &.{
        .name = query.name,
        .source = query.source,
    }) orelse return false;

    const index = semantic.extension.links.get(newest).undeclared;
    if (index == none) return false;
    return semantic.at(index).kind.binds();
}

fn implicit_owner(
    semantic: *const Semantic,
    source: []const u8,
    reference: *const Reference,
    version: PythonVersion,
) ?u32 {
    assert(reference.scope < semantic.scope_count());
    assert(reference.name.end() <= source.len);

    const name = reference.name.text(source);
    const home = semantic.scope_at(reference.scope);

    if (home.kind == .class) {
        if (is_class_namespace(name, version)) return reference.scope;

        if (home.extension.binds_annotations) {
            if (identifier.equal(name, "__annotations__")) return reference.scope;
        }

        if (identifier.equal(name, "__type_params__")) {
            if (home.parent != none) {
                if (semantic.scope_at(home.parent).kind == .type) return reference.scope;
            }
        }
    }

    const cell = ClassCell.of(name) orelse return null;
    if (!cell.is_owned(version)) return null;

    const flags = reference.extension.flags;

    if (flags.forward) {
        if (Rules.start_scope(semantic, source, reference) != reference.scope) return null;
    }

    const query: NameQuery = .{ .name = name, .source = source };
    const is_lazy = version.at_least(.py314) and flags.annotation and !flags.forward;
    var held = reference.scope;
    var is_crossed = is_lazy;
    var is_visible = true;

    for (0..scope_depth_max + 1) |_| {
        const scope = semantic.scope_at(held);
        if (scope.kind == .module) return null;

        const is_class = scope.kind == .class;
        const is_owner = is_class and is_crossed;
        const is_searched = !is_class or is_visible;

        if (is_searched) {
            const is_shown = is_owner and !cell.is_masked(version);
            if (is_shown) return if (is_bound_to(semantic, reference, held)) null else held;

            if (declared_in(semantic, &query, held) == .global) return null;
            if (local_in(semantic, &query, held)) return null;
        }

        if (is_owner) return held;

        is_crossed = is_crossed or scope.extension.inlined_host == none;
        is_visible = is_visible and Rules.types(scope.kind);
        held = scope.parent;
    }

    unreachable;
}

fn is_bound_to(semantic: *const Semantic, reference: *const Reference, scope: u32) bool {
    assert(scope < semantic.scope_count());
    assert(scope <= reference.scope);

    return switch (reference.resolution) {
        .bound => |index| semantic.at(index).scope == scope,
        .builtin, .external, .maybe, .unresolved => false,
    };
}

pub fn is_class_cell(name: []const u8, version: PythonVersion) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    const cell = ClassCell.of(name) orelse return false;

    return cell.is_owned(version);
}

fn is_class_namespace(name: []const u8, version: PythonVersion) bool {
    assert(name.len > 0);

    if (identifier.is_ascii(name)) return stdlib.is_class_namespace(name, version);

    var buffer: [identifier.bytes_max]u8 = undefined;

    return stdlib.is_class_namespace(identifier.normalized(name, &buffer), version);
}

fn export_binding_of(semantic: *const Semantic, source: []const u8, local: Span) ?u32 {
    assert(local.length <= std.math.maxInt(u32) - local.offset);
    assert(local.end() <= source.len);

    if (local.length == 0) return null;

    const text = local.text(source);
    if (!identifier.is_normalized(text)) return null;

    const query: NameQuery = .{ .name = text, .source = source };
    const index = answering_newest(semantic, &query, 0) orelse return null;
    const held = semantic.at(index);

    assert(held.scope == 0);

    return if (held.kind.binds()) index else null;
}

pub fn exports_check_bindings(semantic: *Semantic, source: []const u8) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(semantic.scope_count() > 0);

    var index = semantic.binding_newest(0, &.{ .name = "__all__", .source = source });

    for (0..semantic.count() + 1) |_| {
        const current = index orelse return;
        const held = semantic.at(current);
        const irregular = held.extension.flags.redirected or held.extension.flags.unpacked;

        if (irregular) {
            semantic.extension.exports_exact = false;

            return;
        }

        switch (held.kind) {
            .annotation, .assignment, .augmented, .deletion, .global, .nonlocal => {},
            else => {
                semantic.extension.exports_exact = false;

                return;
            },
        }

        index = if (held.name_previous == none) null else held.name_previous;
    }
}

pub fn binding_visible_now(
    semantic: *const Semantic,
    start: u32,
    options: *const struct { name: []const u8, source: []const u8 },
) ?Binding {
    assert(options.name.len > 0);
    assert(start < semantic.scope_count());
    assert(options.source.len <= std.math.maxInt(u32));

    var scope = start;

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return null;

        const held_scope = semantic.scope_at(scope);
        const visible = scope == start or held_scope.kind != .class;

        if (visible) {
            const query: NameQuery = .{ .name = options.name, .source = options.source };

            if (answering_newest(semantic, &query, scope)) |index| return semantic.at(index);
        }

        scope = held_scope.parent;
    }

    return null;
}

pub fn all_mutated_in_scope(
    semantic: *const Semantic,
    source: []const u8,
    scope: u32,
    in_place: bool,
) bool {
    assert(scope > 0);
    assert(scope < semantic.scope_count());
    assert(source.len <= std.math.maxInt(u32));

    const query: NameQuery = .{ .name = "__all__", .source = source };
    const declared = declared_in(semantic, &query, scope);

    if (declared == .global) return true;
    if (declared == .nonlocal) return true;
    if (!in_place) return false;

    return semantic.binding_newest(scope, &.{ .name = "__all__", .source = source }) == null;
}

pub fn is_typing_module(name: []const u8) bool {
    assert(name.len > 0);

    if (identifier.equal(name, "typing")) return true;
    return identifier.equal(name, "typing_extensions");
}

pub fn exported_targets_touch(source: []const u8, statement_view: View, stop: u32) AllTouch {
    assert(source.len <= std.math.maxInt(u32));
    assert(stop <= statement_view.tree.count());

    var children = statement_view.children();
    var result: AllTouch = .none;

    for (0..statement_view.tree.count()) |_| {
        const child = children.next() orelse break;
        if (child.index() >= stop) break;

        const found = target_touches_all(source, child);
        if (found == .indirect) return .indirect;
        if (found == .direct) result = .direct;
    }

    return result;
}

fn target_touches_all(source: []const u8, root: View) AllTouch {
    assert(root.node < root.tree.count());
    assert(source.len <= std.math.maxInt(u32));

    var stack: [attribute_depth_max]struct { node: u32, indirect: bool } = undefined;
    var count: u32 = 1;

    stack[0] = .{ .indirect = false, .node = root.index() };

    for (0..root.tree.count()) |_| {
        if (count == 0) return .none;

        count -= 1;

        const item = stack[count];
        const view = root.at(item.node);

        switch (view.kind()) {
            .name_node => {
                if (identifier.equal(view.text(source), "__all__")) {
                    return if (item.indirect) .indirect else .direct;
                }
            },
            .parenthesized => {
                if (view.child_first()) |inner| {
                    if (count < stack.len) {
                        stack[count] = .{ .indirect = item.indirect, .node = inner.index() };
                        count += 1;
                    }
                }
            },
            .subscript => {
                if (view.child_first()) |base| {
                    if (count < stack.len) {
                        stack[count] = .{ .indirect = true, .node = base.index() };
                        count += 1;
                    }
                }
            },
            .list, .starred, .tuple => {
                var children = view.children();

                for (0..root.tree.count()) |_| {
                    const child = children.next() orelse break;
                    if (count >= stack.len) break;

                    stack[count] = .{ .indirect = true, .node = child.index() };
                    count += 1;
                }
            },
            else => {},
        }
    }

    return .none;
}

pub fn exported_conditional(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.count() > 0);

    var child = node;

    for (0..scope_depth_max + 1) |_| {
        const parent = tree.parent_of(child) orelse return false;
        if (tree.kind_at(parent) == .module) return false;
        if (!always_evaluated(tree, child)) return true;

        child = parent;
    }

    return true;
}

pub fn exports_escape(source: []const u8, name: View) bool {
    assert(name.kind() == .name_node);
    assert(identifier.equal(name.text(source), "__all__"));

    var child = name;

    for (0..scope_depth_max + 1) |_| {
        const parent = child.parent() orelse return false;
        const is_first = parent.child_first().?.index() == child.index();

        switch (parent.kind()) {
            .bool_op, .if_exp, .parenthesized => child = parent,
            .attribute => return !is_callee(parent),
            .call => return !is_first and !is_reader(source, parent.child_first().?),
            .ann_assign, .assign, .dict, .keyword, .list, .named_expr, .set, .tuple => return true,
            else => return false,
        }
    }

    return true;
}

fn is_callee(view: View) bool {
    assert(view.kind() == .attribute);
    assert(view.index() < view.tree.count());

    var child = view;

    for (0..scope_depth_max + 1) |_| {
        const parent = child.parent() orelse return false;
        const is_first = parent.child_first().?.index() == child.index();
        if (parent.kind() == .call) return is_first;
        if (parent.kind() != .parenthesized) return false;

        child = parent;
    }

    return false;
}

fn is_reader(source: []const u8, callee: View) bool {
    assert(callee.index() < callee.tree.count());
    assert(callee.span().end() <= source.len);

    if (callee.kind() != .name_node) return false;

    for (exports_readers) |reader| {
        if (identifier.equal(callee.text(source), reader)) return true;
    }

    return false;
}

fn always_evaluated(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    const parent = tree.parent_of(node) orelse return true;
    const first = tree.child_first_of(parent).?;

    assert(first <= node);

    return switch (tree.kind_at(parent)) {
        .ann_assign,
        .arg,
        .arguments,
        .assign,
        .attribute,
        .aug_assign,
        .bin_op,
        .call,
        .class_def,
        .comprehension,
        .decorator,
        .delete,
        .dict,
        .dict_comp,
        .expr,
        .formatted_value,
        .function_def,
        .generator_exp,
        .joined_str,
        .keyword,
        .list,
        .list_comp,
        .named_expr,
        .parenthesized,
        .set,
        .set_comp,
        .slice,
        .starred,
        .subscript,
        .tuple,
        .unary_op,
        .with_item,
        => true,
        .assert, .bool_op, .@"if", .match, .with => node == first,
        .compare => node == first or node == tree.sibling_next_of(first),
        .@"for", .if_exp => node == tree.sibling_next_of(first),
        else => false,
    };
}

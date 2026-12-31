const std = @import("std");
const assert = std.debug.assert;
const Collected = rust_lower.Collected;
const Head = rust_path.Head;
const Inference = @import("rust_infer.zig").Inference;
const Key = rust_member.Key;
const Letters = rust_lower.Letters;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_path = @import("rust_path.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const rust_walk = @import("rust_walk.zig");

pub const Mode = enum(u8) {
    exclusive,
    moved,
    shared,

    fn through(mode: Mode, is_exclusive: bool) Mode {
        assert(@backingInt(mode) <= @backingInt(Mode.shared));

        if (mode == .shared) return .shared;
        return if (is_exclusive) .exclusive else .shared;
    }
};

const Patterns = struct {
    count: u32 = 0,
    list: [numbered_max]u32 = undefined,
    rest: ?u32 = null,

    fn slice(patterns: *const Patterns) []const u32 {
        assert(patterns.count <= numbered_max);
        assert(patterns.list.len == numbered_max);

        return patterns.list[0..patterns.count];
    }
};

const Peeled = struct {
    held: Type,
    mode: Mode,
};

pub const Position = struct {
    held: Type,
    mode: Mode = .moved,
    node: u32,
};

const Queue = struct {
    count: u32 = 0,
    list: [positions_max]Position = undefined,

    fn pop(queue: *Queue) ?Position {
        assert(queue.count <= positions_max);
        assert(queue.list.len == positions_max);

        if (queue.count == 0) return null;

        queue.count -= 1;

        return queue.list[queue.count];
    }

    fn push(queue: *Queue, position: Position) void {
        assert(position.node > 0);
        assert(queue.count <= positions_max);

        if (queue.count == positions_max) return;

        queue.list[queue.count] = position;
        queue.count += 1;
    }
};

const numbered_max: u32 = 256;
const positions_max: u32 = 256;
const steps_max: u32 = 1 << 16;

pub fn field_type_of(
    inference: *Inference,
    name: []const u8,
    options: struct { holder: u32, scope: u32 },
) ?Type {
    assert(options.scope < inference.storage.scopes.count());
    assert(options.holder > 0);
    assert(name.len > 0);

    if (!std.ascii.isDigit(name[0])) return named_type_of(inference, name, .{
        .holder = options.holder,
        .scope = options.scope,
    });

    const wanted = digit_value(name) orelse return null;

    return numbered_type_of(inference, .{
        .holder = options.holder,
        .scope = options.scope,
        .wanted = wanted,
    });
}

pub fn is_taken(inference: *Inference, position: *const Position) bool {
    assert(position.node > inference.root);
    assert(position.node < inference.tree.count());

    var queue: Queue = .{};

    queue.push(position.*);

    for (0..steps_max) |_| {
        const held = queue.pop() orelse return true;
        if (taken_step(inference, &queue, &held)) continue;

        const is_first = held.node == position.node and queue.count == 0;
        if (is_first) return false;

        inference.obligation_push(.{
            .from = held.held,
            .kind = .pattern,
            .mode = held.mode,
            .node = held.node,
        });
    }

    return true;
}

pub fn member_type_of(inference: *Inference, base: Type, name: []const u8) ?Type {
    assert(inference.holds(base));
    assert(name.len > 0);

    const types = inference.types();
    const term = types.at(base);

    assert(term.link == .unknown);

    switch (term.kind) {
        .library => {
            const family = rust_library.families[term.datum];

            for (&rust_library.fields) |*field| {
                if (!std.mem.eql(u8, field.family, family.name)) continue;
                if (!std.mem.eql(u8, field.name, name)) continue;

                var letters: Letters = .of(inference, base, family.parameters);
                return rust_lower.instance_of(inference, field.spelled, &letters);
            }

            return null;
        },
        .nominal => return field_type_of(inference, name, .{
            .holder = term.datum,
            .scope = scope_of(inference, base),
        }),
        .tuple => {
            const held = digit_value(name) orelse return null;
            return if (held < term.count) types.part_at(base, held) else null;
        },
        else => return null,
    }
}

pub fn scope_of(inference: *Inference, nominal: Type) u32 {
    const types = inference.types();

    assert(types.at(nominal).kind == .nominal);
    assert(types.at(nominal).datum > 0);

    return rust_lower.scope_open(inference, &.{
        .arguments = types.parts_of(nominal),
        .itself = nominal,
        .node = types.at(nominal).datum,
    });
}

fn digit_value(text: []const u8) ?u32 {
    assert(text.len > 0);
    assert(numbered_max > 0);

    return std.fmt.parseInt(u32, text, 10) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => null,
    };
}

fn element_of(inference: *Inference, base: Type) ?Type {
    const types = inference.types();

    assert(types.at(base).link == .unknown);
    assert(!types.at(base).kind.is_unsolved());

    return switch (types.at(base).kind) {
        .array, .slice => types.part_at(base, 0),
        else => null,
    };
}

fn field_at(fields: RustView, wanted: u32) ?RustView {
    assert(fields.kind() == .fields_unnamed);

    if (wanted >= numbered_max) return null;

    var held = fields.children_of(.field);

    for (0..wanted) |_| {
        _ = held.next() orelse return null;
    }

    const field = held.next() orelse return null;

    assert(field.kind() == .field);

    return field;
}

fn field_name_of(field: RustView) ?RustView {
    assert(field.kind() == .field_pat);
    assert(field.index() > 0);

    if (rust_name.name_of(field, .ident)) |name| return name;
    if (rust_name.name_of(field, .index)) |name| return name;

    const held = field.child_first_of(.pat_ident) orelse return null;

    return rust_name.name_of(held, .ident);
}

fn identifier_taken(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const view = inference.view_at(position.node);

    assert(view.kind() == .pat_ident);
    assert(position.node > inference.root);

    const name = rust_name.name_of(view, .ident) orelse return true;
    const kinds = view.raw[view.token_start()..name.token_start()];
    var is_referenced = false;
    var is_exclusive = false;

    for (kinds) |kind| {
        if (kind == .ref_keyword) is_referenced = true;
        if (kind == .mut_keyword) is_exclusive = true;
    }

    const types = inference.types();
    const is_shared = position.mode == .shared or (is_referenced and !is_exclusive);
    const is_borrowed = is_referenced or position.mode != .moved;
    const term: rust_type.Term = .{ .datum = if (is_shared) 0 else 1, .kind = .reference };

    inference.assign(
        position.node,
        if (is_borrowed) types.single(&term, position.held) else position.held,
    );

    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (!rust_walk.is_pattern(child.kind())) continue;

        queue.push(.{ .held = position.held, .mode = position.mode, .node = child.index() });
    }

    return true;
}

fn library_taken(
    inference: *Inference,
    queue: *Queue,
    position: *const Position,
    constructor: *const rust_library.Constructor,
) bool {
    const types = inference.types();
    const peeled = peeled_of(inference, position) orelse return false;

    assert(constructor.signature.len > 0);
    assert(position.node > inference.root);

    var letters: Letters = .{};
    const callable = rust_lower.signature_instance(inference, constructor.signature, &letters);
    if (callable == .unknown) return true;

    const count = types.at(callable).count;
    const built = types.part_at(callable, count - 1);
    const family = constructor.family;
    const is_alias = types.at(peeled.held).kind == .foreign and std.mem.eql(u8, family, "Result");
    const held = if (is_alias)
        rust_lower.family_make(inference, family, types.parts_of(peeled.held))
    else
        peeled.held;

    if (!rust_unify.unify(inference, .{ .from = built, .to = held })) return true;

    var children = inference.view_at(position.node).children();
    var index: u32 = 0;

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (!rust_walk.is_pattern(child.kind())) continue;
        if (child.kind() == .pat_rest) break;
        if (index + 1 >= count) break;

        queue.push(.{
            .held = types.part_at(callable, index),
            .mode = peeled.mode,
            .node = child.index(),
        });

        index += 1;
    }

    return true;
}

fn named_type_of(
    inference: *Inference,
    name: []const u8,
    options: struct { holder: u32, scope: u32 },
) ?Type {
    assert(options.scope < inference.storage.scopes.count());
    assert(options.holder > 0);
    assert(name.len > 0);

    const hash = rust_name.hash_of(rust_name.bare_of(name), false);

    for (rust_member.members_of(inference, hash, Key.field.with(options.holder))) |member| {
        const field = inference.view_at(member.node);
        if (field.kind() != .field) continue;

        const spelled = rust_lower.type_child_of(field) orelse return null;
        return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = options.scope });
    }

    return null;
}

fn numbered_type_of(
    inference: *Inference,
    options: struct { holder: u32, scope: u32, wanted: u32 },
) ?Type {
    assert(options.holder > 0);
    assert(options.scope < inference.storage.scopes.count());

    const view = inference.view_at(options.holder);
    const unnamed = view.child_first_of(.fields_unnamed) orelse return null;
    const field = field_at(unnamed, options.wanted) orelse return null;
    const spelled = rust_lower.type_child_of(field) orelse return null;

    return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = options.scope });
}

fn open_taken(inference: *Inference, position: *const Position, built: Type) bool {
    assert(position.node > inference.root);
    assert(@backingInt(built) < inference.types().terms.count());

    if (inference.phase != .forced) return false;

    _ = rust_unify.unify(inference, .{ .from = position.held, .to = built });

    return true;
}

fn patterns_of(view: RustView) Patterns {
    assert(view.index() > 0);
    assert(view.index() < view.tree.count());

    var patterns: Patterns = .{};
    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (!rust_walk.is_pattern(child.kind())) continue;

        if (child.kind() == .pat_rest) {
            patterns.rest = patterns.count;
            continue;
        }

        if (patterns.count == numbered_max) break;

        patterns.list[patterns.count] = child.index();
        patterns.count += 1;
    }

    return patterns;
}

fn peeled_of(inference: *const Inference, position: *const Position) ?Peeled {
    const types = inference.types();

    assert(position.node > 0);
    assert(@backingInt(position.held) < types.terms.count());

    var held = types.resolve(position.held);
    var mode = position.mode;

    for (0..rust_type.references_max) |_| {
        const term = types.at(held);
        if (term.kind.is_unsolved()) return null;
        if (term.kind != .reference) return .{ .held = held, .mode = mode };

        mode = mode.through(term.datum == 1);
        held = types.resolve(types.part_at(held, 0));
    }

    return null;
}

fn reference_taken(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const types = inference.types();
    const view = inference.view_at(position.node);

    assert(view.kind() == .pat_reference);
    assert(position.node > inference.root);

    const inner = rust_walk.pattern_child_of(view) orelse return true;
    const held = types.resolve(position.held);
    const kind = types.at(held).kind;
    if (kind == .projection) return false;

    if (kind == .variable) {
        const fresh = inference.fresh();
        const is_exclusive = rust_lower.is_exclusive_before(view, inner.token_start());
        const term: rust_type.Term = .{ .datum = @intFromBool(is_exclusive), .kind = .reference };

        types.link(.{ .from = held, .to = types.single(&term, fresh) });
        queue.push(.{ .held = fresh, .node = inner.index() });

        return true;
    }

    const target = if (kind == .reference) types.part_at(held, 0) else held;

    queue.push(.{ .held = target, .node = inner.index() });

    return true;
}

fn slice_taken(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const types = inference.types();
    const view = inference.view_at(position.node);
    const peeled = peeled_of(inference, position) orelse return false;

    assert(view.kind() == .pat_slice);
    assert(position.node > inference.root);

    const element = element_of(inference, peeled.held) orelse return true;
    var children = view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return true;
        if (!rust_walk.is_pattern(child.kind())) continue;
        if (child.kind() == .pat_rest) continue;

        const is_rest = child.child_first_of(.pat_rest) != null and child.kind() == .pat_ident;
        const held = if (is_rest) types.single(&.{ .kind = .slice }, element) else element;

        queue.push(.{ .held = held, .mode = peeled.mode, .node = child.index() });
    }

    return true;
}

fn struct_taken(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const view = inference.view_at(position.node);

    assert(view.kind() == .pat_struct);
    assert(position.node > inference.root);

    const path = view.child_first_of(.path) orelse return true;

    const head = switch (rust_path.head_of(inference, path, .type)) {
        .declared => |held| held,
        .constructor, .unknown => return true,
    };

    const built = rust_path.built_of(inference, &head);
    if (built == .unknown) return true;

    const peeled = peeled_of(inference, position) orelse {
        return open_taken(inference, position, built);
    };

    if (!rust_unify.unify(inference, .{ .from = built, .to = peeled.held })) return true;

    const scope = scope_of(inference, built);
    var fields = view.children_of(.field_pat);

    for (0..child_count_max) |_| {
        const field = fields.next() orelse return true;
        const inner = rust_walk.pattern_child_of(field) orelse field;
        const name = field_name_of(field) orelse continue;
        const text = name.text(inference.front.source);
        const held = field_type_of(inference, text, .{ .holder = head.holder, .scope = scope });

        queue.push(.{
            .held = held orelse .unknown,
            .mode = peeled.mode,
            .node = inner.index(),
        });
    }

    return true;
}

fn taken_step(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const view = inference.view_at(position.node);

    assert(position.node > inference.root);
    assert(queue.count <= positions_max);

    switch (view.kind()) {
        .pat_ident => return identifier_taken(inference, queue, position),
        .pat_or, .pat_paren => {
            var children = view.children();

            for (0..child_count_max) |_| {
                const child = children.next() orelse return true;
                if (!rust_walk.is_pattern(child.kind())) continue;

                queue.push(.{
                    .held = position.held,
                    .mode = position.mode,
                    .node = child.index(),
                });
            }

            return true;
        },
        .pat_reference => return reference_taken(inference, queue, position),
        .pat_slice => return slice_taken(inference, queue, position),
        .pat_struct => return struct_taken(inference, queue, position),
        .pat_tuple => return tuple_taken(inference, queue, position),
        .pat_tuple_struct => return variant_taken(inference, queue, position),
        .pat_type => {
            const inner = rust_walk.pattern_child_of(view) orelse return true;
            const spelled = rust_lower.type_child_of(view) orelse return true;
            const held = rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 });

            _ = rust_unify.unify(inference, .{ .from = held, .to = position.held });

            queue.push(.{ .held = held, .mode = position.mode, .node = inner.index() });

            return true;
        },
        else => return true,
    }
}

fn tuple_taken(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const types = inference.types();
    const view = inference.view_at(position.node);

    assert(view.kind() == .pat_tuple);
    assert(position.node > inference.root);

    const patterns = patterns_of(view);

    const peeled = peeled_of(inference, position) orelse {
        if (patterns.rest != null) return open_taken(inference, position, .unknown);

        var parts: Collected = .{};

        for (0..patterns.count) |_| parts.push(inference.fresh());

        const held = types.make(&.{ .kind = .tuple }, parts.slice());
        if (held == .unknown) return true;
        if (!open_taken(inference, position, held)) return false;

        queue.push(.{ .held = held, .mode = position.mode, .node = position.node });

        return true;
    };

    if (types.at(peeled.held).kind != .tuple) return true;

    const count = types.at(peeled.held).count;

    for (patterns.slice(), 0..) |pattern, index| {
        const ordinal: u32 = @intCast(index);
        const is_after = if (patterns.rest) |rest| ordinal >= rest else false;
        const place = if (is_after) count - @min(count, patterns.count - ordinal) else ordinal;
        const held = if (place < count) types.part_at(peeled.held, place) else .unknown;

        queue.push(.{ .held = held, .mode = peeled.mode, .node = pattern });
    }

    return true;
}

fn variant_taken(inference: *Inference, queue: *Queue, position: *const Position) bool {
    const view = inference.view_at(position.node);

    assert(view.kind() == .pat_tuple_struct);
    assert(position.node > inference.root);

    const path = view.child_first_of(.path) orelse return true;

    const head = switch (rust_path.head_of(inference, path, .value)) {
        .constructor => |constructor| {
            return library_taken(inference, queue, position, constructor);
        },
        .declared => |held| held,
        .unknown => return true,
    };

    const built = rust_path.built_of(inference, &head);
    if (built == .unknown) return true;

    const peeled = peeled_of(inference, position) orelse {
        if (!open_taken(inference, position, built)) return false;

        queue.push(.{ .held = built, .mode = position.mode, .node = position.node });

        return true;
    };

    if (!rust_unify.unify(inference, .{ .from = built, .to = peeled.held })) return true;

    const scope = scope_of(inference, built);
    const patterns = patterns_of(view);
    const holder = inference.view_at(head.holder);
    const fields = holder.child_first_of(.fields_unnamed) orelse return true;
    const count = fields.children_of(.field).count();

    for (patterns.slice(), 0..) |pattern, index| {
        const ordinal: u32 = @intCast(index);
        const is_after = if (patterns.rest) |rest| ordinal >= rest else false;
        const place = if (is_after) count - @min(count, patterns.count - ordinal) else ordinal;

        const held = numbered_type_of(inference, .{
            .holder = head.holder,
            .scope = scope,
            .wanted = place,
        }) orelse .unknown;

        queue.push(.{ .held = held, .mode = peeled.mode, .node = pattern });
    }

    return true;
}

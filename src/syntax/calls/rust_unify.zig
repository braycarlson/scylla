const std = @import("std");
const assert = std.debug.assert;
const Inference = @import("rust_infer.zig").Inference;
const Letters = rust_lower.Letters;
const Pair = rust_type.Pair;
const Predicates = @import("rust_predicate.zig").Predicates;
const Primitive = rust_name.Primitive;
const Projection = rust_lower.Projection;
const Steps = @import("rust_probe.zig").Steps;
const Term = rust_type.Term;
const Type = rust_type.Type;
const rust_bound = @import("rust_bound.zig");
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_select = @import("rust_select.zig");
const rust_type = @import("rust_type.zig");

pub const Form = enum {
    exclusive,
    shared,
    value,
};

const Pairs = struct {
    count: u32 = 0,
    is_full: bool = false,
    list: [pairs_max]Pair = undefined,

    fn pop(pairs: *Pairs) ?Pair {
        assert(pairs.count <= pairs_max);
        assert(pairs.list.len == pairs_max);

        if (pairs.count == 0) return null;

        pairs.count -= 1;

        return pairs.list[pairs.count];
    }

    fn push(pairs: *Pairs, pair: Pair) void {
        assert(pairs.count <= pairs_max);
        assert(pairs.list.len == pairs_max);

        if (pairs.count == pairs_max) {
            pairs.is_full = true;
            return;
        }

        pairs.list[pairs.count] = pair;
        pairs.count += 1;
    }
};

const pairs_max: u32 = 128;
const settle_passes_max: u32 = 16;
const steps_max: u32 = 4096;

const owned_names = [_][2][]const u8{
    .{ "CStr", "CString" },
    .{ "OsStr", "OsString" },
    .{ "Path", "PathBuf" },
};

pub fn coerces(inference: *Inference, pair: Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const from = types.resolve(pair.from);
    const to = types.resolve(pair.to);

    if (from == to) return true;

    const one = types.at(from);
    const other = types.at(to);
    const is_unknown = one.kind == .unknown or other.kind == .unknown;
    const is_awaited = other.kind == .future and one.kind != .future;
    const is_accepted = one.kind == .never or other.kind == .bounded or is_awaited;
    if (is_unknown) return true;
    if (is_accepted) return true;
    if (one.kind.is_open()) return unify(inference, .{ .from = from, .to = to });

    const takes_any = is_iterator(other) and !is_iterator(one);

    if (takes_any) {
        const item = each_of(inference, from) orelse return true;
        _ = unify(inference, .{ .from = item, .to = types.part_at(to, 0) });
        return item != .unknown;
    }

    const mark = inference.mark();
    if (unify(inference, .{ .from = from, .to = to })) return true;

    inference.rewind(&mark);

    return is_reborrowed(inference, .{ .from = from, .to = to }) or
        is_unsized(inference, .{ .from = from, .to = to });
}

pub fn coerces_in_parts(inference: *Inference, pair: Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    var pairs: Pairs = .{};

    pairs.push(pair);

    for (0..steps_max) |_| {
        const held = pairs.pop() orelse return true;
        const mark = inference.mark();
        if (coerces(inference, held)) continue;

        inference.rewind(&mark);

        const from = types.resolve(held.from);
        const to = types.resolve(held.to);
        const one = types.at(from);
        const other = types.at(to);
        const is_alike = one.kind == other.kind and one.datum == other.datum;
        const is_divided = is_alike and one.count > 0 and one.count == other.count;
        if (!is_divided) return false;

        for (types.parts_of(from), types.parts_of(to)) |first, second| {
            pairs.push(.{ .from = first, .to = second });
        }
    }

    return true;
}

pub fn each_in_family(inference: *Inference, base: Type, form: Form) Type {
    assert(inference.holds(base));
    assert(base != .unknown);

    const family = family_of(inference, base) orelse return .unknown;

    const text = switch (form) {
        .exclusive => family.exclusive,
        .shared => family.shared,
        .value => family.value,
    };

    if (text.len == 0) return .unknown;

    var letters: Letters = .of(inference, base, family.parameters);

    return rust_lower.instance_of(inference, text, &letters);
}

pub fn family_of(inference: *const Inference, held: Type) ?*const rust_library.Family {
    assert(inference.holds(held));
    assert(rust_library.families.len > 0);

    const term = inference.storage.types.at(held);

    assert(term.link == .unknown);

    const name = switch (term.kind) {
        .array => "array",
        .float => "float",
        .integer => "integer",
        .library => return &rust_library.families[term.datum],
        .pointer => if (term.datum == 1) "pointer_mut" else "pointer",
        .primitive => @as(Primitive, @fromBackingInt(@intCast(term.datum))).family(),
        .slice => "slice",
        else => return null,
    };

    return &rust_library.families[rust_lower.family_index(name) orelse return null];
}

pub fn is_iterated(inference: *Inference, base: Type, is_exclusive: bool) bool {
    assert(@backingInt(base) < inference.types().terms.count());

    const held = inference.types().resolve(base);
    const kind = inference.types().at(held).kind;
    if (kind.is_open()) return false;
    if (kind == .unknown) return false;
    if (is_exclusive) return each_in_family(inference, held, .exclusive) != .unknown;
    return each_in_family(inference, held, .shared) != .unknown;
}

pub fn is_iterator(term: Term) bool {
    assert(@backingInt(term.kind) <= @backingInt(rust_type.Kind.variable));
    assert(rust_library.families.len > 0);

    if (term.kind != .library) return false;
    return std.mem.eql(u8, rust_library.families[term.datum].name, "Iter");
}

pub fn settle(inference: *Inference, start: u32) bool {
    const queue = &inference.storage.projections;

    assert(start <= queue.count());
    assert(queue.count() <= queue.capacity());

    const depth = inference.depth;
    var is_any = false;

    for (0..settle_passes_max) |_| {
        var is_moved = false;
        var kept = start;
        var index = start;

        for (0..queue.capacity()) |_| {
            if (index == queue.count()) break;

            const pending = queue.get(index);

            index += 1;
            inference.depth = pending.depth + 1;

            if (is_settled(inference, pending.held)) {
                is_moved = true;
                continue;
            }

            queue.slice()[kept] = pending;
            kept += 1;
        }

        inference.depth = depth;
        queue.truncate(kept);

        if (!is_moved) break;

        is_any = true;
    }

    return is_any;
}

pub fn target_of(inference: *Inference, base: Type) Type {
    assert(inference.holds(base));

    const types = inference.types();
    const held = types.resolve(base);

    switch (types.at(held).kind) {
        .pointer, .reference => return types.part_at(held, 0),
        .library => {
            const family = family_of(inference, held) orelse return .unknown;
            if (family.target.len == 0) return .unknown;

            var letters: Letters = .of(inference, held, family.parameters);

            return rust_lower.instance_of(inference, family.target, &letters);
        },
        .associated, .bounded, .parameter => {
            const trait = rust_member.library_trait("Deref");
            const predicates: Predicates = .of(inference, held);
            if (!predicates.holds(trait)) return .unknown;

            return rust_bound.bound_assigned(inference, held, &.{
                .name = "Target",
                .trait = trait,
            });
        },
        .foreign, .nominal => {
            const trait = rust_member.library_trait("Deref");
            const block = rust_select.implemented_of(inference, trait, held) orelse return .unknown;
            return rust_bound.assigned_type_of(inference, &block, "Target") orelse .unknown;
        },
        else => return .unknown,
    }
}

pub fn unify(inference: *Inference, pair: Pair) bool {
    const types = inference.types();

    assert(@backingInt(pair.from) < types.terms.count());
    assert(@backingInt(pair.to) < types.terms.count());

    var pairs: Pairs = .{};

    pairs.push(pair);

    for (0..steps_max) |_| {
        const next = pairs.pop() orelse return !pairs.is_full;
        const from = types.resolve(next.from);
        const to = types.resolve(next.to);
        if (from == to) continue;

        const one = types.at(from);
        const other = types.at(to);
        const is_unknown = one.kind == .unknown or other.kind == .unknown;
        const is_open = one.kind.is_open() or other.kind.is_open();

        if (is_unknown) {
            if (one.kind != .variable) types.is_vague = true;
            continue;
        }

        if (is_open) {
            if (!is_joined(inference, .{ .from = from, .to = to })) return false;
            continue;
        }

        if (one.kind != other.kind) return false;
        if (one.datum != other.datum) return false;

        const many = types.parts_of(from);
        const others = types.parts_of(to);
        const differs = many.len != others.len;
        const is_fixed = one.kind == .callable or one.kind == .tuple;
        const is_refused = differs and is_fixed;
        const is_untold = differs and one.kind == .foreign;

        if (is_refused) return false;
        if (is_untold) types.is_vague = true;

        for (0..@min(many.len, others.len)) |index| {
            pairs.push(.{ .from = many[index], .to = others[index] });
        }
    }

    return false;
}

fn collected_settled(inference: *Inference, held: Type) bool {
    const types = inference.types();

    assert(types.at(held).kind == .projection);
    assert(types.at(held).datum == @backingInt(Projection.collect));

    const made = types.resolve(held);
    if (types.at(made).kind.is_open()) return false;

    const item = types.part_at(held, 0);

    const family = family_of(inference, made) orelse {
        const each = each_of(inference, made) orelse return false;
        _ = unify(inference, .{ .from = item, .to = each });
        return true;
    };

    const target = types.resolve(target_of(inference, made));

    if (types.at(target).kind == .slice) {
        _ = unify(inference, .{ .from = item, .to = types.part_at(target, 0) });
        return true;
    }

    const is_wrapped = std.mem.eql(u8, family.name, "Option") or
        std.mem.eql(u8, family.name, "Result");

    if (!is_wrapped) {
        const each = each_of(inference, made) orelse return false;
        _ = unify(inference, .{ .from = item, .to = each });
        return true;
    }

    const inner = inference.fresh();

    const wrapped = rust_lower.family_make(inference, family.name, &.{
        inner,
        types.part_at(made, 1),
    });

    const collected = inference.project(.collect, 0, &.{inner});

    _ = unify(inference, .{ .from = item, .to = wrapped });
    _ = unify(inference, .{ .from = collected, .to = types.part_at(made, 0) });

    return true;
}

fn each_in(inference: *Inference, base: Type, form: Form) Type {
    const types = inference.types();

    assert(types.at(base).link == .unknown);
    assert(!types.at(base).kind.is_open());

    if (family_of(inference, base) != null) return each_in_family(inference, base, form);
    if (form != .value) return .unknown;

    switch (types.at(base).kind) {
        .associated, .bounded, .parameter => return types.single(
            &.{ .datum = rust_name.hash_of("Item", false), .kind = .associated },
            base,
        ),
        .foreign, .nominal => {},
        else => return .unknown,
    }

    for ([_][]const u8{ "Iterator", "IntoIterator" }) |name| {
        const trait = rust_member.library_trait(name);
        const block = rust_select.implemented_of(inference, trait, base) orelse continue;
        return rust_bound.assigned_type_of(inference, &block, "Item") orelse .unknown;
    }

    return .unknown;
}

fn each_of(inference: *Inference, base: Type) ?Type {
    const types = inference.types();

    assert(@backingInt(base) < types.terms.count());

    var current = types.resolve(base);

    for (0..rust_type.references_max) |_| {
        const term = types.at(current);
        if (term.kind.is_open()) return null;
        if (term.kind != .reference) return each_in(inference, current, .value);

        const inner = types.resolve(types.part_at(current, 0));
        if (types.at(inner).kind.is_open()) return null;

        const form: Form = if (term.datum == 1) .exclusive else .shared;
        const item = each_in(inference, inner, form);
        if (item != .unknown) return item;

        const trait = rust_member.library_trait("IntoIterator");

        if (rust_select.implemented_of(inference, trait, current)) |held| {
            return rust_bound.assigned_type_of(inference, &held, "Item") orelse .unknown;
        }

        if (form == .shared) return .unknown;

        current = inner;
    }

    return .unknown;
}

fn is_joined(inference: *Inference, pair: Pair) bool {
    assert(pair.from != pair.to);

    const types = inference.types();
    const one = types.at(pair.from);
    const other = types.at(pair.to);

    assert(one.kind.is_open() or other.kind.is_open());

    const is_numeric = is_number(one.kind) and is_number(other.kind);

    if (is_numeric) {
        if (one.kind != other.kind) return false;

        types.link(pair);

        return true;
    }

    const is_one_number = is_number(one.kind) and !other.kind.is_open();
    const is_other_number = is_number(other.kind) and !one.kind.is_open();

    if (is_one_number) return takes_number(inference, pair);

    if (is_other_number) {
        return takes_number(inference, .{ .from = pair.to, .to = pair.from });
    }

    const is_first = one.kind == .variable or !other.kind.is_open() or other.kind != .variable;
    const from_one = one.kind.is_open() and !is_number(one.kind) and is_first;
    if (from_one) types.link(pair) else types.link(.{ .from = pair.to, .to = pair.from });

    return true;
}

fn is_number(kind: rust_type.Kind) bool {
    assert(@backingInt(kind) <= @backingInt(rust_type.Kind.variable));

    return kind == .float or kind == .integer;
}

fn is_object(term: Term) bool {
    assert(term.link == .unknown);
    assert(@backingInt(term.kind) <= @backingInt(rust_type.Kind.variable));

    return switch (term.kind) {
        .bounded, .future => true,
        .library => is_iterator(term),
        else => false,
    };
}

fn is_reborrowed(inference: *Inference, pair: Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const one = types.at(pair.from);
    const other = types.at(pair.to);

    assert(one.link == .unknown);
    assert(other.link == .unknown);

    if (one.kind != .reference) return false;

    const is_target = other.kind == .pointer or other.kind == .reference;
    if (!is_target) return false;

    const is_widened = other.kind == .reference and other.datum > one.datum;
    if (is_widened) return false;

    const target = types.resolve(types.part_at(pair.to, 0));
    if (is_object(types.at(target))) return true;

    const steps: Steps = .of(inference, types.part_at(pair.from, 0));

    for (steps.slice()) |step| {
        const mark = inference.mark();
        if (unify(inference, .{ .from = step, .to = target })) return true;

        inference.rewind(&mark);
    }

    return steps.is_open;
}

fn is_settled(inference: *Inference, held: Type) bool {
    assert(@backingInt(held) > 0);

    const types = inference.types();
    const term = types.at(held);

    assert(term.kind == .projection);

    const projection: Projection = @fromBackingInt(@intCast(term.datum));
    if (projection == .collect) return collected_settled(inference, held);

    const base = types.resolve(types.part_at(held, if (projection == .slot) 1 else 0));
    if (types.at(base).kind.is_open()) return false;
    if (inference.work == 0) return false;

    inference.work -= 1;

    const result: Type = switch (projection) {
        .collect => unreachable,
        .each => each_of(inference, base) orelse return false,
        .named => rust_bound.associated_of(inference, held) orelse return false,
        .owned => owned_of(inference, base),
        .slot => slot_of(inference, &.{
            .base = base,
            .index = types.part_at(held, 0),
        }) orelse return false,
        .target => target_of(inference, base),
    };

    const found = types.resolve(result);
    const known = types.resolve(held);

    if (known == held) {
        if (found == held) return true;
        types.link(.{ .from = held, .to = found });

        return true;
    }

    _ = unify(inference, .{ .from = known, .to = found });

    return true;
}

fn is_unsized(inference: *const Inference, pair: Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const one = types.at(pair.from);
    const other = types.at(pair.to);

    assert(one.link == .unknown);
    assert(other.link == .unknown);

    const is_same = one.kind == .library and other.kind == .library and one.datum == other.datum;
    if (!is_same) return false;

    const target = types.at(types.resolve(types.part_at(pair.to, 0)));

    return is_object(target) or target.kind == .callable or target.kind == .slice;
}

fn owned_of(inference: *Inference, base: Type) Type {
    assert(inference.holds(base));

    const types = inference.types();
    const term = types.at(base);
    const trait = rust_member.library_trait("ToOwned");

    assert(term.link == .unknown);
    assert(!term.kind.is_open());

    switch (term.kind) {
        .associated, .bounded, .parameter => {
            const predicates: Predicates = .of(inference, base);
            if (!predicates.holds(trait)) return base;

            return rust_bound.bound_assigned(inference, base, &.{
                .name = "Owned",
                .trait = trait,
            });
        },
        .library => for (owned_names) |names| {
            if (!std.mem.eql(u8, rust_library.families[term.datum].name, names[0])) continue;
            return rust_lower.family_make(inference, names[1], &.{});
        },
        .nominal => {
            const block = rust_select.implemented_of(inference, trait, base) orelse return base;
            return rust_bound.assigned_type_of(inference, &block, "Owned") orelse .unknown;
        },
        .primitive => if (term.datum == @backingInt(Primitive.str)) {
            return rust_lower.family_make(inference, "String", &.{});
        },
        .slice => return rust_lower.family_make(inference, "Vec", &.{types.part_at(base, 0)}),
        else => {},
    }

    return base;
}

fn slot_in(inference: *Inference, base: Type, is_whole: bool) Type {
    assert(inference.holds(base));

    const types = inference.types();
    const kind = types.at(base).kind;

    assert(!kind.is_open());

    if (kind == .primitive) return base;

    const is_list = kind == .array or kind == .slice;
    if (!is_list) return .unknown;
    if (is_whole) return types.part_at(base, 0);
    if (kind == .slice) return base;
    return types.single(&.{ .kind = .slice }, types.part_at(base, 0));
}

fn slot_of(inference: *Inference, options: *const struct { base: Type, index: Type }) ?Type {
    assert(inference.holds(options.base));
    assert(inference.holds(options.index));

    const types = inference.types();
    const term = types.at(options.base);

    assert(term.link == .unknown);
    assert(!term.kind.is_open());

    const place = types.resolve(options.index);
    const kind = types.at(place).kind;
    if (kind.is_unsolved()) return null;

    if (family_of(inference, options.base)) |family| {
        if (family.output.len == 0) return .unknown;

        if (std.mem.startsWith(u8, family.output, "Slot<")) {
            const is_whole = kind == .integer or kind == .primitive;
            if (term.kind != .library) return slot_in(inference, options.base, is_whole);

            const inner = types.resolve(target_of(inference, options.base));
            if (types.at(inner).kind.is_open()) return null;
            return slot_in(inference, inner, is_whole);
        }

        var letters: Letters = .of(inference, options.base, family.parameters);

        return rust_lower.instance_of(inference, family.output, &letters);
    }

    const wanted: rust_bound.Wanted = .{
        .arguments = &.{place},
        .name = "Output",
        .trait = rust_member.library_trait("Index"),
    };

    if (term.kind.has_bounds()) return rust_bound.bound_assigned(inference, options.base, &wanted);

    return switch (rust_select.assigned_of(inference, options.base, &wanted)) {
        .held => |held| held,
        .missing => .unknown,
        .waiting => null,
    };
}

fn takes_number(inference: *Inference, pair: Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const number = types.at(pair.from);
    const other = types.at(pair.to);

    assert(is_number(number.kind));
    assert(!other.kind.is_open());

    if (other.kind == .never) return true;
    if (other.kind != .primitive) return false;

    const primitive: Primitive = @fromBackingInt(@intCast(other.datum));

    const fits = if (number.kind == .integer)
        primitive.is_integer()
    else
        primitive.is_float();

    if (fits) types.link(pair);

    return fits;
}

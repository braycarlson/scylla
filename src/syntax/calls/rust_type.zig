const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;

pub const Kind = enum(u8) {
    array,
    associated,
    bounded,
    callable,
    constant,
    float,
    foreign,
    future,
    integer,
    library,
    never,
    nominal,
    parameter,
    pointer,
    primitive,
    projection,
    reference,
    slice,
    tuple,
    unknown,
    variable,

    pub fn has_bounds(kind: Kind) bool {
        assert(@backingInt(kind) <= @backingInt(Kind.variable));

        return switch (kind) {
            .associated, .bounded, .parameter => true,
            else => false,
        };
    }

    pub fn is_open(kind: Kind) bool {
        assert(@backingInt(kind) <= @backingInt(Kind.variable));

        return switch (kind) {
            .float, .integer, .projection, .variable => true,
            else => false,
        };
    }

    pub fn is_unsolved(kind: Kind) bool {
        assert(@backingInt(kind) <= @backingInt(Kind.variable));

        return switch (kind) {
            .projection, .variable => true,
            else => false,
        };
    }
};

pub const Mark = struct {
    part_count: u32,
    term_count: u32,
    trail_count: u32,
};

pub const Pair = struct {
    from: Type,
    to: Type,
};

pub const Term = struct {
    count: u16 = 0,
    datum: u32 = 0,
    kind: Kind,
    link: Type = .unknown,
    node: u32 = 0,
    start: u32 = 0,
};

pub const Type = enum(u32) { unknown, hidden, _ };

pub const Types = struct {
    is_vague: bool,
    parts: ArrayType(Type),
    terms: ArrayType(Term),
    trail: ArrayType(Type),
    truncated: bool,

    pub fn init(gpa: std.mem.Allocator, count_max: u32) std.mem.Allocator.Error!Types {
        assert(count_max > 1);

        var parts: ArrayType(Type) = try .init(gpa, count_max);
        errdefer parts.deinit(gpa);

        var terms: ArrayType(Term) = try .init(gpa, count_max);
        errdefer terms.deinit(gpa);

        const trail: ArrayType(Type) = try .init(gpa, count_max);

        assert(trail.capacity() == count_max);

        return .{
            .is_vague = false,
            .parts = parts,
            .terms = terms,
            .trail = trail,
            .truncated = false,
        };
    }

    pub fn deinit(types: *Types, gpa: std.mem.Allocator) void {
        assert(types.parts.capacity() == types.terms.capacity());
        assert(types.trail.capacity() == types.terms.capacity());

        types.trail.deinit(gpa);
        types.terms.deinit(gpa);
        types.parts.deinit(gpa);
        types.* = undefined;
    }

    pub fn at(types: *const Types, held: Type) Term {
        assert(@backingInt(held) < types.terms.count());
        assert(types.terms.get(0).kind == .unknown);

        return types.terms.get(@backingInt(held));
    }

    pub fn clear(types: *Types) void {
        types.is_vague = false;
        types.parts.clear();
        types.terms.clear();
        types.trail.clear();
        types.truncated = false;

        types.terms.push(.{ .kind = .unknown });
        types.terms.push(.{ .kind = .unknown });

        assert(types.terms.count() == 2);
        assert(types.parts.empty());
    }

    pub fn has_number(types: *const Types, held: Type) bool {
        assert(types.holds(held));

        var list: [same_pairs_max]Type = undefined;
        var count: u32 = 1;

        list[0] = held;

        for (0..same_steps_max) |_| {
            if (count == 0) return false;

            count -= 1;

            const current = types.resolve(list[count]);
            const term = types.at(current);
            const is_number = term.kind == .float or term.kind == .integer;
            if (is_number) return true;
            if (count + term.count > same_pairs_max) return false;

            for (types.parts_of(current)) |part| {
                list[count] = part;
                count += 1;
            }
        }

        return false;
    }

    pub fn holds(types: *const Types, held: Type) bool {
        assert(types.terms.count() > @backingInt(Type.hidden));
        assert(types.terms.count() <= types.terms.capacity());

        return @backingInt(held) < types.terms.count();
    }

    pub fn is_same(types: *const Types, pair: Pair) bool {
        assert(types.holds(pair.from));
        assert(types.holds(pair.to));

        var pairs: [same_pairs_max]Pair = undefined;
        var count: u32 = 1;

        pairs[0] = pair;

        for (0..same_steps_max) |_| {
            if (count == 0) return true;

            count -= 1;

            const from = types.resolve(pairs[count].from);
            const to = types.resolve(pairs[count].to);
            if (from == .unknown) return false;
            if (from == to) continue;

            const one = types.at(from);
            const other = types.at(to);
            const is_open = one.kind.is_open() or other.kind.is_open();
            const is_alike = one.kind == other.kind and one.datum == other.datum;
            if (is_open) return false;
            if (!is_alike) return false;
            if (one.count != other.count) return false;
            if (count + one.count > same_pairs_max) return false;

            for (types.parts_of(from), types.parts_of(to)) |first, second| {
                pairs[count] = .{ .from = first, .to = second };
                count += 1;
            }
        }

        return false;
    }

    pub fn is_told(types: *const Types, held: Type) bool {
        assert(types.holds(held));

        var list: [same_pairs_max]Type = undefined;
        var count: u32 = 1;

        list[0] = held;

        for (0..same_steps_max) |_| {
            if (count == 0) return true;

            count -= 1;

            const current = types.resolve(list[count]);
            const term = types.at(current);
            const kind = term.kind;
            const is_untold = kind == .unknown or kind.is_unsolved() or kind.has_bounds();
            if (is_untold) return false;
            if (count + term.count > same_pairs_max) return false;

            for (types.parts_of(current)) |part| {
                list[count] = part;
                count += 1;
            }
        }

        return false;
    }

    pub fn link(types: *Types, pair: Pair) void {
        assert(pair.from != pair.to);

        const from = @backingInt(pair.from);

        assert(from > @backingInt(Type.hidden));
        assert(from < types.terms.count());

        if (types.trail.full()) {
            types.truncated = true;
            return;
        }

        types.trail.push(pair.from);
        types.terms.slice()[from].link = if (pair.to == .unknown) .hidden else pair.to;
    }

    pub fn links_older(types: *const Types, held: *const Mark) bool {
        assert(held.term_count <= types.terms.count());
        assert(held.trail_count <= types.trail.count());

        for (types.trail.const_slice()[held.trail_count..]) |linked| {
            if (@backingInt(linked) < held.term_count) return true;
        }

        return false;
    }

    pub fn make(types: *Types, term: *const Term, parts: []const Type) Type {
        assert(parts.len <= std.math.maxInt(u16));
        assert(term.link == .unknown);

        const fits = types.parts.unused_capacity() >= parts.len and !types.terms.full();

        if (!fits) {
            types.truncated = true;
            return .unknown;
        }

        var held = term.*;

        if (parts.len > 0) {
            held.start = types.parts.count();
            held.count = @intCast(parts.len);
        }

        for (parts) |part| types.parts.push(part);

        types.terms.push(held);

        const made: Type = @fromBackingInt(types.terms.count() - 1);

        assert(made != .unknown);

        return made;
    }

    pub fn mark(types: *const Types) Mark {
        assert(types.terms.count() > 0);

        return .{
            .part_count = types.parts.count(),
            .term_count = types.terms.count(),
            .trail_count = types.trail.count(),
        };
    }

    pub fn part_at(types: *const Types, held: Type, index: u32) Type {
        assert(types.holds(held));

        const parts = types.parts_of(held);

        if (index >= parts.len) return .unknown;

        assert(@backingInt(parts[index]) < types.terms.count());

        return parts[index];
    }

    pub fn parts_of(types: *const Types, held: Type) []const Type {
        assert(types.holds(held));

        const term = types.at(held);

        assert(term.start + term.count <= types.parts.count() or term.count == 0);

        if (term.count == 0) return &.{};
        return types.parts.const_slice()[term.start..][0..term.count];
    }

    pub fn peeled(types: *const Types, held: Type) Type {
        assert(types.holds(held));
        assert(types.parts.count() <= types.parts.capacity());

        var current = types.resolve(held);

        for (0..references_max) |_| {
            if (types.at(current).kind != .reference) return current;

            current = types.resolve(types.part_at(current, 0));
        }

        return current;
    }

    pub fn resolve(types: *const Types, held: Type) Type {
        assert(@backingInt(held) < types.terms.count());

        var current = held;

        for (0..types.terms.count()) |_| {
            const next = types.terms.get(@backingInt(current)).link;
            if (next == .hidden) return .unknown;
            if (next == .unknown) return current;

            current = next;
        }

        return .unknown;
    }

    pub fn rewind(types: *Types, held: *const Mark) void {
        assert(held.trail_count <= types.trail.count());
        assert(held.term_count <= types.terms.count());

        for (types.trail.const_slice()[held.trail_count..]) |linked| {
            types.terms.slice()[@backingInt(linked)].link = .unknown;
        }

        types.trail.truncate(held.trail_count);
        types.terms.truncate(held.term_count);
        types.parts.truncate(held.part_count);
    }

    pub fn single(types: *Types, term: *const Term, part: Type) Type {
        assert(term.count == 0);
        assert(@backingInt(part) < types.terms.count());

        return types.make(term, &.{part});
    }
};

pub const references_max: u32 = 16;
const same_pairs_max: u32 = 128;
const same_steps_max: u32 = 1024;

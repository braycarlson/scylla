const std = @import("std");
const assert = std.debug.assert;
const Bound = values_module.Bound;
const Guard = decisions_module.Guard;
const Literal = values_module.Literal;
const Reference = values_module.Reference;
const Values = values_module.Values;
const decisions_module = @import("decisions.zig");
const values_module = @import("values.zig");

pub const Comparison = enum {
    equal,
    less,
    less_equal,
};

pub const Linear = struct {
    base: ?Reference = null,
    base_sign: f64 = 1,
    index: ?Index = null,
    offset: f64 = 0,
    positional: bool = false,

    pub const Index = struct {
        length: Reference,
        path: u64,
        sign: f64,
    };
};

pub const Sequence = struct {
    extent: Reference,
    itself: Reference,
    nature: Nature = .plain,

    pub const Nature = enum {
        group,
        grouped,
        plain,
    };

    pub fn guard_slots(sequence: *Sequence) [2]?*Guard {
        return .{ sequence.extent.guard_slot(), sequence.itself.guard_slot() };
    }

    pub fn of(reference: Reference) Sequence {
        return .{ .extent = reference, .itself = reference };
    }
};

pub const Term = union(enum) {
    linear: Linear,
    literal: Literal,
    loop: u16,
    sequence: Sequence,
    truth: Truth,

    pub const Truth = struct {
        guard: Guard,
        identity: u64,
        varying: bool = false,
    };

    pub fn guard_slots(term: *Term) [2]?*Guard {
        switch (term.*) {
            .linear => |*linear| {
                const base = if (linear.base) |*held| held.guard_slot() else null;
                const index = if (linear.index) |*held| held.length.guard_slot() else null;

                return .{ base, index };
            },
            .literal, .loop => return .{ null, null },
            .sequence => |*sequence| return sequence.guard_slots(),
            .truth => |*truth| return .{ &truth.guard, null },
        }
    }

    pub fn number(value: f64) Term {
        assert(!std.math.isNan(value));

        return .{ .literal = .{ .number = value } };
    }

    pub fn of(reference: Reference) Term {
        assert(reference.identity != 0);

        return .{ .sequence = .of(reference) };
    }

    pub fn is_varying(term: *const Term) bool {
        return switch (term.*) {
            .linear => |*linear| linear_varying(linear),
            .literal => false,
            .loop => true,
            .sequence => |*sequence| sequence.itself.varying,
            .truth => |*truth| truth.varying,
        };
    }

    pub fn identity(term: *const Term) u64 {
        return switch (term.*) {
            .linear => |*linear| linear_identity(linear),
            .literal => |literal| switch (literal) {
                .none => fold(1, "None"),
                .number => |value| joined(.{ .seed = 2, .value = @bitCast(value + 0.0) }),
                .text => |text| joined(.{ .seed = 3, .value = text.hash }),
            },
            .loop => |position| joined(.{ .seed = 4, .value = position }),
            .sequence => |*sequence| sequence.itself.identity,
            .truth => |*truth| truth.identity,
        };
    }
};

pub const Pair = struct {
    left: *const Term,
    right: *const Term,
};

pub const Terms = struct {
    values: Values,

    const Alternative = struct {
        guard: Guard,
        term: Term,
    };

    const Scaled = struct {
        base: ?Reference,
        offset: f64,
        scale: f64,
    };

    pub fn atom(terms: *Terms, key: u64, varying: bool) Guard {
        assert(key != 0);

        return terms.values.truthy(&.{ .identity = key, .varying = varying });
    }

    pub fn compare(terms: *Terms, comparison: Comparison, pair: *const Pair) Guard {
        const decisions = &terms.values.decisions;
        var held: Guard = .never;

        for ([2]bool{ true, false }) |left_true| {
            const left = terms.alternative(pair.left, left_true) orelse continue;

            for ([2]bool{ true, false }) |right_true| {
                const right = terms.alternative(pair.right, right_true) orelse continue;
                const guard = decisions.both(.{ left.guard, right.guard });

                if (!guard.possible()) continue;

                const plain = terms.compare_plain(comparison, &.{
                    .left = &left.term,
                    .right = &right.term,
                });

                held = decisions.either(.{ held, decisions.both(.{ guard, plain }) });
            }
        }

        return held;
    }

    pub fn contained(terms: *Terms, pair: *const Pair) Guard {
        switch (pair.right.*) {
            .linear, .truth => return .never,
            .literal => |literal| if (literal != .text) return .never,
            .loop, .sequence => {},
        }

        const key = joined(.{
            .seed = joined(.{ .seed = fold(5, "in"), .value = pair.left.identity() }),
            .value = pair.right.identity(),
        });

        const varying = pair.left.is_varying() or pair.right.is_varying();
        const member = terms.atom(key, varying);

        return terms.values.decisions.both(.{ terms.truthy(pair.right), member });
    }

    pub fn identical(terms: *Terms, pair: *const Pair) Guard {
        const equal = terms.compare(.equal, pair);
        const exact = is_exact(pair.left) and is_exact(pair.right);
        if (exact) return equal;

        const missing = is_none(pair.left) or is_none(pair.right);
        if (missing) return equal;

        const left = pair.left.identity();
        const right = pair.right.identity();

        if (left == right) return equal;

        const key = joined(.{
            .seed = joined(.{ .seed = fold(6, "is"), .value = @min(left, right) }),
            .value = @max(left, right),
        });

        const varying = pair.left.is_varying() or pair.right.is_varying();

        return terms.values.decisions.both(.{ equal, terms.atom(key, varying) });
    }

    pub fn negated(terms: *Terms, guard: Guard) Guard {
        assert(terms.values.decisions.node_count > 0);

        return terms.values.decisions.except(.{ .drop = guard, .of = .always });
    }

    pub fn truthy(terms: *Terms, term: *const Term) Guard {
        return switch (term.*) {
            .linear => |*linear| terms.negated(
                terms.compare_linear(.equal, .{ .left = linear, .right = &.{} }),
            ),
            .literal => |*literal| if (literal.truth()) .always else .never,
            .loop => .always,
            .sequence => |*sequence| terms.values.truthy(&sequence.extent),
            .truth => |*truth| truth.guard,
        };
    }

    pub fn extent_length(terms: *Terms, sequence: *const Sequence) Reference {
        return .{
            .identity = fold(sequence.extent.identity, "length"),
            .link = .{ .length = terms.values.truthy(&sequence.extent) },
            .varying = sequence.extent.varying,
        };
    }

    pub fn sequence_of(terms: *Terms, term: *const Term) Sequence {
        if (term.* == .sequence) return term.sequence;

        return .of(.{
            .identity = joined(.{ .seed = fold(7, "sequence"), .value = term.identity() }),
            .link = .{ .truth = terms.truthy(term) },
            .varying = term.is_varying(),
        });
    }

    pub fn filtered(terms: *Terms, filter: *const Filter) Term {
        assert(filter.name.len > 0);

        const term = filter.term;
        const argument = filter.argument;
        const folded = filter.reference();
        const opaque_term: Term = .of(folded);
        const kind = std.meta.stringToEnum(Filter.Kind, filter.name) orelse return opaque_term;

        return switch (kind) {
            .add, .default, .default_if_none, .divisibleby => blk: {
                const held = argument orelse break :blk opaque_term;

                break :blk terms.combined(kind, &folded, &.{ .left = term, .right = held });
            },
            .slice => if (slice_keeps_truth(argument))
                truth_linked(&folded, terms.truthy(term))
            else
                opaque_term,
            else => if (term.* == .sequence)
                terms.sequence_filtered(kind, &folded, &term.sequence)
            else
                opaque_term,
        };
    }

    fn combined(
        terms: *Terms,
        kind: Filter.Kind,
        folded: *const Reference,
        pair: *const Pair,
    ) Term {
        const decisions = &terms.values.decisions;

        switch (kind) {
            .add => return added(pair) orelse .of(folded.*),
            .default => return truth_linked(
                folded,
                decisions.either(.{ terms.truthy(pair.left), terms.truthy(pair.right) }),
            ),
            .default_if_none => {
                const none = terms.compare(.equal, &.{
                    .left = pair.left,
                    .right = &.{ .literal = .none },
                });
                const taken = decisions.both(.{ none, terms.truthy(pair.right) });

                return truth_linked(
                    folded,
                    decisions.either(.{ terms.truthy(pair.left), taken }),
                );
            },
            .divisibleby => {
                const dividend = integer_of(pair.left) orelse return .of(folded.*);
                const divisor = integer_of(pair.right) orelse return .of(folded.*);

                if (divisor == 0) return .of(folded.*);
                return .number(if (@rem(dividend, divisor) == 0) 1 else 0);
            },
            else => unreachable,
        }
    }

    fn sequence_filtered(
        terms: *Terms,
        kind: Filter.Kind,
        folded: *const Reference,
        sequence: *const Sequence,
    ) Term {
        return switch (kind) {
            .dictsort, .dictsortreversed => .{ .sequence = .{
                .extent = sequence.extent,
                .itself = folded.*,
            } },
            .first => item_of(sequence, "first"),
            .last => item_of(sequence, "last"),
            .length => .{ .linear = .{ .base = terms.extent_length(sequence) } },
            else => unreachable,
        };
    }

    pub fn segment(terms: *Terms, term: *const Term, name: []const u8) Term {
        assert(name.len > 0);

        const grouped = term.* == .sequence and term.sequence.nature == .group;
        const second = grouped and std.mem.eql(u8, name, "1");
        const member = if (second) "list" else name;

        const folded: Reference = .{
            .identity = fold(joined(.{ .seed = 9, .value = term.identity() }), member),
            .varying = term.is_varying(),
        };

        if (term.* != .sequence) return .of(folded);

        const sequence = &term.sequence;
        const listed = grouped and std.mem.eql(u8, member, "list");

        if (listed) {
            return .of(.{
                .identity = folded.identity,
                .link = .{ .truth = .always },
                .varying = folded.varying,
            });
        }

        const kind = std.meta.stringToEnum(Segment, name) orelse return .of(folded);

        return switch (kind) {
            .@"0" => item_of(sequence, "first"),
            .@"1" => .of(folded),
            .all, .items, .keys, .values => .{ .sequence = .{
                .extent = sequence.extent,
                .itself = folded,
            } },
            .count => .{ .linear = .{ .base = terms.extent_length(sequence) } },
            .exists => .{ .truth = .{
                .guard = terms.values.truthy(&sequence.extent),
                .identity = folded.identity,
                .varying = folded.varying,
            } },
        };
    }

    fn alternative(terms: *Terms, term: *const Term, taken: bool) ?Alternative {
        if (term.* != .truth) {
            if (!taken) return null;
            return .{ .guard = .always, .term = term.* };
        }

        const guard = if (taken) term.truth.guard else terms.negated(term.truth.guard);

        return .{ .guard = guard, .term = .number(if (taken) 1 else 0) };
    }

    fn compare_plain(terms: *Terms, comparison: Comparison, pair: *const Pair) Guard {
        assert(pair.left.* != .truth);
        assert(pair.right.* != .truth);

        const left = pair.left;
        const right = pair.right;

        if (left.identity() == right.identity()) {
            if (comparison == .equal) return .always;
            if (comparison == .less) return .never;
            return if (is_none(left)) .never else .always;
        }

        const looped = left.* == .loop or right.* == .loop;

        if (looped) {
            if (comparison != .equal) return .never;
            return terms.atom(pair_key(pair), true);
        }

        const textual = is_text(left) or is_text(right);
        if (textual) return terms.compare_text(comparison, pair);

        return terms.compare_linear(comparison, .{
            .left = &linear_of(left),
            .right = &linear_of(right),
        });
    }

    fn compare_text(terms: *Terms, comparison: Comparison, pair: *const Pair) Guard {
        assert(is_text(pair.left) or is_text(pair.right));

        const swapped = is_text(pair.left);
        const literal = if (swapped) pair.left else pair.right;
        const other = if (swapped) pair.right else pair.left;

        if (comparison == .equal) {
            return switch (other.*) {
                .linear => .never,
                .literal => .never,
                .loop, .truth => unreachable,
                .sequence => |*sequence| terms.values.equal(&sequence.itself, &literal.literal),
            };
        }

        if (is_none(literal)) return .never;

        const unequal = other.* != .sequence and !is_text(other);
        if (unequal) return .never;
        if (is_none(other)) return .never;

        return terms.compare_linear(comparison, .{
            .left = &.{ .base = opaque_of(pair.left) },
            .right = &.{ .base = opaque_of(pair.right) },
        });
    }

    fn compare_linear(
        terms: *Terms,
        comparison: Comparison,
        pair: struct { left: *const Linear, right: *const Linear },
    ) Guard {
        const base = difference_base(.{ .left = pair.left, .right = pair.right });

        const scaled: Scaled = .{
            .base = base.reference,
            .offset = pair.left.offset - pair.right.offset,
            .scale = base.sign,
        };

        switch (difference_index(.{ .left = pair.left, .right = pair.right })) {
            .mixed => {
                const key = joined(.{
                    .seed = linear_identity(pair.left),
                    .value = linear_identity(pair.right),
                });

                return terms.atom(joined(.{ .seed = key, .value = @backingInt(comparison) }), true);
            },
            .none => return terms.compare_scaled(comparison, &scaled),
            .single => |*index| return terms.compare_indexed(comparison, index, &scaled),
        }
    }

    fn compare_scaled(terms: *Terms, comparison: Comparison, scaled: *const Scaled) Guard {
        const reference = scaled.base orelse return constant_test(comparison, scaled.offset);

        if (scaled.scale == 0) return constant_test(comparison, scaled.offset);

        const bound = -scaled.offset / scaled.scale + 0.0;

        assert(!std.math.isNan(bound));

        if (comparison == .equal) return terms.values.equal(&reference, &.{ .number = bound });

        const inclusive = (comparison == .less_equal) == (scaled.scale > 0);
        const order = terms.values.order(&reference, &.{ .inclusive = inclusive, .value = bound });

        return if (scaled.scale > 0) order.below else order.above;
    }

    fn compare_indexed(
        terms: *Terms,
        comparison: Comparison,
        index: *const Linear.Index,
        scaled: *const Scaled,
    ) Guard {
        assert(index.sign != 0);

        const decisions = &terms.values.decisions;
        const foreign = if (scaled.base) |base|
            base.identity != index.length.identity
        else
            false;

        const atom_held = terms.index_atom(comparison, index, scaled);

        if (foreign) return atom_held;

        const inner: Scaled = .{
            .base = scaled.base,
            .offset = scaled.offset + index.sign,
            .scale = if (scaled.base == null) 0 else scaled.scale,
        };
        const outer: Scaled = .{
            .base = index.length,
            .offset = scaled.offset - 2 * index.sign,
            .scale = inner.scale + index.sign,
        };
        const low = if (index.sign > 0) &inner else &outer;
        const high = if (index.sign > 0) &outer else &inner;

        if (comparison != .equal) {
            const every = terms.compare_scaled(comparison, high);
            const some = terms.compare_scaled(comparison, low);

            return decisions.either(.{ every, decisions.both(.{ some, atom_held }) });
        }

        const below = terms.compare_scaled(.less_equal, low);
        const short = terms.compare_scaled(.less, high);
        const possible = decisions.except(.{ .drop = short, .of = below });
        const every = decisions.both(.{
            terms.compare_scaled(.equal, low),
            terms.compare_scaled(.equal, high),
        });

        return decisions.either(.{ every, decisions.both(.{ possible, atom_held }) });
    }

    fn index_atom(
        terms: *Terms,
        comparison: Comparison,
        index: *const Linear.Index,
        scaled: *const Scaled,
    ) Guard {
        assert(index.sign != 0);

        const position: Reference = .{
            .identity = fold(index.path, "index"),
            .link = .count,
            .varying = true,
        };
        const base = scaled.base orelse return terms.compare_scaled(comparison, &.{
            .base = position,
            .offset = scaled.offset,
            .scale = index.sign,
        });

        if (scaled.scale == 0) return terms.compare_scaled(comparison, &.{
            .base = position,
            .offset = scaled.offset,
            .scale = index.sign,
        });

        const ratio = index.sign / scaled.scale;
        const counted = base.identity == index.length.identity and ratio == -1;

        const pair = joined(.{
            .seed = joined(.{ .seed = position.identity, .value = base.identity }),
            .value = @bitCast(ratio),
        });

        return terms.compare_scaled(comparison, &.{
            .base = .{
                .identity = pair,
                .link = if (counted) .count else .none,
                .varying = true,
            },
            .offset = scaled.offset,
            .scale = if (scaled.scale > 0) 1 else -1,
        });
    }
};

pub const Filter = struct {
    argument: ?*const Term,
    name: []const u8,
    term: *const Term,

    const Kind = enum {
        add,
        default,
        default_if_none,
        dictsort,
        dictsortreversed,
        divisibleby,
        first,
        last,
        length,
        slice,
    };

    fn reference(filter: *const Filter) Reference {
        assert(filter.name.len > 0);

        const term = filter.term;
        const named = fold(joined(.{ .seed = 8, .value = term.identity() }), filter.name);
        const positional = term.* == .linear and term.linear.positional;
        const varying = term.is_varying() or positional;
        const argument = filter.argument orelse return .{
            .identity = named,
            .varying = varying,
        };

        return .{
            .identity = joined(.{ .seed = named, .value = argument.identity() }),
            .varying = varying or argument.is_varying(),
        };
    }
};

const Segment = enum {
    @"0",
    @"1",
    all,
    count,
    exists,
    items,
    keys,
    values,
};

const IndexDifference = union(enum) {
    mixed,
    none,
    single: Linear.Index,
};

const DifferenceBase = struct {
    reference: ?Reference,
    sign: f64,
};

pub fn fold(seed: u64, text: []const u8) u64 {
    assert(text.len <= std.math.maxInt(u32));

    const held = @max(std.hash.Wyhash.hash(seed, text), 1);

    assert(held != 0);

    return held;
}

pub fn joined(options: struct { seed: u64, value: u64 }) u64 {
    assert(options.seed != 0);
    assert(options.value != std.math.maxInt(u64));

    const held = @max(std.hash.Wyhash.hash(options.seed, std.mem.asBytes(&options.value)), 1);

    assert(held != 0);

    return held;
}

pub fn item_of(sequence: *const Sequence, place: []const u8) Term {
    assert(place.len > 0);

    const item: Reference = .{
        .identity = fold(joined(.{ .seed = 10, .value = sequence.itself.identity }), place),
        .varying = sequence.itself.varying,
    };

    return .{ .sequence = .{
        .extent = item,
        .itself = item,
        .nature = if (sequence.nature == .grouped) .group else .plain,
    } };
}

fn added(pair: *const Pair) ?Term {
    const amount = integer_of(pair.right) orelse return null;

    assert(@trunc(amount) == amount);

    switch (pair.left.*) {
        .linear => |linear| {
            var held = linear;

            held.offset += amount;

            return .{ .linear = held };
        },
        .literal => return .number((integer_of(pair.left) orelse return null) + amount),
        .loop, .truth => return null,
        .sequence => |*sequence| return .{ .linear = .{
            .base = sequence.itself,
            .offset = amount,
        } },
    }
}

fn constant_test(comparison: Comparison, value: f64) Guard {
    assert(!std.math.isNan(value));

    const held = switch (comparison) {
        .equal => value == 0,
        .less => value < 0,
        .less_equal => value <= 0,
    };

    return if (held) .always else .never;
}

fn difference_base(pair: struct { left: *const Linear, right: *const Linear }) DifferenceBase {
    const minuend = pair.left.base orelse return .{
        .reference = pair.right.base,
        .sign = -pair.right.base_sign,
    };

    const subtrahend = pair.right.base orelse return .{
        .reference = minuend,
        .sign = pair.left.base_sign,
    };

    assert(pair.left.base_sign == 1);
    assert(pair.right.base_sign == 1);

    if (minuend.identity == subtrahend.identity) return .{ .reference = null, .sign = 1 };

    const least = @min(minuend.identity, subtrahend.identity);
    const most = @max(minuend.identity, subtrahend.identity);

    return .{
        .reference = .{
            .identity = joined(.{
                .seed = joined(.{ .seed = fold(11, "difference"), .value = least }),
                .value = most,
            }),
            .varying = minuend.varying or subtrahend.varying,
        },
        .sign = if (least == minuend.identity) 1 else -1,
    };
}

fn difference_index(pair: struct { left: *const Linear, right: *const Linear }) IndexDifference {
    const minuend = pair.left.index;
    const subtrahend = pair.right.index orelse {
        const held = minuend orelse return .none;

        return .{ .single = held };
    };

    assert(subtrahend.sign != 0);

    const held = minuend orelse return .{ .single = .{
        .length = subtrahend.length,
        .path = subtrahend.path,
        .sign = -subtrahend.sign,
    } };

    if (held.path != subtrahend.path) return .mixed;
    if (held.sign == subtrahend.sign) return .none;

    return .{ .single = .{
        .length = held.length,
        .path = held.path,
        .sign = held.sign - subtrahend.sign,
    } };
}

fn integer_of(term: *const Term) ?f64 {
    if (term.* != .literal) return null;

    const held = switch (term.literal) {
        .none => return null,
        .number => |value| value,
        .text => |text| text.number orelse return null,
    };

    if (@trunc(held) != held) return null;

    assert(!std.math.isNan(held));

    return held;
}

fn is_exact(term: *const Term) bool {
    return switch (term.*) {
        .linear, .literal, .truth => true,
        .loop, .sequence => false,
    };
}

fn is_none(term: *const Term) bool {
    return term.* == .literal and term.literal == .none;
}

fn is_text(term: *const Term) bool {
    return term.* == .literal and term.literal != .number;
}

fn linear_identity(linear: *const Linear) u64 {
    var held = fold(12, "linear");

    if (linear.base) |base| held = joined(.{ .seed = held, .value = base.identity });

    if (linear.index) |index| {
        held = joined(.{
            .seed = joined(.{ .seed = held, .value = index.path }),
            .value = @bitCast(index.sign),
        });
    }

    return joined(.{ .seed = held, .value = @bitCast(linear.offset + 0.0) });
}

fn linear_of(term: *const Term) Linear {
    return switch (term.*) {
        .linear => |linear| linear,
        .literal => |literal| .{ .offset = literal.number },
        .loop, .truth => unreachable,
        .sequence => |*sequence| .{ .base = sequence.itself },
    };
}

fn linear_varying(linear: *const Linear) bool {
    if (linear.index != null) return true;
    if (linear.base) |base| return base.varying;
    return false;
}

fn opaque_of(term: *const Term) Reference {
    return .{ .identity = term.identity(), .varying = term.is_varying() };
}

fn pair_key(pair: *const Pair) u64 {
    const left = pair.left.identity();
    const right = pair.right.identity();

    assert(left != right);

    return joined(.{
        .seed = joined(.{ .seed = fold(13, "pair"), .value = @min(left, right) }),
        .value = @max(left, right),
    });
}

fn truth_linked(reference: *const Reference, guard: Guard) Term {
    assert(reference.link == .none);

    return .of(.{
        .identity = reference.identity,
        .link = .{ .truth = guard },
        .varying = reference.varying,
    });
}

fn slice_keeps_truth(argument: ?*const Term) bool {
    const held = argument orelse return false;

    if (held.* != .literal) return false;
    if (held.literal != .text) return false;
    return held.literal.text.leading;
}

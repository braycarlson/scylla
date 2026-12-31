const std = @import("std");
const assert = std.debug.assert;
const Family = rust_library.Family;
const Inference = @import("rust_infer.zig").Inference;
const Letters = rust_lower.Letters;
const Predicates = rust_predicate.Predicates;
const Primitive = rust_name.Primitive;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const rust = @import("rust.zig");
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_predicate = @import("rust_predicate.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const scan = @import("../../text.zig").scan;

pub const Answer = enum(u8) {
    no,
    maybe,
    yes,

    pub fn least(answer: *const Answer, other: Answer) Answer {
        assert(@backingInt(answer.*) <= @backingInt(Answer.yes));
        assert(@backingInt(other) <= @backingInt(Answer.yes));

        return if (@backingInt(answer.*) < @backingInt(other)) answer.* else other;
    }

    pub fn most(answer: *const Answer, other: Answer) Answer {
        assert(@backingInt(answer.*) <= @backingInt(Answer.yes));
        assert(@backingInt(other) <= @backingInt(Answer.yes));

        return if (@backingInt(answer.*) > @backingInt(other)) answer.* else other;
    }

    fn of(is_yes: bool) Answer {
        comptime assert(@backingInt(Answer.no) < @backingInt(Answer.yes));

        return if (is_yes) .yes else .no;
    }
};

const Asked = struct {
    arguments: Type,
    held: Type,
    is_open: bool,
    name: []const u8,
    trait: u32,

    fn argument(asked: *const Asked, inference: *const Inference) Type {
        assert(asked.name.len > 0);
        assert(inference.holds(asked.held));

        if (asked.arguments == .unknown) return .unknown;

        const types = inference.types();
        const arguments = types.resolve(asked.arguments);
        if (types.at(arguments).kind != .tuple) return .unknown;
        return types.resolve(types.part_at(arguments, 0));
    }

    fn is_reflexive(asked: *const Asked, inference: *const Inference) bool {
        assert(asked.name.len > 0);
        assert(inference.holds(asked.held));

        const held = asked.argument(inference);

        if (held == .unknown) return asked.arguments == .unknown;
        return inference.types().is_same(.{ .from = held, .to = asked.held });
    }
};

pub const Direct = union(enum) {
    answer: Answer,
    goal: Goal,
    parts: u64,

    pub const no: Direct = .{ .answer = .no };
    const maybe: Direct = .{ .answer = .maybe };
    const yes: Direct = .{ .answer = .yes };

    fn all(count: u32) Direct {
        assert(count <= std.math.maxInt(u16));

        if (count == 0) return .yes;
        if (count >= parts_max) return .maybe;
        return .{ .parts = (@as(u64, 1) << @intCast(count)) - 1 };
    }
};

pub const Goal = struct {
    arguments: Type = .unknown,
    held: Type,
    trait: u32,
};

const Row = struct {
    arguments: []const u8,
    letters: []const u8,
    name: []const u8,

    fn of(spelled: []const u8) Row {
        assert(spelled.len > 0);
        assert(std.ascii.isUpper(spelled[0]));

        const start = std.mem.findAny(u8, spelled, "(<") orelse {
            return .{ .arguments = "", .letters = "", .name = spelled };
        };

        const has_letters = spelled[spelled.len - 1] == ')';
        const end = if (has_letters) std.mem.findScalarLast(u8, spelled, '(').? else spelled.len;

        return .{
            .arguments = if (end > start) spelled[start + 1 .. end - 1] else "",
            .letters = if (has_letters) spelled[end + 1 .. spelled.len - 1] else "",
            .name = spelled[0..start],
        };
    }

    fn given(row: *const Row, inference: *Inference, held: Type, family: *const Family) Type {
        assert(inference.holds(held));
        assert(row.name.len > 0);

        const types = inference.types();
        if (row.arguments.len == 0) return types.single(&.{ .kind = .tuple }, held);

        var letters: Letters = .of(inference, held, family.parameters);
        var arguments: rust_lower.Collected = .{};

        rust_lower.instances_of(inference, row.arguments, &letters, &arguments);

        return types.make(&.{ .kind = .tuple }, arguments.slice());
    }

    fn is_partial(row: *const Row) bool {
        assert(row.name.len > 0);
        assert(row.letters.len < parts_max);

        return std.mem.eql(u8, row.arguments, "?");
    }
};

pub const parts_max: u32 = 64;
const closure_traits = [_][]const u8{ "Fn", "FnMut", "FnOnce" };

const conversion_traits = [_][]const u8{
    "Borrow",
    "BorrowMut",
    "From",
    "Into",
    "TryFrom",
    "TryInto",
};

const copied_traits = [_][]const u8{ "Clone", "Copy", "ToOwned" };

const exclusive_traits = [_][]const u8{
    "BufRead",
    "DoubleEndedIterator",
    "ExactSizeIterator",
    "Future",
    "Hasher",
    "Iterator",
    "Read",
    "Seek",
    "Write",
};

const made_traits = [_][]const u8{ "Extend", "FromIterator", "FromStr" };

const plain_traits = [_][]const u8{
    "Clone",
    "Copy",
    "Debug",
    "Default",
    "Eq",
    "Hash",
    "Ord",
    "PartialEq",
    "PartialOrd",
};

const shown_traits = [_][]const u8{ "Display", "Error" };

pub fn direct_of(inference: *Inference, goal: *const Goal) Direct {
    assert(inference.holds(goal.held));

    const types = inference.types();
    const held = types.resolve(goal.held);
    const kind = types.at(held).kind;
    const is_unknown = goal.trait == 0 or kind == .unknown or kind.is_unsolved();
    if (is_unknown) return .maybe;

    const predicates: Predicates = .of(inference, held);
    if (predicates.is_met(inference, goal)) return .yes;

    const is_open = predicates.has_outside(inference);

    if (goal.trait < inference.tree.count()) {
        return .{ .answer = declared_answer(inference, goal.trait, held, is_open) };
    }

    const trait = rust_member.library_row_of(inference, goal.trait) orelse {
        return .{ .answer = operator_answer(inference, goal, held) };
    };

    if (trait.is_auto) return .yes;

    const asked: Asked = .{
        .arguments = if (is_empty(inference, goal.arguments)) .unknown else goal.arguments,
        .held = held,
        .is_open = is_open,
        .name = trait.name,
        .trait = goal.trait,
    };

    if (scan.word_in(&.{"Any"}, trait.name)) return .yes;

    if (scan.word_in(&.{"Sized"}, trait.name)) {
        return .{ .answer = .of(!is_unsized(inference, held)) };
    }

    if (scan.word_in(&closure_traits, trait.name)) return closure_direct(inference, &asked);
    if (is_conversion(trait.name)) return conversion_direct(inference, &asked);

    const direct = kind_direct(inference, &asked);
    const implied = implied_name_of(trait.name) orelse return direct;

    return switch (direct) {
        .answer => |answer| if (answer == .no) .{ .goal = .{
            .held = held,
            .trait = rust_member.library_trait(implied),
        } } else direct,
        .goal, .parts => direct,
    };
}

pub fn is_conversion(name: []const u8) bool {
    assert(name.len > 0);
    assert(conversion_traits.len > 0);

    return scan.word_in(&conversion_traits, name);
}

pub fn is_object(inference: *const Inference, held: Type) bool {
    assert(inference.holds(held));

    const term = inference.storage.types.at(held);

    assert(term.link == .unknown);

    if (term.kind != .bounded) return false;

    return term.node == 0 or inference.tree.kind_at(term.node) == .type_trait_object;
}

pub fn is_unsized(inference: *const Inference, held: Type) bool {
    assert(inference.holds(held));

    const term = inference.types().at(held);

    assert(term.link == .unknown);

    return switch (term.kind) {
        .bounded => is_object(inference, held),
        .primitive => term.datum == @backingInt(Primitive.str),
        .slice => true,
        else => false,
    };
}

fn closure_direct(inference: *Inference, asked: *const Asked) Direct {
    assert(inference.holds(asked.held));
    assert(asked.name.len > 0);

    const types = inference.types();
    const term = types.at(asked.held);

    const inner: Goal = .{
        .arguments = asked.arguments,
        .held = types.part_at(asked.held, 0),
        .trait = asked.trait,
    };

    switch (term.kind) {
        .associated, .bounded, .parameter => return if (asked.is_open) .maybe else .no,
        .callable => {
            if (asked.arguments == .unknown) return .yes;

            const wanted = types.resolve(asked.arguments);
            if (types.at(wanted).kind != .callable) return .yes;
            if (types.at(wanted).count != term.count) return .no;

            const pair: rust_type.Pair = .{ .from = wanted, .to = asked.held };
            return .{ .answer = .of(rust_unify.unify(inference, pair)) };
        },
        .library => {
            const family = rust_unify.family_of(inference, asked.held) orelse return .maybe;
            const is_boxed = std.mem.eql(u8, family.name, "Box");
            return if (is_boxed) .{ .goal = inner } else .no;
        },
        .never => return .yes,
        .reference => {
            const is_refused = term.datum == 1 and scan.word_in(&.{"Fn"}, asked.name);
            return if (is_refused) .no else .{ .goal = inner };
        },
        else => return .no,
    }
}

fn conditions_direct(
    inference: *const Inference,
    held: Type,
    family: *const Family,
    row: *const Row,
) Direct {
    assert(inference.holds(held));
    assert(row.name.len > 0);
    assert(family.parameters.len < parts_max);

    if (row.letters.len == 0) return .yes;

    const types = inference.types();
    var parts: u64 = 0;

    for (family.parameters, 0..) |parameter, index| {
        const is_sized = std.mem.findScalar(u8, row.letters, parameter) != null;
        const lower = std.ascii.toLower(parameter);
        const is_relaxed = std.mem.findScalar(u8, row.letters, lower) != null;
        const is_asked = is_sized or is_relaxed;
        if (!is_asked) continue;

        const part = types.resolve(types.part_at(held, @intCast(index)));
        const is_refused = is_sized and is_unsized(inference, part);
        if (is_refused) return .no;

        parts |= @as(u64, 1) << @intCast(index);
    }

    return .{ .parts = parts };
}

fn conversion_direct(inference: *Inference, asked: *const Asked) Direct {
    assert(inference.holds(asked.held));
    assert(asked.name.len > 0);

    if (asked.is_reflexive(inference)) return .yes;

    const types = inference.types();
    const wanted: ?[]const u8 = if (scan.word_in(&.{"Into"}, asked.name))
        "From"
    else if (scan.word_in(&.{"TryInto"}, asked.name))
        "TryFrom"
    else
        null;

    if (wanted) |name| {
        const argument = asked.argument(inference);
        if (argument == .unknown) return .maybe;

        return .{ .goal = .{
            .arguments = types.single(&.{ .kind = .tuple }, asked.held),
            .held = argument,
            .trait = rust_member.library_trait(name),
        } };
    }

    const argument = asked.argument(inference);
    const kind = types.at(argument).kind;
    const is_undecided = kind == .unknown or
        kind.is_open() or
        types.at(asked.held).kind == .reference;

    return if (is_undecided) .maybe else kind_direct(inference, asked);
}

fn declared_answer(inference: *const Inference, trait: u32, held: Type, is_open: bool) Answer {
    assert(inference.holds(held));
    assert(trait > 0);
    assert(trait < inference.tree.count());

    const term = inference.types().at(held);
    const has_macros = inference.storage.has_macros;

    switch (term.kind) {
        .associated, .bounded, .parameter => return if (is_open) .maybe else .no,
        .foreign => return .maybe,
        .nominal => {
            const front = inference.front;
            const definition = front.view(term.datum) orelse return .maybe;
            const name = rust_name.name_of(inference.view_at(trait), .ident) orelse return .maybe;
            if (rust.derives(front, definition, name.text(front.source))) return .yes;

            const is_extended = has_macros or rust.is_extended(front, definition);
            return if (is_extended) .maybe else .no;
        },
        else => return if (has_macros) .maybe else .no,
    }
}

fn family_direct(inference: *Inference, asked: *const Asked) Direct {
    assert(inference.holds(asked.held));
    assert(asked.name.len > 0);

    const family = rust_unify.family_of(inference, asked.held) orelse return .maybe;
    const mark = inference.mark();
    var chosen: ?Row = null;
    var is_partial = false;

    for (family.traits) |spelled| {
        const row: Row = .of(spelled);
        if (!std.mem.eql(u8, row.name, asked.name)) continue;

        if (row.is_partial()) {
            is_partial = true;
            continue;
        }

        if (asked.arguments != .unknown) {
            const given = row.given(inference, asked.held, family);
            const pair: rust_type.Pair = .{ .from = given, .to = asked.arguments };
            const fits = rust_unify.unify(inference, pair);

            inference.rewind(&mark);

            if (!fits) continue;
            if (chosen != null) return .maybe;
        }

        if (chosen == null) chosen = row;
    }

    const row = chosen orelse return if (is_partial) .maybe else .no;
    const direct = conditions_direct(inference, asked.held, family, &row);
    const is_refused = direct == .answer and direct.answer == .no;
    if (is_refused) return if (is_partial) .maybe else .no;

    if (asked.arguments != .unknown) {
        const given = row.given(inference, asked.held, family);
        _ = rust_unify.unify(inference, .{ .from = given, .to = asked.arguments });
    }

    return direct;
}

fn implied_name_of(name: []const u8) ?[]const u8 {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u16));

    if (std.mem.eql(u8, name, "IntoFuture")) return "Future";
    if (std.mem.eql(u8, name, "IntoIterator")) return "Iterator";
    if (std.mem.eql(u8, name, "ToOwned")) return "Clone";
    return if (std.mem.eql(u8, name, "ToString")) "Display" else null;
}

fn is_empty(inference: *const Inference, arguments: Type) bool {
    assert(inference.holds(arguments));

    if (arguments == .unknown) return false;

    const types = inference.types();
    const term = types.at(types.resolve(arguments));

    return term.kind == .tuple and term.count == 0;
}

fn kind_direct(inference: *Inference, asked: *const Asked) Direct {
    assert(inference.holds(asked.held));
    assert(asked.name.len > 0);

    const term = inference.types().at(asked.held);
    const is_plain = scan.word_in(&plain_traits, asked.name);

    switch (term.kind) {
        .array, .float, .integer, .library, .pointer, .primitive => {
            return family_direct(inference, asked);
        },
        .associated, .bounded, .parameter => return if (asked.is_open) .maybe else .no,
        .callable => return if (is_plain) .maybe else .no,
        .constant => return .yes,
        .foreign => return .maybe,
        .future => return if (scan.word_in(&.{"Future"}, asked.name)) .yes else .no,
        .never => return .{ .answer = .of(is_plain or scan.word_in(&shown_traits, asked.name)) },
        .nominal => return nominal_direct(inference, asked),
        .reference => return reference_direct(inference, asked),
        .slice => {
            if (scan.word_in(&.{"ToOwned"}, asked.name)) return .yes;
            return family_direct(inference, asked);
        },
        .tuple => {
            if (is_plain) return .all(term.count);
            return if (scan.word_in(&.{ "Extend", "FromIterator" }, asked.name)) .maybe else .no;
        },
        .projection, .unknown, .variable => return .maybe,
    }
}

fn nominal_direct(inference: *const Inference, asked: *const Asked) Direct {
    const term = inference.types().at(asked.held);

    assert(term.kind == .nominal);
    assert(asked.name.len > 0);

    const definition = inference.front.view(term.datum) orelse return .maybe;

    if (rust.derives(inference.front, definition, asked.name)) {
        const is_other = asked.arguments != .unknown and !asked.is_reflexive(inference);
        if (!is_other) return types_of(definition.rust);

        const kind = inference.types().at(asked.argument(inference)).kind;
        const is_undecided = kind.is_unsolved() or kind == .unknown;
        if (is_undecided) return .maybe;
    }

    return if (rust.is_extended(inference.front, definition)) .maybe else .no;
}

fn operator_answer(inference: *const Inference, goal: *const Goal, held: Type) Answer {
    const types = inference.types();

    assert(goal.trait >= inference.tree.count());
    assert(inference.holds(held));

    if (!rust_predicate.is_operator(goal.trait)) return .maybe;

    const arguments = types.resolve(goal.arguments);
    const is_given = types.at(arguments).kind == .tuple and types.at(arguments).count > 0;
    const argument = if (is_given) types.resolve(types.part_at(arguments, 0)) else held;

    for ([_]Type{ held, argument }) |one| {
        if (types.at(one).kind != .nominal) continue;

        const definition = inference.front.view(types.at(one).datum) orelse return .maybe;

        return if (rust.is_extended(inference.front, definition)) .maybe else .no;
    }

    return .maybe;
}

fn reference_direct(inference: *Inference, asked: *const Asked) Direct {
    const types = inference.types();
    const term = types.at(asked.held);

    assert(term.kind == .reference);
    assert(asked.name.len > 0);

    const name = asked.name;
    const inner = types.resolve(types.part_at(asked.held, 0));
    const is_exclusive = term.datum == 1;

    if (scan.word_in(&copied_traits, name)) return if (is_exclusive) .no else .yes;
    if (scan.word_in(&.{"Default"}, name)) return .{ .answer = .of(is_unsized(inference, inner)) };
    if (scan.word_in(&.{"Deref"}, name)) return .yes;
    if (scan.word_in(&.{"DerefMut"}, name)) return if (is_exclusive) .yes else .no;
    if (scan.word_in(&made_traits, name)) return .no;

    const kind = types.at(inner).kind;

    if (scan.word_in(&.{"IntoIterator"}, name)) {
        if (rust_unify.is_iterated(inference, inner, is_exclusive)) return .yes;
        if (kind == .foreign) return .maybe;
        return .no;
    }

    const is_refused = !is_exclusive and scan.word_in(&exclusive_traits, name);
    if (is_refused) return if (kind == .foreign) .maybe else .no;

    const is_compared = asked.arguments != .unknown and
        scan.word_in(&.{ "PartialEq", "PartialOrd" }, name);

    var goal: Goal = .{ .held = inner, .trait = asked.trait };

    if (is_compared) {
        const other = types.at(asked.argument(inference));
        const is_undecided = other.kind.is_unsolved() or other.kind == .unknown;
        if (is_undecided) return .maybe;
        if (other.kind != .reference) return .no;

        const argument = types.part_at(asked.argument(inference), 0);

        goal.arguments = types.single(&.{ .kind = .tuple }, argument);
    }

    return .{ .goal = goal };
}

fn types_of(definition: RustView) Direct {
    assert(definition.index() > 0);
    assert(parts_max <= rust_lower.collected_max);

    const generics = rust_lower.parameters_of(definition) orelse return .yes;
    var parameters: rust_lower.Parameters = .of(generics);
    var parts: u64 = 0;

    for (0..parts_max) |index| {
        const parameter = parameters.next() orelse break;
        if (parameter.kind() != .type_param) continue;

        parts |= @as(u64, 1) << @intCast(index);
    }

    return if (parts == 0) .yes else .{ .parts = parts };
}

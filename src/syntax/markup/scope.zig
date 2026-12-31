const std = @import("std");
const assert = std.debug.assert;
const Bits = @import("bits.zig").Bits;
const Guard = @import("decisions.zig").Guard;
const Reference = @import("values.zig").Reference;
const Sequence = terms_module.Sequence;
const Span = @import("../../stdx.zig").bounded.Span;
const Term = terms_module.Term;
const Terms = terms_module.Terms;
const fold = terms_module.fold;
const joined = terms_module.joined;
const terms_module = @import("terms.zig");

pub const Pass = enum {
    first,
    middle,
    last,
};

pub const Scope = struct {
    assigned: [assigned_count_max][]const u8,
    assigned_count: u32,
    binding_count: u32,
    bindings: [binding_count_max]Binding,
    loop_count: u32,
    loops: [loop_count_max]Loop,
    source: []const u8,
    terms: Terms,

    const Binding = struct {
        name: []const u8,
        term: Term,
        upward: bool,
    };

    const Loop = struct {
        length: Reference,
        pass: Pass,
        path: u64,
        sequence: Sequence,

        fn guard_slots(loop: *Loop) [3]?*Guard {
            const sequence = loop.sequence.guard_slots();

            return .{ loop.length.guard_slot(), sequence[0], sequence[1] };
        }
    };

    pub const Mark = struct {
        assigned: u32,
        binding: u32,
    };

    pub fn reset(scope: *Scope, source: []const u8) void {
        assert(source.len <= std.math.maxInt(u32));

        scope.assigned_count = 0;
        scope.binding_count = 0;
        scope.loop_count = 0;
        scope.source = source;
        scope.terms.values.reset();

        assert(scope.terms.values.value_count > 0);
    }

    pub fn bind(scope: *Scope, name: []const u8, term: Term) void {
        assert(name.len > 0);
        assert(scope.binding_count <= binding_count_max);

        scope.binding_push(&.{ .name = name, .term = term, .upward = false });
    }

    pub fn bind_upward(scope: *Scope, name: []const u8, term: Term) void {
        assert(name.len > 0);
        assert(scope.binding_count <= binding_count_max);

        scope.binding_push(&.{ .name = name, .term = term, .upward = true });
    }

    pub fn bind_unknown(scope: *Scope, name: []const u8, site: u32) void {
        assert(name.len > 0);
        assert(site <= scope.source.len);

        scope.bind(name, .of(scope.unknown(name, site)));
    }

    pub fn mark(scope: *const Scope) Mark {
        assert(scope.assigned_count <= assigned_count_max);
        assert(scope.binding_count <= binding_count_max);

        return .{ .assigned = scope.assigned_count, .binding = scope.binding_count };
    }

    pub fn part_end(scope: *Scope, entry: *const Mark) void {
        assert(entry.binding <= scope.binding_count);
        assert(entry.assigned <= scope.assigned_count);

        for (scope.bindings[entry.binding..scope.binding_count]) |*binding| {
            scope.assign(binding.name, entry.assigned);
        }

        scope.binding_count = entry.binding;
    }

    pub fn parts_merge(scope: *Scope, entry: *const Mark, site: u32) void {
        assert(entry.binding == scope.binding_count);
        assert(entry.assigned <= scope.assigned_count);
        assert(site <= scope.source.len);

        for (scope.assigned[entry.assigned..scope.assigned_count]) |name| {
            scope.bind_unknown(name, site);
        }

        scope.assigned_count = entry.assigned;
    }

    pub fn layer_end(scope: *Scope, entry: *const Mark, site: u32) void {
        assert(entry.binding <= scope.binding_count);
        assert(entry.assigned <= scope.assigned_count);
        assert(site <= scope.source.len);

        for (scope.bindings[entry.binding..scope.binding_count]) |*binding| {
            if (!binding.upward) continue;
            if (scope.lookup(binding.name, entry.binding) == null) continue;

            scope.assign(binding.name, entry.assigned);
        }

        scope.binding_count = entry.binding;
        scope.parts_merge(entry, site);
    }

    pub fn loop_push(scope: *Scope, sequence: *const Sequence, site: u32) ?u16 {
        assert(site < scope.source.len);

        if (scope.loop_count == loop_count_max) {
            scope.terms.values.decisions.exhausted = true;

            return null;
        }

        const position: u16 = @intCast(scope.loop_count);

        scope.loops[position] = .{
            .length = scope.terms.extent_length(sequence),
            .pass = .first,
            .path = joined(.{ .seed = scope.path(), .value = site }),
            .sequence = sequence.*,
        };
        scope.loop_count += 1;

        assert(position < scope.loop_count);

        return position;
    }

    pub fn loop_pop(scope: *Scope) void {
        assert(scope.loop_count > 0);

        scope.loop_count -= 1;

        assert(scope.loop_count < loop_count_max);
    }

    pub fn loop_enter(scope: *Scope, pass: Pass) Guard {
        assert(scope.loop_count > 0);

        const values = &scope.terms.values;
        const loop = &scope.loops[scope.loop_count - 1];

        loop.pass = pass;

        return switch (pass) {
            .first => values.truthy(&loop.sequence.extent),
            .middle => values.order(&loop.length, &.{ .inclusive = false, .value = 3 }).above,
            .last => values.order(&loop.length, &.{ .inclusive = false, .value = 2 }).above,
        };
    }

    pub fn loop_item(scope: *Scope, reversed: bool) Term {
        assert(scope.loop_count > 0);

        const position = scope.loop_count - 1;
        const loop = &scope.loops[position];
        var held = terms_module.item_of(&loop.sequence, switch (loop.pass) {
            .first => if (reversed) "last" else "first",
            .middle => "middle",
            .last => if (reversed) "first" else "last",
        });

        if (loop.pass == .middle) {
            for (scope.loops[0..position]) |*outer| {
                const same = outer.sequence.itself.identity == loop.sequence.itself.identity;

                if (same) held.sequence.itself.identity +%= 1;
            }
        }

        held.sequence.itself.varying = true;
        held.sequence.extent = held.sequence.itself;

        return held;
    }

    pub fn in_loop(scope: *const Scope) bool {
        assert(scope.loop_count <= loop_count_max);

        return scope.loop_count > 0;
    }

    pub fn is_bound(scope: *const Scope, name: []const u8) bool {
        assert(name.len > 0);

        return scope.lookup(name, scope.binding_count) != null;
    }

    pub fn guards_forward(scope: *Scope) void {
        const decisions = &scope.terms.values.decisions;

        for (scope.bindings[0..scope.binding_count]) |*binding| {
            var guards = binding.term.guard_slots();

            for (&guards) |slot| {
                if (slot) |guard| guard.* = decisions.forward(guard.*);
            }
        }

        for (scope.loops[0..scope.loop_count]) |*loop| {
            var guards = loop.guard_slots();

            for (&guards) |slot| {
                if (slot) |guard| guard.* = decisions.forward(guard.*);
            }
        }
    }

    pub fn guards_mark(scope: *Scope) void {
        const decisions = &scope.terms.values.decisions;

        for (scope.bindings[0..scope.binding_count]) |*binding| {
            var guards = binding.term.guard_slots();

            for (&guards) |slot| {
                if (slot) |guard| decisions.mark(guard.*);
            }
        }

        for (scope.loops[0..scope.loop_count]) |*loop| {
            var guards = loop.guard_slots();

            for (&guards) |slot| {
                if (slot) |guard| decisions.mark(guard.*);
            }
        }
    }

    pub fn path(scope: *const Scope) u64 {
        if (scope.loop_count == 0) return path_root;

        const loop = &scope.loops[scope.loop_count - 1];

        assert(scope.loop_count <= loop_count_max);

        return joined(.{ .seed = loop.path, .value = @backingInt(loop.pass) });
    }

    pub fn unknown(scope: *const Scope, label: []const u8, site: u32) Reference {
        assert(label.len > 0);
        assert(site <= scope.source.len);

        return .{
            .identity = joined(.{
                .seed = joined(.{ .seed = fold(20, label), .value = site }),
                .value = scope.path(),
            }),
            .varying = scope.in_loop(),
        };
    }

    pub fn condition(scope: *Scope, span: Span) Guard {
        assert(span.end() <= scope.source.len);

        var parser: Parser = .{
            .bits = .init(scope.source, span, .smart),
            .operand_count = 0,
            .operands = undefined,
            .operator_count = 0,
            .operators = undefined,
            .scope = scope,
        };

        if (parser.run()) |term| return scope.terms.truthy(&term);

        const text = span.text(scope.source);
        const held = scope.unknown(if (text.len > 0) text else "empty", 0);

        return scope.terms.truthy(&.of(held));
    }

    pub fn expression(scope: *Scope, text: []const u8) Term {
        assert(text.len <= scope.source.len);

        const primary_end = operand_end(text, 0);
        var held = scope.operand(text[0..primary_end]);
        var position = primary_end;

        for (0..text.len) |_| {
            if (position >= text.len) break;
            if (text[position] != '|') return scope.unparsed(text);

            const name_start = position + 1;
            const name_end = word_end(text, name_start);

            if (name_end == name_start) return scope.unparsed(text);

            position = name_end;

            const colon = position < text.len and text[position] == ':';

            if (!colon) {
                const plain = scope.terms.filtered(&.{
                    .argument = null,
                    .name = text[name_start..name_end],
                    .term = &held,
                });

                held = plain;

                continue;
            }

            const argument_end = operand_end(text, position + 1);

            if (argument_end == position + 1) return scope.unparsed(text);

            const argument = scope.operand(text[position + 1 .. argument_end]);

            const next = scope.terms.filtered(&.{
                .argument = &argument,
                .name = text[name_start..name_end],
                .term = &held,
            });

            held = next;
            position = argument_end;
        }

        return held;
    }

    fn assign(scope: *Scope, name: []const u8, first: u32) void {
        assert(name.len > 0);
        assert(first <= scope.assigned_count);

        for (scope.assigned[first..scope.assigned_count]) |held| {
            if (std.mem.eql(u8, held, name)) return;
        }

        if (scope.assigned_count == assigned_count_max) {
            scope.terms.values.decisions.exhausted = true;

            return;
        }

        scope.assigned[scope.assigned_count] = name;
        scope.assigned_count += 1;
    }

    fn binding_push(scope: *Scope, binding: *const Binding) void {
        assert(binding.name.len > 0);

        if (scope.binding_count == binding_count_max) {
            scope.terms.values.decisions.exhausted = true;

            return;
        }

        scope.bindings[scope.binding_count] = binding.*;
        scope.binding_count += 1;

        assert(scope.binding_count <= binding_count_max);
    }

    fn lookup(scope: *const Scope, name: []const u8, count: u32) ?u32 {
        assert(count <= scope.binding_count);
        assert(name.len > 0);

        var position = count;

        for (0..count) |_| {
            position -= 1;

            if (!std.mem.eql(u8, scope.bindings[position].name, name)) continue;

            assert(position < count);

            return position;
        }

        return null;
    }

    fn loop_attribute(scope: *Scope, position: u16, name: []const u8) ?Term {
        assert(position < scope.loop_count);
        assert(name.len > 0);

        const attribute = std.meta.stringToEnum(LoopAttribute, name) orelse return null;
        const loop = &scope.loops[position];
        const base: terms_module.Linear = .{ .base = loop.length, .positional = true };
        const single = loop.pass == .first;
        const index: ?terms_module.Linear.Index = if (loop.pass == .middle) .{
            .length = loop.length,
            .path = loop.path,
            .sign = 1,
        } else null;

        switch (attribute) {
            .counter, .counter0 => {
                const shift: f64 = if (attribute == .counter) 1 else 0;

                if (single) return .number(shift);

                if (index) |held| return .{ .linear = .{ .index = held, .offset = shift } };

                var term = base;

                term.offset = shift - 1;

                return .{ .linear = term };
            },
            .first => return scope.loop_flag(loop, name, if (single) .always else .never),
            .last => return scope.loop_flag(loop, name, switch (loop.pass) {
                .first => scope.terms.values.equal(&loop.length, &.{ .number = 1 }),
                .middle => .never,
                .last => .always,
            }),
            .length => return .{ .linear = .{ .base = loop.length } },
            .parentloop => {
                if (position == 0) return null;
                return .{ .loop = position - 1 };
            },
            .revcounter, .revcounter0 => {
                const shift: f64 = if (attribute == .revcounter) 0 else -1;

                if (loop.pass == .last) return .number(shift + 1);

                var term = base;

                term.offset = shift;
                term.index = index;

                if (term.index) |*held| held.sign = -1;

                return .{ .linear = term };
            },
        }
    }

    fn loop_flag(scope: *Scope, loop: *const Loop, name: []const u8, guard: Guard) Term {
        assert(scope.loop_count > 0);
        assert(name.len > 0);

        return .{ .truth = .{
            .guard = guard,
            .identity = fold(joined(.{ .seed = loop.path, .value = @backingInt(loop.pass) }), name),
        } };
    }

    fn operand(scope: *Scope, text: []const u8) Term {
        assert(text.len <= scope.source.len);

        if (text.len == 0) return scope.unparsed("empty");
        if (literal_of(text)) |literal| return .{ .literal = literal };
        if (std.mem.startsWith(u8, text, "_(")) return scope.unparsed(text);

        var parts = std.mem.splitScalar(u8, text, '.');
        const name = parts.first();

        if (name.len == 0) return scope.unparsed(text);

        var held: Term = if (scope.lookup(name, scope.binding_count)) |position|
            scope.bindings[position].term
        else
            .of(.{ .identity = fold(21, name) });

        for (0..text.len) |_| {
            const part = parts.next() orelse break;

            if (part.len == 0) return scope.unparsed(text);

            if (held == .loop) {
                if (scope.loop_attribute(held.loop, part)) |attribute| {
                    held = attribute;

                    continue;
                }
            }

            const next = scope.terms.segment(&held, part);

            held = next;
        }

        return held;
    }

    fn unparsed(scope: *const Scope, text: []const u8) Term {
        assert(text.len <= scope.source.len);

        return .of(scope.unknown(if (text.len > 0) text else "empty", 0));
    }
};

const LoopAttribute = enum {
    counter,
    counter0,
    first,
    last,
    length,
    parentloop,
    revcounter,
    revcounter0,
};

const Operator = enum {
    @"or",
    @"and",
    not,
    in,
    not_in,
    is,
    is_not,
    equal,
    unequal,
    greater,
    greater_equal,
    less,
    less_equal,

    fn power(operator: Operator) u32 {
        return switch (operator) {
            .@"or" => 6,
            .@"and" => 7,
            .not => 8,
            .in, .not_in => 9,
            else => 10,
        };
    }
};

const Parser = struct {
    bits: Bits,
    operand_count: u32,
    operands: [operand_count_max]Term,
    operator_count: u32,
    operators: [operand_count_max]Operator,
    scope: *Scope,

    fn run(parser: *Parser) ?Term {
        assert(parser.operand_count == 0);
        assert(parser.operator_count == 0);

        var operand_next = true;

        for (parser.bits.position..parser.bits.end + 1) |_| {
            const span = parser.bits.next() orelse break;
            const text = span.text(parser.scope.source);
            const operator = parser.operator_of(text);

            if (operand_next) {
                if (operator) |held| {
                    if (held != .not) return null;
                    if (!parser.operator_push(.not)) return null;

                    continue;
                }

                if (parser.operand_count == operand_count_max) return null;

                parser.operands[parser.operand_count] = parser.scope.expression(text);
                parser.operand_count += 1;
                operand_next = false;

                continue;
            }

            const held = operator orelse return null;

            if (held == .not) return null;

            parser.reduce(held.power());

            if (!parser.operator_push(held)) return null;

            operand_next = true;
        }

        if (operand_next) return null;

        parser.reduce(0);

        assert(parser.operand_count == 1);
        assert(parser.operator_count == 0);

        return parser.operands[0];
    }

    fn operator_of(parser: *Parser, text: []const u8) ?Operator {
        assert(text.len > 0);

        const held = operators.get(text) orelse return null;
        const paired = held == .is or held == .not;

        if (!paired) return held;

        var ahead = parser.bits;
        const following = ahead.next() orelse return held;
        const next = operators.get(following.text(parser.scope.source)) orelse return held;
        const is_not = held == .is and next == .not;

        if (is_not) {
            parser.bits = ahead;

            return .is_not;
        }

        const not_in = held == .not and next == .in;

        if (not_in) {
            parser.bits = ahead;

            return .not_in;
        }

        return held;
    }

    fn operator_push(parser: *Parser, operator: Operator) bool {
        assert(parser.operator_count <= operand_count_max);

        if (parser.operator_count == operand_count_max) return false;

        parser.operators[parser.operator_count] = operator;
        parser.operator_count += 1;

        return true;
    }

    fn reduce(parser: *Parser, power: u32) void {
        assert(parser.operand_count > 0);

        for (0..operand_count_max) |_| {
            if (parser.operator_count == 0) break;

            const operator = parser.operators[parser.operator_count - 1];

            if (operator.power() < power) break;

            parser.operator_count -= 1;

            if (operator != .not) {
                assert(parser.operand_count > 1);

                parser.operand_count -= 1;
            }

            const position = parser.operand_count - 1;
            const guard = parser.applied(operator, position);

            parser.operands[position] = .{ .truth = .{
                .guard = guard,
                .identity = parser.scope.unknown("applied", parser.bits.position).identity,
            } };
        }
    }

    fn applied(parser: *Parser, operator: Operator, position: u32) Guard {
        assert(position < operand_count_max);

        const terms = &parser.scope.terms;
        const left = &parser.operands[position];

        if (operator == .not) return terms.negated(terms.truthy(left));

        const right = &parser.operands[position + 1];
        const pair: terms_module.Pair = .{ .left = left, .right = right };
        const swapped: terms_module.Pair = .{ .left = right, .right = left };
        const decisions = &terms.values.decisions;

        return switch (operator) {
            .@"and" => decisions.both(.{ terms.truthy(left), terms.truthy(right) }),
            .equal => terms.compare(.equal, &pair),
            .greater => terms.compare(.less, &swapped),
            .greater_equal => terms.compare(.less_equal, &swapped),
            .in => terms.contained(&pair),
            .is => terms.identical(&pair),
            .is_not => terms.negated(terms.identical(&pair)),
            .less => terms.compare(.less, &pair),
            .less_equal => terms.compare(.less_equal, &pair),
            .not => unreachable,
            .not_in => terms.negated(terms.contained(&pair)),
            .@"or" => decisions.either(.{ terms.truthy(left), terms.truthy(right) }),
            .unequal => terms.negated(terms.compare(.equal, &pair)),
        };
    }
};

const operators = std.StaticStringMap(Operator).initComptime(.{
    .{ "!=", Operator.unequal },
    .{ "<", Operator.less },
    .{ "<=", Operator.less_equal },
    .{ "==", Operator.equal },
    .{ ">", Operator.greater },
    .{ ">=", Operator.greater_equal },
    .{ "and", Operator.@"and" },
    .{ "in", Operator.in },
    .{ "is", Operator.is },
    .{ "not", Operator.not },
    .{ "or", Operator.@"or" },
});

const assigned_count_max: u32 = 1 << 9;
const binding_count_max: u32 = 1 << 10;
const loop_count_max: u32 = 1 << 7;
const operand_count_max: u32 = 1 << 6;
const path_root: u64 = 1;
const number_length_max: u32 = 64;

fn literal_of(text: []const u8) ?@import("values.zig").Literal {
    assert(text.len > 0);

    if (std.mem.eql(u8, text, "None")) return .none;
    if (std.mem.eql(u8, text, "True")) return .{ .number = 1 };
    if (std.mem.eql(u8, text, "False")) return .{ .number = 0 };

    const quoted = text[0] == '"' or text[0] == '\'';

    if (quoted) {
        if (text.len < 2) return null;
        if (text[text.len - 1] != text[0]) return null;

        const body = text[1 .. text.len - 1];

        return .{ .text = .{
            .empty = body.len == 0,
            .hash = text_hash(body, text[0]),
            .leading = is_leading_slice(body),
            .number = number_of(body),
        } };
    }

    return .{ .number = number_of(text) orelse return null };
}

fn text_hash(body: []const u8, quote: u8) u64 {
    assert(quote == '"' or quote == '\'');
    assert(body.len <= std.math.maxInt(u32));

    var held = std.hash.Fnv1a_64.init();
    var escaped = false;

    for (body) |byte| {
        if (escaped) {
            escaped = false;

            const literal = byte != quote and byte != '\\';
            if (literal) held.update("\\");
        } else if (byte == '\\') {
            escaped = true;

            continue;
        } else {}

        held.update(&.{byte});
    }

    if (escaped) held.update("\\");

    return held.final();
}

fn number_of(text: []const u8) ?f64 {
    if (text.len == 0) return null;

    const signed = text[0] == '-' or text[0] == '+';
    const digits = if (signed) text[1..] else text;

    if (digits.len == 0) return null;
    if (digits.len > number_length_max) return null;

    for (digits) |byte| {
        const numeric = std.ascii.isDigit(byte) or byte == '.' or byte == 'e';

        if (!numeric) return null;
    }

    if (digits[digits.len - 1] == '.') return null;
    if (digits[0] == 'e') return null;

    const held = std.fmt.parseFloat(f64, text) catch |err| switch (err) {
        error.InvalidCharacter => return null,
    };

    if (!std.math.isFinite(held)) return null;

    return held;
}

fn is_leading_slice(body: []const u8) bool {
    if (body.len < 2) return false;
    if (body[0] != ':') return false;

    for (body[1..]) |byte| {
        if (!std.ascii.isDigit(byte)) return false;
    }

    return std.mem.findNone(u8, body[1..], "0") != null;
}

fn operand_end(text: []const u8, start: usize) usize {
    assert(start <= text.len);

    var position = start;

    if (std.mem.startsWith(u8, text[start..], "_(")) position += 2;

    const quoted = position < text.len and (text[position] == '"' or text[position] == '\'');

    if (quoted) {
        const quote = text[position];
        var escaped = false;

        for (text[position + 1 ..], position + 1..) |byte, index| {
            if (escaped) {
                escaped = false;

                continue;
            }

            if (byte == '\\') escaped = true;

            if (byte == quote) {
                position = index + 1;

                break;
            }
        } else return text.len;

        if (position == start) return text.len;

        const translated = start + 1 < text.len and text[start] == '_' and position < text.len;
        if (translated) position += 1;

        assert(position > start);

        return position;
    }

    for (text[start..], start..) |byte, index| {
        const divides = byte == '|' or byte == ':';
        if (divides) return index;
    }

    return text.len;
}

fn word_end(text: []const u8, start: usize) usize {
    assert(start <= text.len);

    for (text[start..], start..) |byte, index| {
        const word = std.ascii.isAlphanumeric(byte) or byte == '_' or byte >= 0x80;

        if (!word) return index;
    }

    return text.len;
}

test "conditions relate as their values do" {
    const gpa = std.testing.allocator;
    const scope = try gpa.create(Scope);
    defer gpa.destroy(scope);

    for (checked) |case| {
        const source = try std.mem.concat(gpa, u8, &.{ case.left, ";", case.right });
        defer gpa.free(source);

        const divide: u32 = @intCast(case.left.len);
        const stop: u32 = @intCast(source.len);

        scope.reset(source);

        const left = scope.condition(.between(.{ .start = 0, .stop = divide }));
        const right = scope.condition(.between(.{ .start = divide + 1, .stop = stop }));
        const decisions = &scope.terms.values.decisions;
        const overlaps = decisions.overlap(.{ left, right });
        const covered = decisions.covers(.{ .drop = right, .of = left });
        const covers = decisions.covers(.{ .drop = left, .of = right });
        const complete = decisions.either(.{ left, right }) == .always;
        errdefer std.debug.print("{s}\n", .{source});

        switch (case.relation) {
            .disjoint => {
                try std.testing.expect(!overlaps);
                try std.testing.expect(!complete);
            },
            .free => {
                try std.testing.expect(overlaps);
                try std.testing.expect(!covered);
                try std.testing.expect(!covers);
                try std.testing.expect(!complete);
            },
            .implied => {
                try std.testing.expect(covered);
                try std.testing.expect(!covers);
            },
            .opposite => {
                try std.testing.expect(!overlaps);
                try std.testing.expect(complete);
            },
            .same => try std.testing.expectEqual(left, right),
        }
    }
}

const Checked = struct {
    left: []const u8,
    relation: enum { same, opposite, disjoint, implied, free },
    right: []const u8,
};

const checked = [_]Checked{
    .{ .left = "a", .relation = .same, .right = "a" },
    .{ .left = "a", .relation = .opposite, .right = "not a" },
    .{ .left = "a", .relation = .free, .right = "b" },
    .{ .left = "a and b", .relation = .same, .right = "b and a" },
    .{ .left = "a and b", .relation = .implied, .right = "a" },
    .{ .left = "a or b and c", .relation = .same, .right = "b and c or a" },
    .{ .left = "not a == b", .relation = .same, .right = "a != b" },
    .{ .left = "a < b", .relation = .opposite, .right = "a >= b" },
    .{ .left = "a < b", .relation = .same, .right = "b > a" },
    .{ .left = "s == 'a'", .relation = .disjoint, .right = "s == \"b\"" },
    .{ .left = "s == 'a'", .relation = .same, .right = "\"a\" == s" },
    .{ .left = "s == 'a\\'b'", .relation = .same, .right = "s == \"a'b\"" },
    .{ .left = "s == 1", .relation = .same, .right = "s == 1.0" },
    .{ .left = "s == 1", .relation = .same, .right = "s == True" },
    .{ .left = "s == 0", .relation = .same, .right = "s == False" },
    .{ .left = "s == 0", .relation = .disjoint, .right = "s == None" },
    .{ .left = "s == 1", .relation = .disjoint, .right = "s == '1'" },
    .{ .left = "s == 1", .relation = .disjoint, .right = "s == 2" },
    .{ .left = "s == 1", .relation = .disjoint, .right = "s == 1.5" },
    .{ .left = "s == 1", .relation = .disjoint, .right = "s == False" },
    .{ .left = "s == 2", .relation = .disjoint, .right = "s == True" },
    .{ .left = "s == True", .relation = .disjoint, .right = "s == False" },
    .{ .left = "s == True", .relation = .disjoint, .right = "s == None" },
    .{ .left = "s == 1", .relation = .implied, .right = "s" },
    .{ .left = "s is None", .relation = .same, .right = "s == None" },
    .{ .left = "s is True", .relation = .implied, .right = "s == True" },
    .{ .left = "s in l", .relation = .implied, .right = "l" },
    .{ .left = "s in l", .relation = .opposite, .right = "s not in l" },
    .{ .left = "l|length", .relation = .same, .right = "l" },
    .{ .left = "l.count > 0", .relation = .same, .right = "l" },
    .{ .left = "l.exists", .relation = .same, .right = "l" },
    .{ .left = "l|length > 1", .relation = .opposite, .right = "l|length <= 1" },
    .{ .left = "l|length > 1", .relation = .same, .right = "l|length >= 2" },
    .{ .left = "l|length == 0", .relation = .opposite, .right = "l" },
    .{ .left = "l|dictsort:'a'", .relation = .same, .right = "l" },
    .{ .left = "l|slice:':3'", .relation = .same, .right = "l" },
    .{ .left = "l|slice:'1:'", .relation = .free, .right = "l" },
    .{ .left = "l|length|add:'-1' > 0", .relation = .same, .right = "l|length > 1" },
    .{ .left = "a|default:'x'", .relation = .same, .right = "'x'" },
    .{ .left = "a|default:b", .relation = .same, .right = "a or b" },
    .{ .left = "9|divisibleby:3", .relation = .same, .right = "True" },
    .{ .left = "9|divisibleby:2", .relation = .same, .right = "False" },
    .{ .left = "a|upper", .relation = .free, .right = "a" },
    .{ .left = "a|f:b", .relation = .free, .right = "a|f:c" },
    .{ .left = "a > 2", .relation = .disjoint, .right = "a < 1" },
    .{ .left = "a > 2", .relation = .implied, .right = "a" },
    .{ .left = "a.b", .relation = .free, .right = "a.c" },
    .{ .left = "a.0", .relation = .same, .right = "a|first" },
};

const Placed = struct {
    condition: []const u8,
    held: [3]?bool,
};

const placed = [_]Placed{
    .{ .condition = "forloop.first", .held = .{ true, false, false } },
    .{ .condition = "not forloop.last", .held = .{ null, true, false } },
    .{ .condition = "forloop.counter == 1", .held = .{ true, false, false } },
    .{ .condition = "forloop.counter0", .held = .{ false, true, true } },
    .{ .condition = "forloop.counter == l|length", .held = .{ null, false, true } },
    .{ .condition = "forloop.counter0 == l|length|add:'-1'", .held = .{ null, false, true } },
    .{ .condition = "forloop.revcounter == 1", .held = .{ null, false, true } },
    .{ .condition = "forloop.revcounter0 == 0", .held = .{ null, false, true } },
    .{ .condition = "forloop.counter > 1", .held = .{ false, true, true } },
    .{ .condition = "forloop.counter < l|length", .held = .{ null, true, false } },
    .{ .condition = "forloop.counter == 2", .held = .{ false, null, null } },
    .{ .condition = "forloop.counter == m|length", .held = .{ null, null, null } },
    .{ .condition = "forloop.counter|divisibleby:3", .held = .{ false, null, null } },
    .{ .condition = "forloop.counter0|divisibleby:3", .held = .{ true, null, null } },
    .{ .condition = "forloop.length == l|length", .held = .{ true, true, true } },
};

test "loop positions hold for the passes that decide them" {
    const gpa = std.testing.allocator;
    const scope = try gpa.create(Scope);
    defer gpa.destroy(scope);

    for (placed) |case| {
        scope.reset(case.condition);

        const list: Sequence = .of(.{ .identity = fold(21, "l") });
        const position = scope.loop_push(&list, 0).?;

        scope.bind("forloop", .{ .loop = position });

        for (std.enums.values(Pass), case.held) |pass, wanted| {
            const reached = scope.loop_enter(pass);
            const held = scope.condition(.{
                .length = @intCast(case.condition.len),
                .offset = 0,
            });

            const decisions = &scope.terms.values.decisions;
            const taken = decisions.overlap(.{ reached, held });
            const skipped = !decisions.covers(.{ .drop = held, .of = reached });
            errdefer std.debug.print("{s} {t}\n", .{ case.condition, pass });

            try std.testing.expectEqual(wanted orelse true, taken);
            try std.testing.expectEqual(!(wanted orelse false), skipped);
        }
    }
}

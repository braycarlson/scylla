const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Token = @import("../token.zig");
const is_closer = @import("delimiter.zig").is_closer;
const is_opener = @import("delimiter.zig").is_opener;
const name_hash = std.hash.Fnv1a_32.hash;
const scan = @import("../../text.zig").scan;

const Asked = struct {
    left: u32,
    name: Name,
};

pub const Declares = enum {
    nothing,
    type,
    value,

    fn at(raw: []const Kind, position: u32) Declares {
        assert(position > 0);
        assert(position < raw.len);

        return switch (raw[position - 1]) {
            .const_keyword => if (raw[position -| 2] == .star) .nothing else .value,
            .enum_keyword,
            .mod_keyword,
            .struct_keyword,
            .trait_keyword,
            .type_keyword,
            .union_keyword,
            => .type,
            .fn_keyword, .static_keyword => .value,
            else => .nothing,
        };
    }
};

const Form = enum {
    call,
    definition,
    forwarding,
    munching,
};

const Groups = struct {
    count: u32 = 0,
    depth: u8 = 0,
    repeats: [groups_max]bool = undefined,

    fn close(groups: *Groups) void {
        assert(groups.count <= groups_max);
        assert(groups.depth <= groups.count);

        if (groups.count == 0) return;

        groups.count -= 1;
        groups.depth -= @intFromBool(!groups.repeats[groups.count]);
    }

    fn is_repeated(groups: *const Groups) bool {
        assert(groups.count <= groups_max);

        return groups.count > 0 and groups.repeats[groups.count - 1];
    }

    fn open(groups: *Groups, repeats: bool) bool {
        assert(groups.count <= groups_max);
        assert(groups.depth <= groups.count);

        if (groups.count == groups_max) return false;

        groups.repeats[groups.count] = repeats;
        groups.count += 1;
        groups.depth += @intFromBool(!repeats);

        return true;
    }
};

pub const Name = struct {
    declares: Declares,
    is_input: bool,
    place: Place,
    position: u32,
};

pub const Names = struct {
    asked: ?Asked = null,
    form: Form,
    groups: Groups = .{},
    position: u32 = 1,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    variable_count: u32 = 0,
    variables: [variables_max]Variable = undefined,

    pub fn next(names: *Names) ?Name {
        assert(names.position > 0);
        assert(names.raw.len == names.tokens.len);

        if (names.asked) |*asked| {
            if (names.variable_named(asked)) |name| return name;

            names.asked = null;
        }

        for (names.position..names.raw.len) |held| {
            const position: u32 = @intCast(held);
            const kind = names.raw[position];

            names.position = position + 1;

            if (is_opener(kind)) {
                const repeats = names.form != .call and names.raw[position - 1] == .dollar;
                if (!names.groups.open(repeats)) return null;
            } else if (is_closer(kind)) {
                names.groups.close();
            } else if (names.form == .call) {
                if (names.tokens[position].kind != .identifier) continue;

                return .{
                    .declares = .at(names.raw, position),
                    .is_input = false,
                    .place = names.place_at(position),
                    .position = position,
                };
            } else {
                if (names.declared_at(position)) |name| return name;
            }
        }

        return null;
    }

    pub fn of_call(source: []const u8, tokens: []const Token, raw: []const Kind) Names {
        assert(tokens.len == raw.len);
        assert(tokens.len > 0);

        return .{ .form = .call, .raw = raw, .source = source, .tokens = tokens };
    }

    pub fn of_definition(
        tokens: []const Token,
        raw: []const Kind,
        options: *const struct { name: []const u8, source: []const u8 },
    ) Names {
        assert(options.name.len > 0);
        assert(options.source.len > 0);
        assert(tokens.len == raw.len);

        var is_munching = raw[0] == .macro_keyword;
        var is_recursive = is_munching;

        for (raw[0 .. raw.len - 1], raw[1..], 0..) |kind, after, position| {
            if (kind == .at) is_munching = true;
            if (kind != .identifier) continue;

            const text = tokens[position].text(options.source);
            const is_called = after == .bang and std.mem.eql(u8, text, options.name);

            if (is_called) is_recursive = true;
            if (std.mem.eql(u8, text, "tt")) is_munching = true;
        }

        const repeats: Form = if (is_munching) .munching else .forwarding;

        return .{
            .form = if (is_recursive) repeats else .definition,
            .raw = raw,
            .source = options.source,
            .tokens = tokens,
        };
    }

    fn after_of(names: *const Names, position: u32) Kind {
        const raw = names.raw;

        assert(raw[position] == .dollar);
        assert(position + 4 < raw.len);

        const kind = raw[position + 4];
        const is_repeated = is_closer(kind) and names.groups.is_repeated();
        return if (is_repeated) .dollar else group_kind(kind);
    }

    fn before_of(names: *const Names, position: u32) Kind {
        const raw = names.raw;

        assert(raw[position] == .dollar);
        assert(position > 1);

        const kind = raw[position - 1];

        if (is_opener(kind)) return if (names.groups.is_repeated()) .dollar else .paren_open;
        if (is_closer(kind)) return .dollar;

        return switch (kind) {
            .identifier => if (raw[position - 2] == .colon) .dollar else kind,
            .plus, .question, .star => .dollar,
            else => kind,
        };
    }

    fn declared_at(names: *Names, position: u32) ?Name {
        const raw = names.raw;

        assert(names.form != .call);
        assert(position < raw.len);

        if (raw[position] == .dollar) names.variable_push(position);

        const declares: Declares = .at(raw, position);
        if (declares == .nothing) return null;

        var name: Name = .{
            .declares = declares,
            .is_input = raw[position] == .dollar,
            .place = .any,
            .position = position,
        };

        if (!name.is_input) return if (raw[position] == .identifier) name else null;
        if (position + 1 == raw.len) return null;

        name.position += 1;
        if (names.form == .munching) return name;

        names.asked = .{ .left = @min(names.variable_count, variables_max), .name = name };

        return names.variable_named(&names.asked.?) orelse name;
    }

    fn label_of(names: *const Names, position: u32) u32 {
        const raw = names.raw;

        assert(position > 0);
        assert(position < raw.len);

        if (position < 3) return 0;
        if (raw[position - 1] != .colon) return 0;
        if (raw[position - 2] != .identifier) return 0;

        const is_fragment = names.form != .call and raw[position - 3] == .colon;
        return if (is_fragment) 0 else name_hash(names.tokens[position - 2].text(names.source));
    }

    fn place_at(names: *const Names, position: u32) Place {
        assert(names.form == .call);
        assert(position < names.raw.len);

        const is_last = position + 1 == names.raw.len;

        return .{
            .after = if (is_last) .paren_close else group_kind(names.raw[position + 1]),
            .before = group_kind(names.raw[position - 1]),
            .depth = names.groups.depth,
            .label = names.label_of(position),
        };
    }

    fn variable_named(names: *const Names, asked: *Asked) ?Name {
        assert(names.form == .definition or names.form == .forwarding);
        assert(asked.name.is_input);

        const count = @min(names.variable_count, variables_max);
        const text = names.tokens[asked.name.position].text(names.source);

        assert(asked.left <= count);

        for (0..asked.left) |_| {
            const index = names.variable_count - 1 - (count - asked.left);
            const variable = &names.variables[index % variables_max];
            const name = names.tokens[variable.position].text(names.source);

            asked.left -= 1;

            if (!std.mem.eql(u8, name, text)) continue;
            if (names.form == .definition) asked.left = 0;

            var found = asked.name;

            found.place = variable.place;

            return found;
        }

        return null;
    }

    fn variable_push(names: *Names, position: u32) void {
        const raw = names.raw;

        assert(raw[position] == .dollar);

        const is_whole = position > 1 and position + 4 < raw.len;
        if (!is_whole) return;
        if (raw[position + 2] != .colon) return;

        const fragment = names.tokens[position + 3].text(names.source);
        if (!scan.word_in(&.{ "ident", "tt" }, fragment)) return;

        names.variables[names.variable_count % variables_max] = .{
            .place = .{
                .after = names.after_of(position),
                .before = names.before_of(position),
                .depth = names.groups.depth -| 1,
                .label = names.label_of(position),
            },
            .position = position + 1,
        };
        names.variable_count += 1;
    }
};

pub const Place = struct {
    after: Kind,
    before: Kind,
    depth: u8,
    label: u32,

    pub const any: Place = .{ .after = .dollar, .before = .dollar, .depth = 0, .label = 0 };

    pub fn admits(place: *const Place, held: Place) bool {
        assert(place.after.is_token());
        assert(place.before.is_token());

        const is_after = place.after == .dollar or place.after == held.after;
        const is_before = place.before == .dollar or place.before == held.before;
        const is_deep = place.depth == 0 or place.depth == held.depth;
        const is_labeled = place.label == 0 or place.label == held.label;

        return is_after and is_before and is_deep and is_labeled;
    }
};

const Variable = struct {
    place: Place,
    position: u32,
};

const groups_max: u32 = 64;
const variables_max: u32 = 32;

fn group_kind(kind: Kind) Kind {
    assert(kind.is_token());

    if (is_closer(kind)) return .paren_close;
    return if (is_opener(kind)) .paren_open else kind;
}

const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const token = @import("token.zig");

pub const ActionKind = enum(u8) {
    arguments_collect,
    arguments_keywords,
    barry_token,
    comparison,
    composite,
    comprehension,
    constant_string,
    conversion,
    dummy,
    format_specification,
    formatted_value,
    imaginary,
    import_from,
    joined_string,
    keyword,
    name_join,
    node,
    nothing,
    pair,
    pattern_or,
    raise_arguments,
    raise_comma,
    raise_dictionary_key,
    raise_from,
    raise_generator,
    raise_indentation,
    raise_known,
    raise_last,
    raise_legacy,
    raise_next,
    raise_noteq,
    raise_target,
    raise_type_parameter,
    real,
    register,
    sequence_back,
    sequence_front,
    sequence_join,
    singleton,
    strings,
    template_string,
    token_constant,
};

pub const ArgumentKind = enum(u8) {
    none,
    expression_name,
    line,
    text,
};

pub const ItemKind = enum(u8) {
    and_name,
    and_rule,
    and_soft,
    and_string,
    and_token,
    cut,
    name,
    not_name,
    not_rule,
    not_soft,
    not_string,
    not_token,
    number,
    optional_rule,
    optional_soft,
    optional_token,
    rule,
    soft,
    soft_any,
    string,
    token,
    token_forced,
};

pub const NodeKind = enum(u8) {
    none,
    arguments,
    attribute,
    await_expression,
    call,
    comparison,
    comprehension,
    conditional,
    constant_bytes,
    constant_ellipsis,
    constant_false,
    constant_none,
    constant_number,
    constant_string,
    constant_true,
    dictionary,
    dictionary_comprehension,
    dummy,
    generator,
    joined_string,
    keyword,
    keyword_unpacking,
    lambda,
    list,
    list_comprehension,
    name,
    named_expression,
    operation,
    other,
    pair,
    pair_in,
    sequence,
    set,
    set_comprehension,
    starred,
    subscript,
    template_string,
    token,
    tuple,
    yield_expression,
};

pub const RuleKind = enum(u8) {
    plain,
    loop_any,
    loop_some,
    recursive,
};

pub const SoftKeyword = enum(u8) {
    underscore,
    case,
    lazy,
    match,
    type,

    pub fn text_of(keyword: SoftKeyword) []const u8 {
        const text = if (keyword == .underscore) "_" else @tagName(keyword);

        assert(text.len > 0);

        return text;
    }
};

pub const Target = enum(u8) {
    star,
    delete,
    loop,

    pub const count: u32 = 3;
};

pub const Alternative = struct {
    end: u32,
    is_invalid: bool,
    item_count: u8,
    items: u32,
    register_count: u8,

    pub fn action(alternative: *const Alternative) u32 {
        const offset = alternative.items + @as(u32, alternative.item_count) * 2;

        assert(offset < alternative.end);

        return offset;
    }
};

pub const Pair = packed struct(u16) {
    low: u8,
    high: u8,
};

pub const Rule = struct {
    alternative_count: u8,
    alternatives: u32,
    flags: RuleFlags,
    kind: RuleKind,
};

pub const RuleFlags = packed struct(u8) {
    is_memo: bool,
    is_statement_loop: bool,
    is_quiet: bool,
    padding: u5,
};

const Header = extern struct {
    rule_count: u32,
    rule_file: u32,
    rule_fstring: u32,
    word_count: u32,
    message_count: u32,
    message_bytes: u32,
    vocabulary_bytes: u32,
    reserved: u32,
};

pub const alternatives_max: u32 = 14;
pub const items_max: u32 = 11;
pub const register_none: u8 = 0xff;
pub const registers_max: u32 = 11;
pub const rule_count: u32 = header.rule_count;
pub const rule_file: u16 = header.rule_file;
pub const rule_fstring: u16 = header.rule_fstring;
const body_none: u32 = std.math.maxInt(u32);
const message_offset: u32 = table_offset + version_count * rule_count * 4;
const table = @embedFile("grammar.bin");
const table_offset: u32 = @sizeOf(Header);
const text_offset: u32 = word_offset + header.word_count * 2;
const version_count: u32 = 7;
const vocabulary_offset: u32 = text_offset + header.message_bytes;
const word_offset: u32 = message_offset + (header.message_count + 1) * 4;

const header: Header = .{
    .rule_count = std.mem.readInt(u32, table[0..4], .little),
    .rule_file = std.mem.readInt(u32, table[4..8], .little),
    .rule_fstring = std.mem.readInt(u32, table[8..12], .little),
    .word_count = std.mem.readInt(u32, table[12..16], .little),
    .message_count = std.mem.readInt(u32, table[16..20], .little),
    .message_bytes = std.mem.readInt(u32, table[20..24], .little),
    .vocabulary_bytes = std.mem.readInt(u32, table[24..28], .little),
    .reserved = std.mem.readInt(u32, table[28..32], .little),
};

comptime {
    assert(table_offset == 32);
    assert(header.reserved == 0);
    assert(vocabulary_offset + header.vocabulary_bytes == table.len);
    assert(rule_file < rule_count);
    assert(rule_fstring < rule_count);
}

pub fn alternative_at(offset: u32) Alternative {
    assert(offset + 3 < header.word_count);

    const head: Pair = pair_at(offset);
    const register_count = word_at(offset + 1);
    const size = word_at(offset + 2);

    assert(head.low <= items_max);
    assert(register_count <= registers_max);

    return .{
        .end = offset + size,
        .is_invalid = head.high != 0,
        .item_count = head.low,
        .items = offset + 3,
        .register_count = @intCast(register_count),
    };
}

pub fn has_rule(rule: u16, version: PythonVersion) bool {
    assert(rule < rule_count);

    return body_of(rule, version) != body_none;
}

pub fn message_at(index: u16) []const u8 {
    assert(index < header.message_count);

    const position = message_offset + @as(u32, index) * 4;
    const start = std.mem.readInt(u32, table[position..][0..4], .little);
    const end = std.mem.readInt(u32, table[position + 4 ..][0..4], .little);

    assert(start < end);
    assert(end <= header.message_bytes);

    return table[text_offset + start .. text_offset + end];
}

pub fn pair_at(offset: u32) Pair {
    assert(offset < header.word_count);

    return @bitCast(word_at(offset));
}

pub fn rule_at(rule: u16, version: PythonVersion) Rule {
    assert(rule < rule_count);

    const body = body_of(rule, version);

    assert(body != body_none);

    const head = pair_at(body);
    const alternative_count = word_at(body + 1);

    assert(alternative_count > 0);
    assert(alternative_count <= alternatives_max);

    return .{
        .alternative_count = @intCast(alternative_count),
        .alternatives = body + 2,
        .flags = @bitCast(head.high),
        .kind = @fromBackingInt(head.low),
    };
}

pub fn word_at(offset: u32) u16 {
    assert(offset < header.word_count);

    return std.mem.readInt(u16, table[word_offset + offset * 2 ..][0..2], .little);
}

fn body_of(rule: u16, version: PythonVersion) u32 {
    assert(rule < rule_count);
    assert(version.at_least(.py39));

    const row: u32 = @backingInt(version) - @backingInt(PythonVersion.py39);

    assert(row < version_count);

    const position = table_offset + (row * rule_count + rule) * 4;

    return std.mem.readInt(u32, table[position..][0..4], .little);
}

fn names_expect(comptime Kind: type, line: []const u8) !void {
    assert(line.len > 0);

    var names = std.mem.splitScalar(u8, line, ' ');

    inline for (@typeInfo(Kind).@"enum".field_names) |name| {
        const kind = @field(Kind, name);
        const text = if (Kind == SoftKeyword) SoftKeyword.text_of(kind) else name;
        const written = names.next().?;

        try std.testing.expectEqualStrings(written, text);
    }

    const extra = names.next();

    try std.testing.expectEqual(null, extra);
}

fn alternative_expect(alternative: *const Alternative, version: PythonVersion) !void {
    assert(alternative.item_count <= items_max);

    for (0..alternative.item_count) |item| {
        const position = alternative.items + @as(u32, @intCast(item)) * 2;
        const kind: ItemKind = @fromBackingInt(pair_at(position).low);

        switch (kind) {
            .and_rule, .not_rule, .optional_rule, .rule => {
                try std.testing.expect(has_rule(word_at(position + 1), version));
            },
            else => {},
        }
    }

    try std.testing.expect(alternative.action() < alternative.end);
}

test "the enums list the names that the table was written with" {
    const vocabulary = table[vocabulary_offset..];
    var lines = std.mem.splitScalar(u8, vocabulary, '\n');

    try names_expect(ActionKind, lines.next().?);
    try names_expect(ArgumentKind, lines.next().?);
    try names_expect(ItemKind, lines.next().?);
    try names_expect(NodeKind, lines.next().?);
    try names_expect(RuleKind, lines.next().?);
    try names_expect(SoftKeyword, lines.next().?);

    const targets = lines.next().?;

    try std.testing.expectEqualStrings("STAR_TARGETS DEL_TARGETS FOR_TARGETS", targets);

    var names = std.mem.splitScalar(u8, lines.next().?, ' ');

    for (token.texts) |text| {
        const written = names.next().?;

        try std.testing.expectEqualStrings(written, text);
    }

    const extra = names.next();

    try std.testing.expectEqual(null, extra);

    const rest = lines.next();

    try std.testing.expectEqual(null, rest);
}

test "every rule body decodes and refers to rules of its version" {
    for (std.enums.values(PythonVersion)) |version| {
        if (!version.at_least(.py39)) continue;

        try std.testing.expect(has_rule(rule_file, version));

        if (!version.at_least(.py312)) try std.testing.expect(has_rule(rule_fstring, version));

        for (0..rule_count) |index| {
            const rule: u16 = @intCast(index);

            if (!has_rule(rule, version)) continue;

            const body = rule_at(rule, version);
            var offset = body.alternatives;

            for (0..body.alternative_count) |_| {
                const alternative = alternative_at(offset);

                try alternative_expect(&alternative, version);

                offset = alternative.end;
            }
        }
    }
}

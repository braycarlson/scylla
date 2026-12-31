const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const bits_module = @import("bits.zig");
const unicode = @import("../../text.zig").unicode;
const word_module = @import("word.zig");
const Arguments = Vocabulary.Arguments;
const Bits = bits_module.Bits;
const PythonVersion = Vocabulary.PythonVersion;

pub const Contrib = enum {
    add_preserved_filters,
    admin_actions,
    admin_list_filter,
    admin_urlname,
    admin_urlquote,
    apnumber,
    cell_count,
    change_form_admin_actions,
    change_form_object_tools,
    change_list_object_tools,
    date_hierarchy,
    get_admin_log,
    get_flatpages,
    intword,
    naturaltime,
    ordinal,
    pagination,
    paginator_number,
    prepopulated_fields_js,
    render_password_as_hash,
    result_list,
    search_form,
    submit_row,
    to_object_display_value,
    truncated_unordered_list,
};

pub const Loaded = std.EnumSet(Contrib);

pub const Grammar = struct {
    loaded: Loaded = .empty,
    python_version: PythonVersion = .py310,
};

const ContribFilter = struct {
    item: Contrib,
    name: []const u8,
};

const ContribTag = struct {
    arguments: Arguments,
    item: Contrib,
    name: []const u8,
};

const Library = struct {
    items: []const Contrib,
    members: []const []const u8,
    name: []const u8,
};

const Chain = union(enum) {
    end: u32,
    invalid,
};

const Condition = struct {
    kind: Kind,
    width: u32,

    const Kind = enum {
        infix,
        operand,
        prefix,
    };
};

const Filter = struct {
    end: u32,
    name: Span,
};

const IncludeOption = enum {
    only,
    with,
};

const Keywords = struct {
    consumed: u32,
    key_first: ?[]const u8,
    keys_differ: bool,
    valid: bool,

    fn key_add(keywords: *Keywords, key: []const u8) void {
        assert(key.len > 0);

        const first = keywords.key_first orelse {
            keywords.key_first = key;

            return;
        };

        if (!std.mem.eql(u8, first, key)) keywords.keys_differ = true;
    }
};

const LoopNames = struct {
    piece_invalid: bool = false,
    piece_length: u32 = 0,
    spaces_pending: bool = false,

    fn finished(names: *const LoopNames) bool {
        if (names.piece_length == 0) return false;
        if (names.piece_invalid) return false;
        return !names.spaces_pending;
    }

    fn step(names: *LoopNames, byte: u8) bool {
        assert(names.piece_length <= std.math.maxInt(u32) - 1);

        if (byte == ',') {
            if (names.piece_length == 0) return false;
            if (names.piece_invalid) return false;

            names.* = .{};

            return true;
        }

        if (byte == ' ') {
            if (names.piece_length > 0) names.spaces_pending = true;

            return true;
        }

        const forbidden = byte == '"' or byte == '\'' or byte == '|';

        if (forbidden) names.piece_invalid = true;
        if (names.spaces_pending) names.piece_invalid = true;

        names.piece_length += 1;
        names.spaces_pending = false;

        return true;
    }
};

const Step = union(enum) {
    filter: Filter,
    invalid,
};

pub const Split = struct {
    count: u32,
    held: [bit_count_max][]const u8,

    pub const Status = enum {
        invalid,
        ok,
        overflow,
    };

    pub fn fill(split: *Split, contents: []const u8, mode: Bits.Mode) Status {
        assert(contents.len > 0);
        assert(contents.len <= std.math.maxInt(u32));

        const whole: Span = .{ .length = @intCast(contents.len), .offset = 0 };
        var bits: Bits = .init(contents, whole, mode);

        split.count = 0;

        for (0..contents.len + 1) |_| {
            const bit = bits.next() orelse break;
            if (bits.unterminated) return .invalid;
            if (split.count >= bit_count_max) return .overflow;

            split.held[split.count] = bit.text(contents);
            split.count += 1;
        }

        if (bits.unterminated) return .invalid;

        assert(split.count > 0);

        return .ok;
    }

    pub fn slice(split: *const Split) []const []const u8 {
        assert(split.count <= bit_count_max);

        return split.held[0..split.count];
    }
};

const TranslateOption = enum {
    as,
    context,
    noop,
};

const Translation = struct {
    seen: std.EnumSet(TranslationOption),
    valid: bool,
};

const TranslationOption = enum {
    asvar,
    context,
    count,
    trimmed,
    with,
};

pub const KeywordQuery = struct {
    contents: []const u8,
    grammar: Grammar = .{},
    keyword: []const u8,
};

const TrailingStrip = struct {
    bits: []const []const u8,
    words: []const []const u8,
};

pub const bit_count_max: u32 = 128;
const banned_filters = [_][]const u8{ "escape", "safe" };
const infix_operators = [_][]const u8{ "or", "and", "in", "==", "!=", ">", ">=", "<", "<=" };
const lorem_methods = [_][]const u8{ "w", "p", "b" };
const parameter_count_max: u32 = 8;

const filters_argument_forbidden = [_][]const u8{
    "addslashes",
    "capfirst",
    "escape",
    "escapejs",
    "escapeseq",
    "filesizeformat",
    "first",
    "force_escape",
    "iriencode",
    "language_bidi",
    "language_name",
    "language_name_local",
    "language_name_translated",
    "last",
    "length",
    "localize",
    "localtime",
    "lower",
    "make_list",
    "phone2numeric",
    "pprint",
    "random",
    "safe",
    "safeseq",
    "slugify",
    "striptags",
    "title",
    "unlocalize",
    "upper",
    "utc",
    "wordcount",
};

const filters_argument_required = [_][]const u8{
    "add",
    "center",
    "cut",
    "default",
    "default_if_none",
    "dictsort",
    "dictsortreversed",
    "divisibleby",
    "get_digit",
    "join",
    "ljust",
    "rjust",
    "slice",
    "stringformat",
    "timezone",
    "truncatechars",
    "truncatechars_html",
    "truncatewords",
    "truncatewords_html",
    "urlizetrunc",
    "wordwrap",
};

const contrib_filters_forbidden = [_]ContribFilter{
    .{ .item = .admin_urlquote, .name = "admin_urlquote" },
    .{ .item = .apnumber, .name = "apnumber" },
    .{ .item = .cell_count, .name = "cell_count" },
    .{ .item = .intword, .name = "intword" },
    .{ .item = .naturaltime, .name = "naturaltime" },
    .{ .item = .ordinal, .name = "ordinal" },
    .{ .item = .to_object_display_value, .name = "to_object_display_value" },
};

const contrib_filters_required = [_]ContribFilter{
    .{ .item = .admin_urlname, .name = "admin_urlname" },
    .{ .item = .truncated_unordered_list, .name = "truncated_unordered_list" },
};

const contrib_tags = [_]ContribTag{
    .{
        .arguments = .{
            .simple = .{
                .defaults = 2,
                .keywords = false,
                .parameters = &.{ "url", "popup", "to_field" },
                .variable = true,
                .variadic = false,
            },
        },
        .item = .add_preserved_filters,
        .name = "add_preserved_filters",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .admin_actions,
        .name = "admin_actions",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{ "cl", "spec" },
                .variable = true,
                .variadic = false,
            },
        },
        .item = .admin_list_filter,
        .name = "admin_list_filter",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .change_form_admin_actions,
        .name = "change_form_admin_actions",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .change_form_object_tools,
        .name = "change_form_object_tools",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .change_list_object_tools,
        .name = "change_list_object_tools",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{"cl"},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .date_hierarchy,
        .name = "date_hierarchy",
    },
    .{ .arguments = .admin_log, .item = .get_admin_log, .name = "get_admin_log" },
    .{ .arguments = .flatpages, .item = .get_flatpages, .name = "get_flatpages" },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{"cl"},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .pagination,
        .name = "pagination",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{ "cl", "i" },
                .variable = true,
                .variadic = false,
            },
        },
        .item = .paginator_number,
        .name = "paginator_number",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .prepopulated_fields_js,
        .name = "prepopulated_fields_js",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{"value"},
                .variable = true,
                .variadic = false,
            },
        },
        .item = .render_password_as_hash,
        .name = "render_password_as_hash",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{"cl"},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .result_list,
        .name = "result_list",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{"cl"},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .search_form,
        .name = "search_form",
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = false,
                .parameters = &.{},
                .variable = false,
                .variadic = false,
            },
        },
        .item = .submit_row,
        .name = "submit_row",
    },
};

const known_libraries = [_]Library{
    .{
        .items = &.{ .to_object_display_value, .truncated_unordered_list },
        .members = &.{ "to_object_display_value", "truncated_unordered_list" },
        .name = "admin_filters",
    },
    .{
        .items = &.{
            .admin_actions,
            .admin_list_filter,
            .change_list_object_tools,
            .date_hierarchy,
            .pagination,
            .paginator_number,
            .result_list,
            .search_form,
        },
        .members = &.{
            "admin_actions",
            "admin_list_filter",
            "change_list_object_tools",
            "date_hierarchy",
            "pagination",
            "paginator_number",
            "result_list",
            "search_form",
        },
        .name = "admin_list",
    },
    .{
        .items = &.{
            .cell_count,
            .change_form_admin_actions,
            .change_form_object_tools,
            .prepopulated_fields_js,
            .submit_row,
        },
        .members = &.{
            "cell_count",
            "change_form_admin_actions",
            "change_form_object_tools",
            "prepopulated_fields_js",
            "submit_row",
        },
        .name = "admin_modify",
    },
    .{
        .items = &.{ .add_preserved_filters, .admin_urlname, .admin_urlquote },
        .members = &.{ "add_preserved_filters", "admin_urlname", "admin_urlquote" },
        .name = "admin_urls",
    },
    .{
        .items = &.{.render_password_as_hash},
        .members = &.{"render_password_as_hash"},
        .name = "auth",
    },
    .{
        .items = &.{},
        .members = &.{"cache"},
        .name = "cache",
    },
    .{
        .items = &.{.get_flatpages},
        .members = &.{"get_flatpages"},
        .name = "flatpages",
    },
    .{
        .items = &.{ .apnumber, .intword, .naturaltime, .ordinal },
        .members = &.{ "apnumber", "intcomma", "intword", "naturalday", "naturaltime", "ordinal" },
        .name = "humanize",
    },
    .{
        .items = &.{},
        .members = &.{
            "blocktrans",
            "blocktranslate",
            "get_available_languages",
            "get_current_language",
            "get_current_language_bidi",
            "get_language_info",
            "get_language_info_list",
            "language",
            "language_bidi",
            "language_name",
            "language_name_local",
            "language_name_translated",
            "trans",
            "translate",
        },
        .name = "i18n",
    },
    .{
        .items = &.{},
        .members = &.{ "localize", "unlocalize" },
        .name = "l10n",
    },
    .{
        .items = &.{.get_admin_log},
        .members = &.{"get_admin_log"},
        .name = "log",
    },
    .{
        .items = &.{},
        .members = &.{ "get_media_prefix", "get_static_prefix", "static" },
        .name = "static",
    },
    .{
        .items = &.{},
        .members = &.{ "get_current_timezone", "localtime", "timezone", "utc" },
        .name = "tz",
    },
};

comptime {
    for (
        filters_argument_forbidden[0 .. filters_argument_forbidden.len - 1],
        filters_argument_forbidden[1..],
    ) |left, right| {
        assert(std.mem.order(u8, left, right) == .lt);
    }

    for (
        filters_argument_required[0 .. filters_argument_required.len - 1],
        filters_argument_required[1..],
    ) |left, right| {
        assert(std.mem.order(u8, left, right) == .lt);
    }

    var left_index: usize = 0;
    var right_index: usize = 0;

    for (0..filters_argument_forbidden.len + filters_argument_required.len) |_| {
        if (left_index >= filters_argument_forbidden.len) break;
        if (right_index >= filters_argument_required.len) break;

        const order = std.mem.order(
            u8,
            filters_argument_forbidden[left_index],
            filters_argument_required[right_index],
        );

        assert(order != .eq);

        if (order == .lt) {
            left_index += 1;
        } else {
            right_index += 1;
        }
    }
}

pub fn contrib_tag_arguments(name: []const u8, loaded: Loaded) ?Arguments {
    assert(name.len > 0);
    assert(contrib_tags.len > 0);

    for (contrib_tags) |entry| {
        if (!std.mem.eql(u8, entry.name, name)) continue;
        if (loaded.contains(entry.item)) return entry.arguments;

        return null;
    }

    return null;
}

pub fn load_apply(loaded: *Loaded, contents: []const u8) void {
    assert(contents.len > 0);
    assert(contents.len <= std.math.maxInt(u32));

    var split: Split = undefined;
    if (split.fill(contents, .words) != .ok) return;

    const held = split.slice()[1..];

    const from_library = if (held.len >= 3)
        std.mem.eql(u8, held[held.len - 2], "from")
    else
        false;

    if (from_library) {
        const library = library_of(held[held.len - 1]) orelse return;

        for (held[0 .. held.len - 2]) |name| {
            const item = std.meta.stringToEnum(Contrib, name) orelse continue;

            for (library.items) |member| {
                if (member == item) loaded.insert(item);
            }
        }

        return;
    }

    for (held) |lib_name| {
        const library = library_of(lib_name) orelse continue;

        for (library.items) |item| loaded.insert(item);
    }
}

pub fn tag_valid(arguments: Arguments, contents: []const u8) bool {
    assert(contents.len > 0);
    assert(contents.len <= std.math.maxInt(u32));

    return tag_valid_with(arguments, contents, &.{});
}

pub fn tag_valid_with(arguments: Arguments, contents: []const u8, grammar: *const Grammar) bool {
    assert(contents.len > 0);
    assert(contents.len <= std.math.maxInt(u32));

    if (arguments == .any) return true;
    if (arguments == .filter) return filter_tag_valid(contents, grammar);

    var split: Split = undefined;

    switch (split.fill(contents, mode_of(arguments))) {
        .invalid => return false,
        .ok => {},
        .overflow => return true,
    }

    const held = split.slice()[1..];

    return switch (arguments) {
        .admin_log => admin_log_valid(held, grammar),
        .any, .filter => unreachable,
        .assignments => assignments_valid(held, grammar),
        .cache => cache_valid(held, grammar),
        .choice => |choice| choice_valid(choice, held),
        .count => |count| count_valid(count, held, grammar),
        .cycle => cycle_valid(held, grammar),
        .cycle_reset => held.len <= 1,
        .expression => condition_valid(held, grammar),
        .extends => extends_valid(held, grammar),
        .flatpages => flatpages_valid(held, grammar),
        .include => include_valid(held, grammar),
        .load => load_valid(held),
        .lorem => lorem_valid(held, grammar),
        .loop => loop_valid(held, grammar),
        .none => held.len == 0,
        .partial => partial_valid(held),
        .pattern => |pattern| pattern_valid(pattern, held, grammar),
        .prefix => prefix_valid(held),
        .regroup => regroup_valid(held, grammar),
        .simple => |simple| simple_valid(simple, held, grammar),
        .static => static_valid(held, grammar),
        .translate => translate_valid(held, grammar),
        .translation => translation_walk(held, grammar).valid,
        .url => url_valid(held, grammar),
    };
}

pub fn mode_of(arguments: Arguments) Bits.Mode {
    return switch (arguments) {
        .admin_log, .choice, .load, .prefix => .words,
        .count => |count| if (count.words) .words else .smart,
        .pattern => |pattern| if (pattern.words) .words else .smart,
        else => .smart,
    };
}

pub fn keyword_present(arguments: Arguments, query: *const KeywordQuery) bool {
    assert(query.contents.len > 0);
    assert(query.keyword.len > 0);

    var split: Split = undefined;

    if (split.fill(query.contents, .smart) != .ok) return bit_present(query);

    const held = split.slice()[1..];

    if (arguments != .translation) return listed(held, query.keyword);

    const option = std.meta.stringToEnum(TranslationOption, query.keyword) orelse return false;

    return translation_walk(held, &query.grammar).seen.contains(option);
}

pub fn cycle_name(bits: []const []const u8) ?[]const u8 {
    if (bits.len <= 3) return null;
    if (std.mem.eql(u8, bits[bits.len - 3], "as")) return bits[bits.len - 2];
    if (std.mem.eql(u8, bits[bits.len - 2], "as")) return bits[bits.len - 1];
    return null;
}

fn bit_present(query: *const KeywordQuery) bool {
    assert(query.contents.len > 0);
    assert(query.keyword.len > 0);

    const whole: Span = .{ .length = @intCast(query.contents.len), .offset = 0 };
    var bits = bits_module.arguments_of(query.contents, whole, .smart);

    for (0..query.contents.len) |_| {
        const bit = bits.next() orelse return false;

        if (std.mem.eql(u8, bit.text(query.contents), query.keyword)) return true;
    }

    return false;
}

pub fn expression_valid(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    return expression_valid_with(text, &.{});
}

pub fn expression_valid_with(text: []const u8, grammar: *const Grammar) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return true;

    var position: u32 = 0;

    if (constant_end(text, 0)) |end| {
        position = end;
    } else {
        const end = variable_end(text, 0, grammar);
        if (end == 0) return false;
        if (!variable_valid(text[0..end], grammar)) return false;

        position = end;
    }

    var banned = false;

    return switch (chain_end(text, position, false, &banned, grammar)) {
        .end => |end| end == text.len,
        .invalid => false,
    };
}

fn chain_end(
    text: []const u8,
    start: u32,
    implied_pipe: bool,
    banned: *bool,
    grammar: *const Grammar,
) Chain {
    assert(start <= text.len);
    assert(text.len <= std.math.maxInt(u32));

    var position = start;
    var pipe_implied = implied_pipe;

    for (0..text.len + 1) |_| {
        const finished = position >= text.len and !pipe_implied;
        if (finished) break;

        const step = filter_step(text, position, pipe_implied, grammar) orelse break;

        switch (step) {
            .filter => |filter| {
                if (listed(&banned_filters, filter.name.text(text))) banned.* = true;

                position = filter.end;
            },
            .invalid => return .invalid,
        }

        pipe_implied = false;
    }

    if (pipe_implied) return .invalid;

    assert(position <= text.len);

    return .{ .end = position };
}

fn filter_step(text: []const u8, start: u32, pipe_implied: bool, grammar: *const Grammar) ?Step {
    assert(start <= text.len);

    var position = space_end(text, start);

    if (!pipe_implied) {
        if (position >= text.len) return null;
        if (text[position] != '|') return null;

        position = space_end(text, position + 1);
    }

    const name_end = word_end(text, position, grammar);
    if (name_end == position) return null;

    const name: Span = .between(.{ .start = position, .stop = name_end });
    const name_text = name.text(text);
    const bare: Step = .{ .filter = .{ .end = name_end, .name = name } };
    const without_argument = name_end >= text.len or text[name_end] != ':';

    if (without_argument) {
        if (filter_requires_argument(name_text, grammar)) return .invalid;
        return bare;
    }

    const argument = name_end + 1;

    if (constant_end(text, argument)) |end| {
        if (filter_forbids_argument(name_text, grammar)) return .invalid;
        return .{ .filter = .{ .end = end, .name = name } };
    }

    const end = variable_end(text, argument, grammar);
    if (end == argument) return bare;
    if (!variable_valid(text[argument..end], grammar)) return .invalid;
    if (filter_forbids_argument(name_text, grammar)) return .invalid;

    return .{ .filter = .{ .end = end, .name = name } };
}

fn filter_forbids_argument(name: []const u8, grammar: *const Grammar) bool {
    assert(name.len > 0);
    assert(contrib_filters_forbidden.len > 0);

    if (listed(&filters_argument_forbidden, name)) return true;

    for (contrib_filters_forbidden) |entry| {
        if (!std.mem.eql(u8, entry.name, name)) continue;
        return grammar.loaded.contains(entry.item);
    }

    return false;
}

fn filter_requires_argument(name: []const u8, grammar: *const Grammar) bool {
    assert(name.len > 0);
    assert(contrib_filters_required.len > 0);

    if (listed(&filters_argument_required, name)) return true;

    for (contrib_filters_required) |entry| {
        if (!std.mem.eql(u8, entry.name, name)) continue;
        return grammar.loaded.contains(entry.item);
    }

    return false;
}

fn filter_tag_valid(contents: []const u8, grammar: *const Grammar) bool {
    assert(contents.len > 0);

    const rest = bits_module.trim_space(contents[name_end_of(contents)..]);
    if (rest.len == 0) return false;

    var banned = false;

    const valid = switch (chain_end(rest, 0, true, &banned, grammar)) {
        .end => |end| end == rest.len,
        .invalid => false,
    };

    if (!valid) return false;
    return !banned;
}

fn name_end_of(contents: []const u8) u32 {
    assert(contents.len > 0);

    const whole: Span = .{ .length = @intCast(contents.len), .offset = 0 };
    var bits: Bits = .init(contents, whole, .words);
    const name = bits.next() orelse unreachable;

    assert(name.end() <= contents.len);

    return name.end();
}

fn constant_end(text: []const u8, start: u32) ?u32 {
    assert(start <= text.len);

    if (start >= text.len) return null;

    const translated = std.mem.startsWith(u8, text[start..], "_(");
    const held = if (translated) translated_end(text, start) else string_end(text, start);

    assert(held == null or held.? <= text.len);

    return held;
}

fn translated_end(text: []const u8, start: u32) ?u32 {
    assert(start + 2 <= text.len);
    assert(std.mem.startsWith(u8, text[start..], "_("));

    if (start + 2 >= text.len) return null;

    const inner = string_end(text, start + 2) orelse return null;
    if (inner >= text.len) return null;
    if (text[inner] != ')') return null;

    assert(inner < text.len);

    return inner + 1;
}

fn string_end(text: []const u8, start: u32) ?u32 {
    assert(start < text.len);

    const quote = text[start];
    const quoted = quote == '"' or quote == '\'';

    if (!quoted) return null;

    const end = bits_module.quoted_end(text, .{ .start = start, .end = @intCast(text.len) });

    assert(end == null or end.? > start + 1);

    return end;
}

fn variable_end(text: []const u8, start: u32, grammar: *const Grammar) u32 {
    assert(start <= text.len);

    var position = start;

    for (start..text.len) |_| {
        if (position >= text.len) break;

        const byte = text[position];
        const punctuation = byte == '.' or byte == '+' or byte == '-';

        if (punctuation) {
            position += 1;

            continue;
        }

        const width = word_width(text, position, grammar);
        if (width == 0) break;

        position += width;
    }

    assert(position <= text.len);

    return position;
}

fn word_end(text: []const u8, start: u32, grammar: *const Grammar) u32 {
    assert(start <= text.len);

    var position = start;

    for (start..text.len) |_| {
        if (position >= text.len) break;

        const width = word_width(text, position, grammar);
        if (width == 0) break;

        position += width;
    }

    assert(position <= text.len);

    return position;
}

fn word_width(text: []const u8, position: u32, grammar: *const Grammar) u32 {
    assert(position < text.len);

    const byte = text[position];

    if (byte < 0x80) {
        const word = std.ascii.isAlphanumeric(byte) or byte == '_';

        if (word) return 1;
        return 0;
    }

    const scalar = unicode.decode(text, position) orelse return 0;
    if (!word_module.is_word(scalar.value, grammar.python_version)) return 0;
    return scalar.width;
}

fn space_end(text: []const u8, start: u32) u32 {
    assert(start <= text.len);

    var position = start;

    for (start..text.len) |_| {
        if (position >= text.len) break;

        const length = bits_module.space_prefix_length(text[position..]);
        if (length == 0) break;

        position += length;
    }

    assert(position <= text.len);

    return position;
}

fn variable_valid(text: []const u8, grammar: *const Grammar) bool {
    assert(text.len > 0);

    if (number_valid(text, grammar)) return true;
    if (text[0] == '_') return false;
    if (std.mem.find(u8, text, "._") != null) return false;
    if (std.mem.findScalar(u8, text, '+') != null) return false;
    if (std.mem.findScalar(u8, text, '-') != null) return false;
    return true;
}

pub fn number_valid(text: []const u8, grammar: *const Grammar) bool {
    assert(text.len > 0);

    const dotted = std.mem.findScalar(u8, text, '.') != null;
    const exponent = std.mem.findAny(u8, text, "eE") != null;
    const integral = !dotted and !exponent;

    if (integral) return integer_valid(text, grammar);
    if (text[text.len - 1] == '.') return false;
    return float_valid(text, grammar);
}

fn integer_valid(text: []const u8, grammar: *const Grammar) bool {
    assert(text.len > 0);

    const start = sign_length(text);
    const end = digits_end(text, start, grammar);

    if (end == start) return false;
    return end == text.len;
}

fn float_valid(text: []const u8, grammar: *const Grammar) bool {
    assert(text.len > 0);

    const start = sign_length(text);
    const whole_end = digits_end(text, start, grammar);
    var position = whole_end;
    var fraction = false;
    const dotted = position < text.len and text[position] == '.';

    if (dotted) {
        const fraction_end = digits_end(text, position + 1, grammar);

        fraction = fraction_end > position + 1;
        position = fraction_end;
    }

    const digitless = whole_end == start and !fraction;

    if (digitless) return false;
    if (position == text.len) return true;

    const exponent = text[position] == 'e' or text[position] == 'E';

    if (!exponent) return false;

    position += 1;

    if (position < text.len) position += sign_length(text[position..]);

    const exponent_end = digits_end(text, position, grammar);

    if (exponent_end == position) return false;
    return exponent_end == text.len;
}

fn sign_length(text: []const u8) u32 {
    assert(text.len > 0);

    const signed = text[0] == '+' or text[0] == '-';

    if (signed) return 1;
    return 0;
}

fn digits_end(text: []const u8, start: u32, grammar: *const Grammar) u32 {
    assert(start <= text.len);

    if (start >= text.len) return start;

    const first = digit_width(text, start, grammar);
    if (first == 0) return start;

    var position = start + first;

    for (start..text.len) |_| {
        if (position >= text.len) break;

        const width = digit_width(text, position, grammar);

        if (width > 0) {
            position += width;

            continue;
        }

        if (text[position] != '_') break;
        if (position + 1 >= text.len) break;
        if (digit_width(text, position + 1, grammar) == 0) break;

        position += 1;
    }

    assert(position > start);
    assert(position <= text.len);

    return position;
}

fn digit_width(text: []const u8, position: u32, grammar: *const Grammar) u32 {
    assert(position < text.len);

    const byte = text[position];

    if (byte < 0x80) {
        if (std.ascii.isDigit(byte)) return 1;
        return 0;
    }

    const scalar = unicode.decode(text, position) orelse return 0;
    if (scalar.value < 0x80) return 0;
    if (!word_module.is_digit(scalar.value, grammar.python_version)) return 0;
    return scalar.width;
}

fn digits_only(text: []const u8, grammar: *const Grammar) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return false;

    var position: u32 = 0;

    for (0..text.len) |_| {
        if (position >= text.len) break;

        const width = digit_width(text, position, grammar);
        if (width == 0) return false;

        position += width;
    }

    assert(position == text.len);

    return true;
}

fn expressions_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    for (bits) |bit| {
        if (!expression_valid_with(bit, grammar)) return false;
    }

    return true;
}

fn condition_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    var operand_expected = true;
    var index: usize = 0;

    for (0..bits.len + 1) |_| {
        if (index >= bits.len) break;

        const bit = bits[index];
        const token = condition_of(bits[index..]);

        index += token.width;

        switch (token.kind) {
            .infix => {
                if (operand_expected) return false;

                operand_expected = true;
            },
            .operand => {
                if (!operand_expected) return false;
                if (!expression_valid_with(bit, grammar)) return false;

                operand_expected = false;
            },
            .prefix => {
                if (!operand_expected) return false;
            },
        }
    }

    return !operand_expected;
}

fn condition_of(rest: []const []const u8) Condition {
    assert(rest.len > 0);

    const bit = rest[0];
    const next: []const u8 = if (rest.len > 1) rest[1] else "";

    if (std.mem.eql(u8, bit, "is")) {
        if (std.mem.eql(u8, next, "not")) return .{ .kind = .infix, .width = 2 };
        return .{ .kind = .infix, .width = 1 };
    }

    if (std.mem.eql(u8, bit, "not")) {
        if (std.mem.eql(u8, next, "in")) return .{ .kind = .infix, .width = 2 };
        return .{ .kind = .prefix, .width = 1 };
    }

    if (listed(&infix_operators, bit)) return .{ .kind = .infix, .width = 1 };
    return .{ .kind = .operand, .width = 1 };
}

fn loop_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len < 3) return false;

    const reversed = std.mem.eql(u8, bits[bits.len - 1], "reversed");
    const in_index = if (reversed) bits.len - 3 else bits.len - 2;

    if (!std.mem.eql(u8, bits[in_index], "in")) return false;
    if (!loop_names_valid(bits[0..in_index])) return false;
    return expression_valid_with(bits[in_index + 1], grammar);
}

fn loop_names_valid(bits: []const []const u8) bool {
    assert(bits.len <= bit_count_max);

    var names: LoopNames = .{};

    for (bits, 0..) |bit, index| {
        if (index > 0) {
            const spaced = names.step(' ');

            assert(spaced);
        }

        for (bit) |byte| {
            if (!names.step(byte)) return false;
        }
    }

    return names.finished();
}

fn keyword_of(bit: []const u8, grammar: *const Grammar) ?[]const u8 {
    assert(bit.len > 0);

    const end = word_end(bit, 0, grammar);
    if (end == 0) return null;
    if (end + 1 >= bit.len) return null;
    if (bit[end] != '=') return null;

    assert(end < bit.len);

    return bit[0..end];
}

fn keyword_repeated(earlier: []const []const u8, key: []const u8, grammar: *const Grammar) bool {
    assert(earlier.len <= bit_count_max);
    assert(key.len > 0);

    for (earlier) |bit| {
        const held = keyword_of(bit, grammar) orelse continue;

        if (std.mem.eql(u8, held, key)) return true;
    }

    return false;
}

fn legacy_at(bits: []const []const u8) bool {
    assert(bits.len <= bit_count_max);

    if (bits.len < 3) return false;
    return std.mem.eql(u8, bits[1], "as");
}

fn keywords_read(bits: []const []const u8, legacy: bool, grammar: *const Grammar) Keywords {
    assert(bits.len <= bit_count_max);

    var read: Keywords = .{ .consumed = 0, .key_first = null, .keys_differ = false, .valid = true };
    if (bits.len == 0) return read;

    const keyworded = keyword_of(bits[0], grammar) != null;
    const legacy_form = legacy and legacy_at(bits);
    const opened = keyworded or legacy_form;

    if (!opened) return read;

    for (0..bits.len) |_| {
        const rest = bits[read.consumed..];
        if (rest.len == 0) break;

        if (keyworded) {
            const key = keyword_of(rest[0], grammar) orelse break;

            read.key_add(key);
            if (!expression_valid_with(rest[0][key.len + 1 ..], grammar)) read.valid = false;
            read.consumed += 1;

            continue;
        }

        if (!legacy_at(rest)) break;

        read.key_add(rest[2]);
        if (!expression_valid_with(rest[0], grammar)) read.valid = false;
        read.consumed += 3;

        if (read.consumed >= bits.len) break;
        if (!std.mem.eql(u8, bits[read.consumed], "and")) break;

        read.consumed += 1;
    }

    assert(read.consumed <= bits.len);

    return read;
}

fn assignments_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    const read = keywords_read(bits, true, grammar);

    if (!read.valid) return false;
    if (read.key_first == null) return false;
    return read.consumed == bits.len;
}

fn extends_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    if (bits.len != 1) return false;
    return template_name_valid(bits[0], grammar);
}

fn include_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len == 0) return false;
    if (!template_name_valid(bits[0], grammar)) return false;

    var seen: std.EnumSet(IncludeOption) = .empty;
    var index: usize = 1;

    for (0..bits.len) |_| {
        if (index >= bits.len) break;

        const option = std.meta.stringToEnum(IncludeOption, bits[index]) orelse return false;
        if (seen.contains(option)) return false;

        seen.insert(option);
        index += 1;

        if (option == .with) {
            const read = keywords_read(bits[index..], false, grammar);
            if (!read.valid) return false;
            if (read.key_first == null) return false;

            index += read.consumed;
        }
    }

    return true;
}

fn template_name_valid(bit: []const u8, grammar: *const Grammar) bool {
    assert(bit.len <= std.math.maxInt(u32));

    const stripped = std.mem.trim(u8, bit, "'\"");
    const relative = std.mem.startsWith(u8, stripped, "./") or
        std.mem.startsWith(u8, stripped, "../");

    if (!relative) return expression_valid_with(bit, grammar);

    const has_quotes = bit.len >= 2 and
        (bit[0] == '"' or bit[0] == '\'') and
        bit[0] == bit[bit.len - 1];
    var parts: [bit_count_max][]const u8 = undefined;
    var part_count: u32 = 0;
    var pieces = std.mem.splitScalar(u8, stripped, '/');

    for (0..stripped.len + 1) |_| {
        const piece = pieces.next() orelse break;

        if (piece.len == 0) continue;
        if (std.mem.eql(u8, piece, ".")) continue;

        if (std.mem.eql(u8, piece, "..")) {
            if (part_count > 0) part_count -= 1;

            continue;
        }

        if (part_count >= bit_count_max) return true;

        parts[part_count] = piece;
        part_count += 1;
    }

    var buffer: [1 << 12]u8 = undefined;
    const rewritten = format_relative_path(&buffer, parts[0..part_count], has_quotes) orelse {
        return true;
    };

    return expression_valid_with(rewritten, grammar);
}

fn format_relative_path(
    buffer: []u8,
    parts: []const []const u8,
    quoted: bool,
) ?[]const u8 {
    assert(buffer.len > 4);
    assert(parts.len <= bit_count_max);

    var position: usize = 0;

    if (quoted) {
        buffer[position] = '"';
        position += 1;
    }

    if (parts.len == 0) {
        buffer[position] = '.';
        position += 1;
    } else {
        for (parts, 0..) |part, index| {
            const need = part.len + @as(usize, if (index > 0) 1 else 0) + 1;
            if (position + need > buffer.len) return null;

            if (index > 0) {
                buffer[position] = '/';
                position += 1;
            }

            @memcpy(buffer[position..][0..part.len], part);
            position += part.len;
        }
    }

    if (quoted) {
        if (position >= buffer.len) return null;

        buffer[position] = '"';
        position += 1;
    }

    return buffer[0..position];
}

fn admin_log_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    if (bits.len < 3) return false;
    if (!digits_only(bits[0], grammar)) return false;
    if (!std.mem.eql(u8, bits[1], "as")) return false;
    if (bits.len > 3) return std.mem.eql(u8, bits[3], "for_user");
    return true;
}

fn flatpages_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    if (bits.len < 2) return false;
    if (bits.len > 5) return false;
    if (!std.mem.eql(u8, bits[bits.len - 2], "as")) return false;

    if (bits.len >= 4) {
        if (!std.mem.eql(u8, bits[bits.len - 4], "for")) return false;
        if (!variable_constructs(bits[bits.len - 3], grammar)) return false;
    }

    const has_prefix = bits.len == 3 or bits.len == 5;

    if (has_prefix) {
        if (!variable_constructs(bits[0], grammar)) return false;
    }

    return true;
}

fn variable_constructs(bit: []const u8, grammar: *const Grammar) bool {
    assert(bit.len > 0);
    assert(bit.len <= std.math.maxInt(u32));

    if (number_valid(bit, grammar)) return true;

    const translated = std.mem.startsWith(u8, bit, "_(") and bit[bit.len - 1] == ')';
    const held = if (translated) bit[2 .. bit.len - 1] else bit;

    if (held.len == 0) return false;
    if (string_literal_valid(held)) return true;
    if (held[0] == '_') return false;
    if (std.mem.find(u8, held, "._") != null) return false;
    return std.mem.findAny(u8, held, "+-") == null;
}

fn string_literal_valid(text: []const u8) bool {
    assert(text.len > 0);

    const quoted = text[0] == '"' or text[0] == '\'';

    if (!quoted) return false;
    return text[text.len - 1] == text[0];
}

fn load_valid(bits: []const []const u8) bool {
    assert(bits.len <= bit_count_max);

    if (bits.len >= 3) {
        if (std.mem.eql(u8, bits[bits.len - 2], "from")) {
            const library = library_of(bits[bits.len - 1]) orelse return true;

            for (bits[0 .. bits.len - 2]) |name| {
                if (!listed(library.members, name)) return false;
            }

            return true;
        }
    }

    for (bits) |word| {
        if (std.mem.eql(u8, word, "from")) return false;
    }

    return true;
}

fn library_of(name: []const u8) ?*const Library {
    assert(known_libraries.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    for (&known_libraries) |*library| {
        if (std.mem.eql(u8, library.name, name)) return library;
    }

    return null;
}

fn translate_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len == 0) return false;
    if (!expression_valid_with(bits[0], grammar)) return false;

    var seen: std.EnumSet(TranslateOption) = .empty;
    var index: usize = 1;

    for (0..bits.len) |_| {
        if (index >= bits.len) break;

        const option = std.meta.stringToEnum(TranslateOption, bits[index]) orelse return false;
        if (seen.contains(option)) return false;

        seen.insert(option);
        index += 1;

        if (option == .noop) continue;
        if (index >= bits.len) return false;

        const value = bits[index];

        index += 1;

        if (option == .context) {
            if (!translate_context_valid(value, grammar)) return false;
        }
    }

    return true;
}

fn translate_context_valid(value: []const u8, grammar: *const Grammar) bool {
    assert(value.len > 0);

    const reserved = std.mem.eql(u8, value, "as") or std.mem.eql(u8, value, "noop");

    if (reserved) return false;
    return expression_valid_with(value, grammar);
}

fn translation_walk(bits: []const []const u8, grammar: *const Grammar) Translation {
    assert(bits.len <= bit_count_max);

    var walked: Translation = .{ .seen = .empty, .valid = false };
    var index: usize = 0;

    for (0..bits.len + 1) |_| {
        if (index >= bits.len) break;

        const option = std.meta.stringToEnum(TranslationOption, bits[index]) orelse return walked;
        if (walked.seen.contains(option)) return walked;

        walked.seen.insert(option);
        index += 1;

        const consumed = translation_value(option, bits[index..], grammar) orelse return walked;

        index += consumed;
    }

    walked.valid = true;

    return walked;
}

fn translation_value(
    option: TranslationOption,
    rest: []const []const u8,
    grammar: *const Grammar,
) ?u32 {
    assert(rest.len <= bit_count_max);

    switch (option) {
        .asvar => {
            if (rest.len == 0) return null;
            return 1;
        },
        .context => {
            if (rest.len == 0) return null;
            if (!expression_valid_with(rest[0], grammar)) return null;
            return 1;
        },
        .count => {
            const read = keywords_read(rest, true, grammar);
            if (!read.valid) return null;
            if (read.key_first == null) return null;
            if (read.keys_differ) return null;

            assert(read.consumed <= rest.len);

            return read.consumed;
        },
        .trimmed => return 0,
        .with => {
            const read = keywords_read(rest, true, grammar);
            if (!read.valid) return null;
            if (read.key_first == null) return null;

            assert(read.consumed <= rest.len);

            return read.consumed;
        },
    }
}

fn choice_valid(choice: Arguments.Choice, bits: []const []const u8) bool {
    assert(choice.words.len > 0);
    assert(bits.len <= bit_count_max);

    if (bits.len == 0) return choice.optional;
    if (bits.len > 1) return false;
    return listed(choice.words, bits[0]);
}

fn without_variable(bits: []const []const u8) []const []const u8 {
    assert(bits.len <= bit_count_max);

    if (bits.len < 2) return bits;
    if (!std.mem.eql(u8, bits[bits.len - 2], "as")) return bits;
    return bits[0 .. bits.len - 2];
}

fn without_last(strip: *const TrailingStrip) []const []const u8 {
    assert(strip.bits.len <= bit_count_max);
    assert(strip.words.len > 0);

    if (strip.bits.len == 0) return strip.bits;
    if (!listed(strip.words, strip.bits[strip.bits.len - 1])) return strip.bits;
    return strip.bits[0 .. strip.bits.len - 1];
}

fn count_valid(count: Arguments.Count, bits: []const []const u8, grammar: *const Grammar) bool {
    if (count.max) |max| assert(count.min <= max);

    if (bits.len < count.min) return false;

    var held = bits;

    if (count.variable) {
        const fits = if (count.max) |max| bits.len == max + 2 else true;

        if (fits) held = without_variable(bits);
    }

    if (count.max) |max| {
        if (held.len > max) return false;
    }

    if (!count.expressions) return true;
    return expressions_valid(held, grammar);
}

fn cycle_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len == 0) return false;
    if (bits.len == 1) return true;
    if (bits.len <= 3) return expressions_valid(bits, grammar);

    if (std.mem.eql(u8, bits[bits.len - 3], "as")) {
        if (!std.mem.eql(u8, bits[bits.len - 1], "silent")) return false;

        return expressions_valid(bits[0 .. bits.len - 3], grammar);
    }

    return expressions_valid(without_variable(bits), grammar);
}

fn lorem_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    assert(bits.len <= bit_count_max);

    const unrandomized = without_last(&.{ .bits = bits, .words = &.{"random"} });
    const counted = without_last(&.{ .bits = unrandomized, .words = &lorem_methods });

    if (counted.len == 0) return true;
    if (counted.len > 1) return false;
    return expression_valid_with(counted[0], grammar);
}

fn partial_valid(bits: []const []const u8) bool {
    if (bits.len == 1) return true;
    if (bits.len == 2) return std.mem.eql(u8, bits[1], "inline");
    return false;
}

fn pattern_valid(
    pattern: Arguments.Pattern,
    bits: []const []const u8,
    grammar: *const Grammar,
) bool {
    assert(pattern.parts.len > 0);

    if (bits.len != pattern.parts.len) return false;

    for (pattern.parts, bits) |part, bit| {
        switch (part) {
            .expression => if (!expression_valid_with(bit, grammar)) return false,
            .name => {},
            .word => |word| if (!std.mem.eql(u8, word, bit)) return false,
        }
    }

    return true;
}

fn prefix_valid(bits: []const []const u8) bool {
    if (bits.len == 0) return true;
    if (!std.mem.eql(u8, bits[0], "as")) return false;
    return bits.len >= 2;
}

fn regroup_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len != 5) return false;
    if (!expression_valid_with(bits[0], grammar)) return false;
    if (!std.mem.eql(u8, bits[1], "by")) return false;
    if (!std.mem.eql(u8, bits[3], "as")) return false;

    var buffer: [1 << 12]u8 = undefined;
    const printed = std.mem.print(&buffer, "{s}.{s}", .{ bits[4], bits[2] });

    const joined = printed catch |err| switch (err) {
        error.NoSpaceLeft => return true,
    };

    return expression_valid_with(joined, grammar);
}

fn simple_valid(simple: Arguments.Simple, bits: []const []const u8, grammar: *const Grammar) bool {
    assert(simple.defaults <= simple.parameters.len);
    assert(simple.parameters.len <= parameter_count_max);
    assert(bits.len <= bit_count_max);

    const held = if (simple.variable) without_variable(bits) else bits;
    var handled: [parameter_count_max]bool = @splat(false);
    var positional_count: u32 = 0;
    var keyword_seen = false;

    for (held, 0..) |bit, index| {
        const keyworded = keyword_of(bit, grammar) != null;

        if (keyworded) {
            if (!simple_keyword_valid(simple, held[0..index], bit, &handled, grammar)) return false;

            keyword_seen = true;

            continue;
        }

        if (keyword_seen) return false;
        if (!expression_valid_with(bit, grammar)) return false;

        if (positional_count < simple.parameters.len) {
            handled[positional_count] = true;
        } else {
            if (!simple.variadic) return false;
        }

        positional_count += 1;
    }

    var unhandled: u32 = 0;

    for (handled[0..simple.parameters.len]) |done| {
        if (!done) unhandled += 1;
    }

    return unhandled <= simple.defaults;
}

fn simple_keyword_valid(
    simple: Arguments.Simple,
    earlier: []const []const u8,
    bit: []const u8,
    handled: *[parameter_count_max]bool,
    grammar: *const Grammar,
) bool {
    assert(simple.parameters.len <= handled.len);
    assert(earlier.len < bit_count_max);
    assert(bit.len > 0);

    const key = keyword_of(bit, grammar) orelse unreachable;
    const place = position_of(simple.parameters, key);

    if (place == null) {
        if (!simple.keywords) return false;
    }

    if (keyword_repeated(earlier, key, grammar)) return false;
    if (!expression_valid_with(bit[key.len + 1 ..], grammar)) return false;
    if (place) |found| handled[found] = true;

    return true;
}

fn static_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len == 0) return false;
    if (!expression_valid_with(bits[0], grammar)) return false;
    if (bits.len != 2) return true;
    return !std.mem.eql(u8, bits[0], "as");
}

fn url_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len == 0) return false;
    if (!expression_valid_with(bits[0], grammar)) return false;

    for (without_variable(bits[1..])) |bit| {
        const value = if (keyword_of(bit, grammar)) |key| bit[key.len + 1 ..] else bit;

        if (!expression_valid_with(value, grammar)) return false;
    }

    return true;
}

fn cache_valid(bits: []const []const u8, grammar: *const Grammar) bool {
    if (bits.len < 2) return false;

    var held = bits;
    const last = bits[bits.len - 1];
    const named = bits.len > 2 and std.mem.startsWith(u8, last, "using=");

    if (named) {
        if (!expression_valid_with(last["using=".len..], grammar)) return false;

        held = bits[0 .. bits.len - 1];
    }

    if (!expression_valid_with(held[0], grammar)) return false;
    return expressions_valid(held[2..], grammar);
}

fn listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len <= std.math.maxInt(u32));
    assert(word.len <= std.math.maxInt(u32));

    return position_of(words, word) != null;
}

fn position_of(words: []const []const u8, word: []const u8) ?u32 {
    assert(words.len <= std.math.maxInt(u32));
    assert(word.len <= std.math.maxInt(u32));

    for (words, 0..) |held, index| {
        if (std.mem.eql(u8, held, word)) {
            assert(index < words.len);

            return @intCast(index);
        }
    }

    return null;
}

test "a filter expression follows the grammar of Django's FilterExpression" {
    const valid = [_][]const u8{
        "a",
        "a.b.c",
        "a|upper",
        "a | upper",
        "a|date:\"Y\" |upper",
        "a|default:-1.5e3",
        "_(\"x\")|upper",
        "'x'",
        "1.",
        "-1",
        ".5",
        "1_000",
        "a.0",
    };

    const invalid = [_][]const u8{
        "a b",
        "a[0]",
        "a.b()",
        "a|",
        "|upper",
        "a|upper:",
        "a|default: 'x'",
        "a._b",
        "_a",
        "a-b",
        "a|default:_x",
        "'a",
    };

    for (valid) |text| try std.testing.expect(expression_valid(text));
    for (invalid) |text| try std.testing.expect(!expression_valid(text));
}

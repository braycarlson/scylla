const std = @import("std");
const assert = std.debug.assert;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const Arguments = Vocabulary.Arguments;
const RawTextTag = Vocabulary.RawTextTag;
const TagSpecification = Vocabulary.TagSpecification;

pub const vocabulary: Vocabulary = .{
    .dialect = .django,
    .end_prefix = "end",
    .extends_tags = &.{"extends"},
    .only_word = "only",
    .raw_text_tags = &raw_text_tags,
    .specifications = &specifications,
    .template_imports = &.{ "extends", "include" },
};

const raw_text_tags = [_]RawTextTag{
    .{ .body = .comment, .end = "endcomment", .name = "comment", .stage = .parser },
    .{ .body = .markup, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
};

const switch_words = [_][]const u8{ "on", "off" };

const template_tag_words = [_][]const u8{
    "openblock",
    "closeblock",
    "openvariable",
    "closevariable",
    "openbrace",
    "closebrace",
    "opencomment",
    "closecomment",
};

const variable_parts = [_]Arguments.Part{ .{ .word = "as" }, .name };

const language_parts = [_]Arguments.Part{
    .{ .word = "for" },
    .expression,
    .{ .word = "as" },
    .name,
};

const plural = [_]Vocabulary.Intermediate{
    .{ .arguments = .none, .keyword = "count", .name = "plural" },
};

const variable_shape: Arguments = .{ .pattern = .{ .parts = &variable_parts, .words = true } };
const language_shape: Arguments = .{ .pattern = .{ .parts = &language_parts, .words = false } };
const expression_one: Arguments = .{ .count = .{ .expressions = true, .max = 1, .min = 1 } };

const specifications = [_]TagSpecification{
    .{
        .arguments = .{ .choice = .{ .optional = false, .words = &switch_words } },
        .name = "autoescape",
    },
    .{
        .arguments = .{ .count = .{ .max = 1, .min = 1, .words = true } },
        .closer = .named,
        .name = "block",
        .render = .slot,
        .unique = true,
    },
    .{
        .arguments = .translation,
        .body = .text,
        .closer = .bare,
        .intermediates = &plural,
        .name = "blocktrans",
    },
    .{
        .arguments = .translation,
        .body = .text,
        .closer = .bare,
        .intermediates = &plural,
        .name = "blocktranslate",
    },
    .{ .arguments = .cache, .name = "cache" },
    .{ .closer = .bare, .name = "comment" },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 1,
                .keywords = false,
                .parameters = &.{"media"},
                .variadic = false,
            },
        },
        .closer = .none,
        .name = "csp_nonce_attr",
    },
    .{ .closer = .none, .name = "csrf_token" },
    .{ .arguments = .cycle, .closer = .none, .name = "cycle" },
    .{ .closer = .none, .name = "debug" },
    .{ .arguments = .extends, .closer = .none, .name = "extends" },
    .{ .arguments = .filter, .name = "filter" },
    .{
        .arguments = .{
            .count = .{ .expressions = true, .max = null, .min = 1, .variable = true },
        },
        .closer = .none,
        .name = "firstof",
    },
    .{
        .arguments = .loop,
        .intermediates = &.{
            .{ .arguments = .none, .arguments_close = true, .name = "empty" },
        },
        .name = "for",
        .repetition = .repeated,
    },
    .{ .arguments = variable_shape, .closer = .none, .name = "get_available_languages" },
    .{ .arguments = variable_shape, .closer = .none, .name = "get_current_language" },
    .{ .arguments = variable_shape, .closer = .none, .name = "get_current_language_bidi" },
    .{ .arguments = variable_shape, .closer = .none, .name = "get_current_timezone" },
    .{ .arguments = language_shape, .closer = .none, .name = "get_language_info" },
    .{ .arguments = language_shape, .closer = .none, .name = "get_language_info_list" },
    .{ .arguments = .prefix, .closer = .none, .name = "get_media_prefix" },
    .{ .arguments = .prefix, .closer = .none, .name = "get_static_prefix" },
    .{
        .arguments = .expression,
        .closer = .bare,
        .intermediates = &.{
            .{ .arguments = .expression, .name = "elif", .repeats = true },
            .{ .arguments = .none, .name = "else" },
        },
        .item_first = "forloop.first",
        .item_last = "forloop.last",
        .name = "if",
        .repetition = .optional,
    },
    .{
        .arguments = .{ .count = .{ .expressions = true, .max = null, .min = 0 } },
        .intermediates = &.{
            .{ .arguments = .none, .arguments_close = true, .name = "else" },
        },
        .name = "ifchanged",
        .repetition = .changed,
    },
    .{ .arguments = .include, .closer = .none, .name = "include" },
    .{ .arguments = expression_one, .name = "language" },
    .{ .arguments = .load, .closer = .none, .name = "load" },
    .{
        .arguments = .{ .choice = .{ .optional = true, .words = &switch_words } },
        .name = "localize",
    },
    .{
        .arguments = .{ .choice = .{ .optional = true, .words = &switch_words } },
        .name = "localtime",
    },
    .{ .arguments = .lorem, .closer = .none, .name = "lorem" },
    .{
        .arguments = .{ .count = .{ .max = 1, .min = 1, .variable = true } },
        .closer = .none,
        .name = "now",
    },
    .{
        .arguments = .{ .count = .{ .max = 1, .min = 1 } },
        .closer = .none,
        .name = "partial",
    },
    .{
        .arguments = .partial,
        .closer = .named,
        .name = "partialdef",
        .render = .isolated_unless_inline,
        .unique = true,
    },
    .{
        .arguments = .{
            .simple = .{
                .defaults = 0,
                .keywords = true,
                .parameters = &.{},
                .variadic = true,
            },
        },
        .closer = .none,
        .name = "querystring",
    },
    .{ .arguments = .regroup, .closer = .none, .name = "regroup" },
    .{ .arguments = .cycle_reset, .closer = .none, .name = "resetcycle" },
    .{ .name = "spaceless" },
    .{ .arguments = .static, .closer = .none, .name = "static" },
    .{
        .arguments = .{ .choice = .{ .optional = false, .words = &template_tag_words } },
        .closer = .none,
        .name = "templatetag",
    },
    .{ .arguments = expression_one, .name = "timezone" },
    .{ .arguments = .translate, .closer = .none, .name = "trans" },
    .{ .arguments = .translate, .closer = .none, .name = "translate" },
    .{ .arguments = .url, .closer = .none, .name = "url" },
    .{ .name = "verbatim" },
    .{
        .arguments = .{
            .count = .{ .expressions = true, .max = 3, .min = 3, .variable = true },
        },
        .closer = .none,
        .name = "widthratio",
    },
    .{ .arguments = .assignments, .name = "with" },
};

comptime {
    for (specifications[0 .. specifications.len - 1], specifications[1..]) |left, right| {
        assert(std.mem.order(u8, left.name, right.name) == .lt);
    }

    for (specifications) |specification| {
        if (!specification.opens()) assert(specification.intermediates.len == 0);
        if (specification.unique) assert(specification.closer == .named);
    }
}

test vocabulary {
    const specification = vocabulary.specification_of("if").?;
    const arguments: Arguments = specification.arguments;

    try std.testing.expect(arguments == .expression);
    try std.testing.expect(vocabulary.pairs());
    try std.testing.expect(vocabulary.intermediate_named("plural"));
    try std.testing.expect(!vocabulary.specification_of("include").?.opens());
    try std.testing.expectEqual(Vocabulary.Dialect.django, vocabulary.dialect);
}

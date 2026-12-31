const std = @import("std");
const assert = std.debug.assert;
const stdlib = @import("../python.zig").stdlib;

pub const Vocabulary = struct {
    dialect: Dialect,
    end_prefix: ?[]const u8,
    extends_tags: []const []const u8,
    only_word: ?[]const u8,
    python_version: PythonVersion = .py310,
    raw_text_tags: []const RawTextTag,
    specifications: []const TagSpecification,
    template_imports: []const []const u8,

    pub const PythonVersion = stdlib.PythonVersion;

    pub const Dialect = enum {
        html,
        django,
    };

    pub const RawTextTag = struct {
        body: Body,
        end: []const u8,
        name: []const u8,
        stage: Stage,

        pub const Body = enum {
            comment,
            markup,
            text,
        };

        pub const Stage = enum {
            lexer,
            parser,
        };
    };

    pub const Arguments = union(enum) {
        admin_log,
        any,
        assignments,
        cache,
        choice: Choice,
        count: Count,
        cycle,
        cycle_reset,
        expression,
        extends,
        filter,
        flatpages,
        include,
        load,
        lorem,
        loop,
        none,
        partial,
        pattern: Pattern,
        prefix,
        regroup,
        simple: Simple,
        static,
        translate,
        translation,
        url,

        pub const Choice = struct {
            optional: bool,
            words: []const []const u8,
        };

        pub const Count = struct {
            expressions: bool = false,
            max: ?u32,
            min: u32,
            variable: bool = false,
            words: bool = false,
        };

        pub const Part = union(enum) {
            expression,
            name,
            word: []const u8,
        };

        pub const Pattern = struct {
            parts: []const Part,
            words: bool,
        };

        pub const Simple = struct {
            defaults: u32,
            keywords: bool,
            parameters: []const []const u8,
            variable: bool = true,
            variadic: bool,
        };
    };

    pub const Intermediate = struct {
        arguments: Arguments = .any,
        arguments_close: bool = false,
        keyword: ?[]const u8 = null,
        name: []const u8,
        repeats: bool = false,
    };

    pub const Repetition = enum {
        changed,
        optional,
        repeated,
        required,
    };

    pub const TagSpecification = struct {
        arguments: Arguments = .any,
        body: Body = .template,
        closer: Closer = .any,
        intermediates: []const Intermediate = &.{},
        item_first: ?[]const u8 = null,
        item_last: ?[]const u8 = null,
        name: []const u8,
        render: Render = .in_place,
        repetition: Repetition = .required,
        unique: bool = false,

        pub const Body = enum {
            template,
            text,
        };

        pub const Closer = enum {
            any,
            bare,
            named,
            none,
        };

        pub const Render = enum {
            in_place,
            isolated_unless_inline,
            slot,
        };

        pub fn intermediate_of(
            specification: *const TagSpecification,
            name: []const u8,
        ) ?u32 {
            assert(name.len > 0);
            assert(specification.intermediates.len <= std.math.maxInt(u32));

            for (specification.intermediates, 0..) |intermediate, index| {
                if (std.mem.eql(u8, intermediate.name, name)) {
                    assert(index < specification.intermediates.len);

                    return @intCast(index);
                }
            }

            return null;
        }

        pub fn opens(specification: *const TagSpecification) bool {
            const result = specification.closer != .none;

            if (!result) assert(specification.intermediates.len == 0);

            return result;
        }
    };

    pub const empty: Vocabulary = .{
        .dialect = .html,
        .end_prefix = null,
        .extends_tags = &.{},
        .only_word = null,
        .raw_text_tags = &.{},
        .specifications = &.{},
        .template_imports = &.{},
    };

    pub fn intermediate_named(vocabulary: *const Vocabulary, name: []const u8) bool {
        assert(name.len > 0);
        assert(vocabulary.specifications.len <= std.math.maxInt(u32));

        for (vocabulary.specifications) |*specification| {
            if (specification.intermediate_of(name) != null) return true;
        }

        return false;
    }

    pub fn pairs(vocabulary: *const Vocabulary) bool {
        const result = vocabulary.end_prefix != null or vocabulary.specifications.len > 0;

        if (vocabulary.end_prefix) |prefix| assert(prefix.len > 0);

        return result;
    }

    pub fn specification_of(
        vocabulary: *const Vocabulary,
        name: []const u8,
    ) ?*const TagSpecification {
        assert(name.len > 0);
        assert(vocabulary.specifications.len <= std.math.maxInt(u32));

        for (vocabulary.specifications) |*specification| {
            if (std.mem.eql(u8, specification.name, name)) return specification;
        }

        return null;
    }

    pub fn text_terminates(vocabulary: *const Vocabulary, name: []const u8) bool {
        assert(name.len > 0);
        assert(vocabulary.specifications.len <= std.math.maxInt(u32));

        for (vocabulary.specifications) |*specification| {
            if (specification.body != .text) continue;
            if (specification.intermediate_of(name) != null) return true;

            const prefix = vocabulary.end_prefix orelse continue;
            if (!std.mem.startsWith(u8, name, prefix)) continue;
            if (std.mem.eql(u8, name[prefix.len..], specification.name)) return true;
        }

        return false;
    }
};

test Vocabulary {
    const django: Vocabulary = .{
        .dialect = .html,
        .end_prefix = "end",
        .extends_tags = &.{"extends"},
        .only_word = "only",
        .raw_text_tags = &.{
            .{ .body = .text, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
        },
        .specifications = &.{
            .{
                .intermediates = &.{
                    .{ .arguments = .expression, .name = "elif", .repeats = true },
                    .{ .arguments = .none, .name = "else" },
                },
                .name = "if",
            },
            .{ .closer = .none, .name = "csrf_token" },
        },
        .template_imports = &.{ "extends", "include" },
    };

    const specification = django.specification_of("if") orelse return error.TestUnexpectedResult;
    const simple = django.specification_of("csrf_token") orelse return error.TestUnexpectedResult;

    try std.testing.expectEqual(2, specification.intermediates.len);
    try std.testing.expectEqual(1, specification.intermediate_of("else"));
    try std.testing.expect(specification.intermediate_of("empty") == null);
    try std.testing.expect(specification.opens());
    try std.testing.expect(!simple.opens());
    try std.testing.expect(django.intermediate_named("elif"));
    try std.testing.expect(!django.intermediate_named("endif"));
    try std.testing.expect(django.specification_of("for") == null);
    try std.testing.expect(Vocabulary.empty.specification_of("if") == null);
    try std.testing.expect(django.pairs());
    try std.testing.expect(!Vocabulary.empty.pairs());
    try std.testing.expectEqual(Vocabulary.Dialect.html, Vocabulary.empty.dialect);
}

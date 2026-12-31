const std = @import("std");
const assert = std.debug.assert;
const Tag = @import("parse_error.zig").Tag;
const unicode = @import("../../text.zig").unicode;

pub const ExpressionDirective = enum {
    basic,
    check,
    column_major,
    force_inline,
    force_no_inline,
    must_tail,
    partial,
    relative,
    row_major,
    simd,
    soa,
    sparse,
    type_tag,
};

pub const FieldPrefix = enum {
    any_int,
    by_pointer,
    c_vararg,
    const_tag,
    no_alias,
    no_broadcast,
    no_capture,
    subtype,
    using,
};

pub const ImportKind = enum {
    library,
    package,
};

pub const ProcedureTag = enum {
    bounds_check,
    no_bounds_check,
    no_type_assert,
    optional_allocator_error,
    optional_ok,
    require_results,
    type_assert,
};

pub const RecordTag = enum {
    align_tag,
    all_or_none,
    field_align_max,
    field_align_min,
    maybe,
    no_nil,
    packed_tag,
    raw_union,
    shared_nil,
    simple,

    pub fn has_value(tag: RecordTag) bool {
        return switch (tag) {
            .align_tag, .field_align_max, .field_align_min => true,
            else => false,
        };
    }
};

pub const StatementDirective = enum {
    assert_or_panic,
    bounds_check,
    define,
    force_inline,
    force_no_inline,
    include,
    must_tail,
    no_bounds_check,
    no_type_assert,
    partial,
    reverse,
    type_assert,
    unknown,
    unroll,
};

const FeatureFlag = enum(u8) {
    dynamic_literals,
    force_type_assert,
    global_context,
    idbz_all_bits,
    idbz_self,
    idbz_trap,
    idbz_zero,
    using_statement,
};

const OSPlatformCheck = enum {
    invalid_subtarget,
    not_os,
    valid,
};

const division_flags: std.EnumSet(FeatureFlag) = .initMany(&.{
    .idbz_all_bits,
    .idbz_self,
    .idbz_trap,
    .idbz_zero,
});

const byte_order_mark: []const u8 = "\u{FEFF}";
const import_illegal: []const u8 = "\"'`\t\r\n\x0B\x0C\\!$%^&*()=[]{};:#|,<>?";
const unicode_max: u32 = 0x10FFFF;

const arch_names = [_][]const u8{
    "amd64",
    "arm32",
    "arm64",
    "i386",
    "riscv64",
    "wasm32",
    "wasm64p32",
};

const calling_conventions = std.StaticStringMap(void).initComptime(.{
    .{ "c", {} },
    .{ "cdecl", {} },
    .{ "contextless", {} },
    .{ "fast", {} },
    .{ "fastcall", {} },
    .{ "naked", {} },
    .{ "none", {} },
    .{ "odin", {} },
    .{ "preserve/all", {} },
    .{ "preserve/most", {} },
    .{ "preserve/none", {} },
    .{ "std", {} },
    .{ "stdcall", {} },
    .{ "system", {} },
    .{ "sysv", {} },
    .{ "win64", {} },
});

const expression_directives = std.StaticStringMap(ExpressionDirective).initComptime(.{
    .{ "bounds_check", .check },
    .{ "column_major", .column_major },
    .{ "force_inline", .force_inline },
    .{ "force_no_inline", .force_no_inline },
    .{ "must_tail", .must_tail },
    .{ "no_bounds_check", .check },
    .{ "no_type_assert", .check },
    .{ "partial", .partial },
    .{ "relative", .relative },
    .{ "row_major", .row_major },
    .{ "simd", .simd },
    .{ "soa", .soa },
    .{ "sparse", .sparse },
    .{ "type", .type_tag },
    .{ "type_assert", .check },
});

const feature_flags = std.StaticStringMap(FeatureFlag).initComptime(.{
    .{ "dynamic-literals", .dynamic_literals },
    .{ "force-type-assert", .force_type_assert },
    .{ "global-context", .global_context },
    .{ "integer-division-by-zero:all-bits", .idbz_all_bits },
    .{ "integer-division-by-zero:self", .idbz_self },
    .{ "integer-division-by-zero:trap", .idbz_trap },
    .{ "integer-division-by-zero:zero", .idbz_zero },
    .{ "using-stmt", .using_statement },
});

const field_prefixes = std.StaticStringMap(FieldPrefix).initComptime(.{
    .{ "any_int", .any_int },
    .{ "by_ptr", .by_pointer },
    .{ "c_vararg", .c_vararg },
    .{ "const", .const_tag },
    .{ "no_alias", .no_alias },
    .{ "no_broadcast", .no_broadcast },
    .{ "no_capture", .no_capture },
    .{ "subtype", .subtype },
});

const os_names = [_][]const u8{
    "darwin",
    "freebsd",
    "freestanding",
    "js",
    "linux",
    "netbsd",
    "openbsd",
    "orca",
    "wasi",
    "windows",
};

const procedure_tags = std.StaticStringMap(ProcedureTag).initComptime(.{
    .{ "bounds_check", .bounds_check },
    .{ "no_bounds_check", .no_bounds_check },
    .{ "no_type_assert", .no_type_assert },
    .{ "optional_allocator_error", .optional_allocator_error },
    .{ "optional_ok", .optional_ok },
    .{ "require_results", .require_results },
    .{ "type_assert", .type_assert },
});

const statement_directives = std.StaticStringMap(StatementDirective).initComptime(.{
    .{ "assert", .assert_or_panic },
    .{ "bounds_check", .bounds_check },
    .{ "define", .define },
    .{ "force_inline", .force_inline },
    .{ "force_no_inline", .force_no_inline },
    .{ "include", .include },
    .{ "must_tail", .must_tail },
    .{ "no_bounds_check", .no_bounds_check },
    .{ "no_type_assert", .no_type_assert },
    .{ "panic", .assert_or_panic },
    .{ "partial", .partial },
    .{ "reverse", .reverse },
    .{ "type_assert", .type_assert },
    .{ "unroll", .unroll },
});

const struct_tags = std.StaticStringMap(RecordTag).initComptime(.{
    .{ "align", .align_tag },
    .{ "all_or_none", .all_or_none },
    .{ "field_align", .field_align_min },
    .{ "max_field_align", .field_align_max },
    .{ "min_field_align", .field_align_min },
    .{ "packed", .packed_tag },
    .{ "raw_union", .raw_union },
    .{ "simple", .simple },
});

const subtarget_names = [_][]const u8{
    "android",
    "default",
    "generic",
    "ios",
    "iphone",
    "iphonesimulator",
    "playdate",
};

const union_tags = std.StaticStringMap(RecordTag).initComptime(.{
    .{ "align", .align_tag },
    .{ "maybe", .maybe },
    .{ "no_nil", .no_nil },
    .{ "shared_nil", .shared_nil },
});

const vet_flags = std.StaticStringMap(void).initComptime(.{
    .{ "cast", {} },
    .{ "deprecated", {} },
    .{ "explicit-allocators", {} },
    .{ "semicolon", {} },
    .{ "shadowing", {} },
    .{ "style", {} },
    .{ "tabs", {} },
    .{ "unused", {} },
    .{ "unused-imports", {} },
    .{ "unused-procedures", {} },
    .{ "unused-variables", {} },
    .{ "using-param", {} },
    .{ "using-stmt", {} },
});

pub fn expression_directive_of(name: []const u8) ExpressionDirective {
    assert(name.len <= std.math.maxInt(u32));

    const held = expression_directives.get(name) orelse .basic;

    if (std.mem.eql(u8, name, "type")) assert(held == .type_tag);

    return held;
}

pub fn field_prefix_of(name: []const u8) ?FieldPrefix {
    assert(name.len <= std.math.maxInt(u32));

    const held = field_prefixes.get(name);

    if (std.mem.eql(u8, name, "subtype")) assert(held == .subtype);

    return held;
}

pub fn file_tag_fault(text: []const u8) ?Tag {
    assert(text.len <= std.math.maxInt(u32));
    assert(std.mem.startsWith(u8, text, "#+"));

    const trimmed = trim_whitespace(text[2..]);

    if (std.mem.startsWith(u8, trimmed, "build-project-name")) {
        return build_project_name_fault(trimmed["build-project-name".len..]);
    }

    if (std.mem.startsWith(u8, trimmed, "build")) return build_tag_fault(trimmed);
    if (std.mem.startsWith(u8, trimmed, "vet")) return vet_tag_fault(trimmed);
    if (std.mem.startsWith(u8, trimmed, "test")) return null;
    if (std.mem.startsWith(u8, trimmed, "ignore")) return null;
    if (std.mem.startsWith(u8, trimmed, "private")) return null;
    if (std.mem.startsWith(u8, trimmed, "feature")) return feature_tag_fault(trimmed);
    if (std.mem.eql(u8, trimmed, "lazy")) return null;
    if (std.mem.eql(u8, trimmed, "no-instrumentation")) return null;
    return .file_tag_unknown;
}

pub fn import_path_fault(path: []const u8, kind: ImportKind) ?Tag {
    assert(path.len <= std.math.maxInt(u32));

    if (is_path_absolute(path)) return .import_path_invalid;

    const colon = std.mem.findScalar(u8, path, ':');
    if (colon == 0) return .import_collection_missing;

    const collection = path[0 .. colon orelse 0];
    const rest = if (colon) |index| path[index + 1 ..] else path;

    if (is_path_absolute(rest)) return .import_path_invalid;
    if (!is_path_valid(rest)) return .import_path_invalid;

    if (std.mem.eql(u8, collection, "system")) {
        return if (kind == .package) .import_collection_system else null;
    }

    if (!is_import_reserved(rest)) return null;
    if (std.mem.eql(u8, collection, "base")) return null;
    if (std.mem.eql(u8, collection, "core")) return null;
    return .import_collection_base;
}

pub fn is_asm_attribute(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, name, "align_stack")) return true;
    if (std.mem.eql(u8, name, "pure")) return true;
    return std.mem.eql(u8, name, "volatile");
}

pub fn is_calling_convention(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;
    return calling_conventions.has(text[1 .. text.len - 1]);
}

pub fn is_reserved_package_name(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, name, "_")) return true;
    return is_import_reserved(name);
}

pub fn is_type_opener_directive(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    const held = switch (expression_directive_of(name)) {
        .column_major, .row_major, .simd, .soa, .sparse, .type_tag => true,
        else => false,
    };

    if (std.mem.eql(u8, name, "simd")) assert(held);

    return held;
}

pub fn procedure_tag_of(name: []const u8) ?ProcedureTag {
    assert(name.len <= std.math.maxInt(u32));

    const held = procedure_tags.get(name);

    if (std.mem.eql(u8, name, "optional_ok")) assert(held == .optional_ok);

    return held;
}

pub fn statement_directive_of(name: []const u8) ?StatementDirective {
    assert(name.len <= std.math.maxInt(u32));

    const held = statement_directives.get(name);

    if (std.mem.eql(u8, name, "partial")) assert(held == .partial);

    return held;
}

pub fn struct_tag_of(name: []const u8) ?RecordTag {
    assert(name.len <= std.math.maxInt(u32));

    const held = struct_tags.get(name);

    if (std.mem.eql(u8, name, "packed")) assert(held == .packed_tag);

    return held;
}

pub fn union_tag_of(name: []const u8) ?RecordTag {
    assert(name.len <= std.math.maxInt(u32));

    const held = union_tags.get(name);

    if (std.mem.eql(u8, name, "no_nil")) assert(held == .no_nil);

    return held;
}

fn build_group_fault(rest: *[]const u8) ?Tag {
    assert(rest.*.len <= std.math.maxInt(u32));

    var is_arch_seen = false;
    var is_system_seen = false;
    var platform_count: u32 = 0;

    for (0..rest.*.len + 1) |_| {
        if (rest.*.len == 0) break;

        const token = trim_whitespace(
            tag_token_next(rest, .{ .allow_colon = true, .allow_hyphen = false }),
        );

        if (token.len == 0) break;
        if (std.mem.eql(u8, token, ",")) break;

        const item = strip_bang(token) orelse return .file_tag_negation_empty;
        if (std.mem.eql(u8, item, "ignore")) continue;
        if (std.mem.eql(u8, item, "bedrock")) continue;

        const system = os_platform_check(item);
        const is_arch = name_in_ignore_case(&arch_names, item);
        const is_system = system == .valid;

        platform_count += 1;

        if (platform_count > 2) return .file_tag_platform_separator;

        if (is_system) {
            if (is_system_seen) return .file_tag_platform_separator;
        }

        if (is_arch) {
            if (is_arch_seen) return .file_tag_platform_separator;
        }

        if (system == .invalid_subtarget) return .file_tag_subtarget_invalid;

        const is_known = is_system or is_arch;
        if (!is_known) return .file_tag_platform_invalid;

        is_arch_seen = is_arch_seen or is_arch;
        is_system_seen = is_system_seen or is_system;
    }

    assert(platform_count <= 2);

    return null;
}

fn build_project_name_fault(input: []const u8) ?Tag {
    assert(input.len <= std.math.maxInt(u32));

    var rest = trim_whitespace(input);

    for (0..rest.len + 1) |_| {
        if (rest.len == 0) break;

        const token = trim_whitespace(
            tag_token_next(&rest, .{ .allow_colon = true, .allow_hyphen = false }),
        );

        if (token.len == 0) continue;
        if (std.mem.eql(u8, token, ",")) continue;
        if (strip_bang(token) == null) return .file_tag_negation_empty;
    }

    assert(rest.len == 0);

    return null;
}

fn build_tag_fault(trimmed: []const u8) ?Tag {
    assert(std.mem.startsWith(u8, trimmed, "build"));

    if (space_missing_after(&.{ .prefix = "build", .trimmed = trimmed })) {
        return .file_tag_space_missing;
    }

    var rest = trim_whitespace(trimmed["build".len..]);

    for (0..rest.len + 1) |_| {
        if (rest.len == 0) break;
        if (build_group_fault(&rest)) |fault| return fault;
    }

    assert(rest.len == 0);

    return null;
}

fn feature_tag_fault(trimmed: []const u8) ?Tag {
    assert(std.mem.startsWith(u8, trimmed, "feature"));

    if (space_missing_after(&.{ .prefix = "feature", .trimmed = trimmed })) {
        return .file_tag_space_missing;
    }

    var rest = trim_whitespace(trimmed["feature".len..]);
    var enabled: std.EnumSet(FeatureFlag) = .empty;
    var disabled: std.EnumSet(FeatureFlag) = .empty;

    for (0..rest.len + 1) |_| {
        if (rest.len == 0) break;

        const token = trim_whitespace(
            tag_token_next(&rest, .{ .allow_colon = true, .allow_hyphen = true }),
        );

        if (token.len == 0) break;

        const item = strip_bang(token) orelse return .file_tag_negation_empty;
        const flag = feature_flags.get(item) orelse return .file_tag_feature_invalid;

        if (token[0] == '!') {
            if (is_unnottable_feature(flag)) return .file_tag_feature_negated;

            disabled.insert(flag);
        } else {
            enabled.insert(flag);
        }
    }

    const division = enabled.differenceWith(disabled).intersectWith(division_flags);
    return if (division.count() > 1) .file_tag_feature_conflict else null;
}

fn is_import_reserved(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, name, "builtin")) return true;
    return std.mem.eql(u8, name, "intrinsics");
}

fn is_path_absolute(path: []const u8) bool {
    assert(path.len <= std.math.maxInt(u32));

    if (std.mem.startsWith(u8, path, "/")) return true;
    if (path.len < 3) return false;
    if (!std.ascii.isAlphabetic(path[0])) return false;
    if (path[1] != ':') return false;
    return path[2] == '/' or path[2] == '\\';
}

fn is_path_valid(path: []const u8) bool {
    assert(path.len <= std.math.maxInt(u32));

    if (path.len == 0) return false;
    if (std.mem.findAny(u8, path, import_illegal) != null) return false;
    if (std.mem.findPos(u8, path, 1, byte_order_mark) != null) return false;
    return std.unicode.utf8ValidateSlice(path);
}

fn is_tag_word_codepoint(
    codepoint: u21,
    options: struct { allow_colon: bool, allow_hyphen: bool },
) bool {
    assert(codepoint <= unicode_max);

    if (codepoint < 0x80) {
        const byte: u8 = @intCast(codepoint);
        if (std.ascii.isAlphanumeric(byte)) return true;

        if (options.allow_hyphen) {
            if (byte == '-') return true;
        }

        if (options.allow_colon) {
            if (byte == ':') return true;
        }

        return false;
    }

    return unicode.is_alphanumeric(codepoint);
}

fn is_unnottable_feature(flag: FeatureFlag) bool {
    return switch (flag) {
        .idbz_all_bits, .idbz_trap, .idbz_zero => true,
        else => false,
    };
}

fn name_in_ignore_case(names: []const []const u8, target: []const u8) bool {
    assert(names.len > 0);
    assert(target.len <= std.math.maxInt(u32));

    for (names) |name| {
        if (std.ascii.eqlIgnoreCase(name, target)) return true;
    }

    return false;
}

fn os_platform_check(item: []const u8) OSPlatformCheck {
    assert(item.len > 0);
    assert(item.len <= std.math.maxInt(u32));

    const colon = std.mem.findScalar(u8, item, ':');
    const os_name = if (colon) |position| item[0..position] else item;
    const subtarget = if (colon) |position| item[position + 1 ..] else "";

    if (subtarget.len > 0) {
        if (!name_in_ignore_case(&subtarget_names, subtarget)) return .invalid_subtarget;
    }

    if (name_in_ignore_case(&os_names, os_name)) return .valid;
    return .not_os;
}

fn space_missing_after(options: *const struct { prefix: []const u8, trimmed: []const u8 }) bool {
    assert(options.trimmed.len >= options.prefix.len);
    assert(std.mem.startsWith(u8, options.trimmed, options.prefix));

    if (options.trimmed.len == options.prefix.len) return false;

    const rest = trim_whitespace(options.trimmed[options.prefix.len..]);
    return options.trimmed[options.prefix.len] != ' ' and rest.len != 0;
}

fn strip_bang(token: []const u8) ?[]const u8 {
    assert(token.len > 0);
    assert(token.len <= std.math.maxInt(u32));

    if (token[0] != '!') return token;
    if (token.len == 1) return null;
    return token[1..];
}

fn tag_token_next(
    rest: *[]const u8,
    options: struct { allow_colon: bool, allow_hyphen: bool },
) []const u8 {
    assert(rest.*.len <= std.math.maxInt(u32));

    const input = trim_whitespace(rest.*);
    var cursor: usize = 0;

    for (0..input.len) |_| {
        if (cursor >= input.len) break;

        const byte = input[cursor];
        const width = if (byte < 0x80) 1 else utf8_sequence_width(byte) orelse 1;
        const step = if (cursor + width <= input.len) width else 1;
        const codepoint = utf8_decode_slice(input[cursor..][0..step]) orelse 0xFFFD;
        const leading_bang = cursor == 0 and codepoint == '!';

        const word = leading_bang or is_tag_word_codepoint(codepoint, .{
            .allow_colon = options.allow_colon,
            .allow_hyphen = options.allow_hyphen,
        });

        if (!word) {
            const cut = @max(@max(cursor, step), 1);

            rest.* = input[cut..];

            return input[0..cut];
        }

        cursor += step;
    }

    assert(cursor == input.len);

    rest.* = "";

    return input;
}

fn trim_whitespace(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const trimmed = std.mem.trim(u8, text, " \t\r\n");

    assert(trimmed.len <= text.len);

    return trimmed;
}

fn utf8_decode_slice(slice: []const u8) ?u21 {
    assert(slice.len >= 1);
    assert(slice.len <= 4);

    return std.unicode.utf8Decode(slice) catch |err| switch (err) {
        error.Utf8CodepointTooLarge,
        error.Utf8EncodesSurrogateHalf,
        error.Utf8ExpectedContinuation,
        error.Utf8OverlongEncoding,
        => null,
    };
}

fn utf8_sequence_width(byte: u8) ?usize {
    assert(byte >= 0x80);

    const width = std.unicode.utf8ByteSequenceLength(byte) catch |err| switch (err) {
        error.Utf8InvalidStartByte => return null,
    };

    assert(width >= 2);
    assert(width <= 4);

    return width;
}

fn vet_tag_fault(trimmed: []const u8) ?Tag {
    assert(std.mem.startsWith(u8, trimmed, "vet"));

    if (space_missing_after(&.{ .prefix = "vet", .trimmed = trimmed })) {
        return .file_tag_space_missing;
    }

    var rest = trim_whitespace(trimmed["vet".len..]);

    for (0..rest.len + 1) |_| {
        if (rest.len == 0) break;

        const token = trim_whitespace(
            tag_token_next(&rest, .{ .allow_colon = false, .allow_hyphen = true }),
        );

        if (token.len == 0) break;

        const item = strip_bang(token) orelse return .file_tag_negation_empty;
        if (!vet_flags.has(item)) return .file_tag_vet_invalid;
    }

    return null;
}

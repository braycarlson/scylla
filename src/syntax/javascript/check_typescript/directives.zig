const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const Tree = TreeType(Kind);

pub fn check(context: *const Context, tree: *Tree, outcome: *Structure) void {
    assert(context.dialect.typed());
    assert(context.tokens.len == context.raw.len);

    for (0..context.tokens.len) |index| {
        const position: u32 = @intCast(index);
        if (context.raw[position] != .comment) break;

        check_comment(context, tree, outcome, position);
    }
}

fn check_comment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    position: u32,
) void {
    assert(position < context.tokens.len);
    assert(context.raw[position] == .comment);

    const text = context.token_text(position);
    if (!is_reference_directive(text)) return;

    if (named_argument(&.{ .name = "no-default-lib", .text = text })) |value| {
        if (std.mem.eql(u8, value, "true")) return;
    }

    if (named_argument(&.{ .name = "types", .text = text }) != null) {
        if (named_argument(&.{ .name = "resolution-mode", .text = text })) |mode| {
            const invalid = mode.len > 0 and !valid_resolution_mode(mode);

            if (invalid) {
                context.record_at(tree, outcome, .invalid_directive, position);
            }
        }

        return;
    }

    if (named_argument(&.{ .name = "lib", .text = text }) != null) return;
    if (named_argument(&.{ .name = "path", .text = text }) != null) return;

    context.record_at(tree, outcome, .invalid_directive, position);
}

fn is_reference_directive(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (!std.mem.startsWith(u8, text, "///")) return false;

    var cursor: usize = 3;

    while (cursor < text.len) : (cursor += 1) {
        if (!is_space(text[cursor])) break;
    }

    if (cursor >= text.len) return false;
    if (text[cursor] != '<') return false;

    cursor += 1;

    const tag = "reference";
    if (cursor + tag.len >= text.len) return false;
    if (!std.ascii.eqlIgnoreCase(text[cursor .. cursor + tag.len], tag)) return false;

    cursor += tag.len;

    assert(cursor < text.len);

    if (!is_space(text[cursor])) return false;
    return std.mem.findPos(u8, text, cursor, "/>") != null;
}

fn named_argument(options: *const struct { name: []const u8, text: []const u8 }) ?[]const u8 {
    assert(options.name.len > 0);
    assert(options.text.len <= std.math.maxInt(u32));

    const close = std.mem.find(u8, options.text, "/>") orelse return null;
    const region = options.text[0..close];
    var cursor: usize = 0;

    while (cursor + options.name.len + 2 <= region.len) : (cursor += 1) {
        if (!is_space(region[cursor])) continue;

        const name_start = cursor + 1;
        const name_end = name_start + options.name.len;
        if (name_end > region.len) break;
        if (!std.ascii.eqlIgnoreCase(region[name_start..name_end], options.name)) continue;

        if (parse_quoted_value(region, name_end)) |value| return value;
    }

    return null;
}

fn parse_quoted_value(region: []const u8, from: usize) ?[]const u8 {
    assert(from <= region.len);
    assert(region.len <= std.math.maxInt(u32));

    var cursor = from;

    while (cursor < region.len) : (cursor += 1) {
        if (!is_space(region[cursor])) break;
    }

    if (cursor >= region.len) return null;
    if (region[cursor] != '=') return null;

    cursor += 1;

    while (cursor < region.len) : (cursor += 1) {
        if (!is_space(region[cursor])) break;
    }

    if (cursor >= region.len) return null;

    const quote = region[cursor];
    const is_quote = quote == '"' or quote == '\'';
    if (!is_quote) return null;

    const value_start = cursor + 1;
    const value_end = std.mem.findScalarPos(u8, region, value_start, quote) orelse return null;

    assert(value_end >= value_start);

    return region[value_start..value_end];
}

fn valid_resolution_mode(mode: []const u8) bool {
    assert(mode.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, mode, "import")) return true;
    return std.mem.eql(u8, mode, "require");
}

fn is_space(byte: u8) bool {
    return byte == ' ' or byte == '\t' or byte == '\x0b' or byte == '\x0c';
}

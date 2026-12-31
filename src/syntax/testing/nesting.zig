const std = @import("std");
const assert = std.debug.assert;

pub const Nesting = struct {
    close: []const u8 = "",
    format: bool = false,
    head: []const u8 = "held = ",
    held: []const u8 = "1",
    level_max: u32 = bracket_level_max,
    name: []const u8,
    open: []const u8,
    tail: []const u8 = "\n",

    pub fn write(
        nesting: *const Nesting,
        level: u32,
        writer: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        assert(level > 0);
        assert(nesting.open.len > 0);

        try writer.writeAll(nesting.head);

        for (0..level) |_| try writer.writeAll(nesting.open);

        try writer.writeAll(nesting.held);

        for (0..level) |_| try writer.writeAll(nesting.close);

        try writer.writeAll(nesting.tail);
    }
};

pub const flat_count: u32 = 4_000;
pub const source_bytes_max: u32 = 1 << 19;
const bracket_level_max: u32 = 200;
const case_head = "match held:\n    case ";
const case_tail = ":\n        pass\n";
const format_level_max: u32 = 149;
const prefix_level_max: u32 = 1_000;

pub const python = [_]Nesting{
    .{ .close = ")", .head = "async def held():\n    ", .name = "an await", .open = "(await " },
    .{ .close = ")", .name = "a bitwise operator", .open = "(1 | " },
    .{ .close = ")", .name = "a call", .open = "call(" },
    .{ .close = ")", .name = "a keyword argument", .open = "call(name=" },
    .{ .close = ")", .name = "an unpacked argument", .open = "call(*" },
    .{ .close = " for one in held]", .name = "a comprehension", .open = "[" },
    .{ .close = "]", .name = "a comprehension iterable", .open = "[one for one in " },
    .{ .level_max = prefix_level_max, .name = "a conditional", .open = "1 if held else " },
    .{ .close = "}", .name = "a dictionary", .open = "{1: " },
    .{ .close = " for one in held)", .name = "a generator", .open = "call(" },
    .{ .level_max = prefix_level_max, .name = "an inversion", .open = "not " },
    .{ .level_max = prefix_level_max, .name = "a lambda", .open = "lambda: " },
    .{ .close = ": one", .level_max = 500, .name = "a lambda default", .open = "lambda one=" },
    .{ .close = "]", .name = "a list", .open = "[" },
    .{
        .close = "]",
        .head = "",
        .held = "one",
        .name = "a list target",
        .open = "[",
        .tail = " = 1\n",
    },
    .{ .close = "]", .held = "[]", .level_max = 199, .name = "an unpacked element", .open = "[*" },
    .{ .close = ")", .level_max = 187, .name = "a run of operators", .open = "(1 or 1 and " },
    .{ .level_max = prefix_level_max, .name = "a negation", .open = "-" },
    .{ .close = ")", .name = "a parenthesized expression", .open = "(" },
    .{ .level_max = prefix_level_max, .name = "a power", .open = "2 ** " },
    .{ .close = "}", .name = "a set", .open = "{" },
    .{ .close = "]", .name = "a slice", .open = "held[1:" },
    .{ .close = "]", .name = "a subscript", .open = "held[" },
    .{ .close = ",)", .name = "a tuple", .open = "(" },
    .{ .close = ")", .name = "a walrus", .open = "(one := " },
    .{ .close = ")", .head = "def held():\n    ", .name = "a yield", .open = "(yield " },
    .{
        .close = "}'",
        .format = true,
        .level_max = format_level_max,
        .name = "a format string",
        .open = "f'{",
    },
    .{
        .close = ")",
        .head = case_head,
        .name = "a class pattern",
        .open = "Held(",
        .tail = case_tail,
    },
    .{
        .close = ")",
        .head = case_head,
        .name = "an or-pattern in a class pattern",
        .open = "Held(1 | ",
        .tail = case_tail,
    },
    .{
        .close = ")",
        .head = case_head,
        .name = "an or-pattern in a keyword pattern",
        .open = "Held(name=1 | ",
        .tail = case_tail,
    },
    .{
        .close = ")",
        .head = case_head,
        .name = "a group pattern",
        .open = "(",
        .tail = case_tail,
    },
    .{
        .close = ")",
        .head = case_head,
        .name = "an or-pattern in a group pattern",
        .open = "(1 | ",
        .tail = case_tail,
    },
    .{
        .close = "}",
        .head = case_head,
        .name = "a mapping pattern",
        .open = "{1: ",
        .tail = case_tail,
    },
    .{
        .close = "}",
        .head = case_head,
        .name = "an or-pattern in a mapping pattern",
        .open = "{1: 2 | ",
        .tail = case_tail,
    },
    .{
        .close = "]",
        .head = case_head,
        .name = "a sequence pattern",
        .open = "[",
        .tail = case_tail,
    },
    .{
        .close = "]",
        .head = case_head,
        .name = "an or-pattern in a sequence pattern",
        .open = "[1 | ",
        .tail = case_tail,
    },
    .{
        .close = "]",
        .head = case_head,
        .held = "f''",
        .name = "a format string in a sequence pattern",
        .open = "[",
        .tail = case_tail,
    },
};

pub const python_innermost = [_][]const u8{
    "''",
    "()",
    "(one := 1)",
    "(yield)",
    "-1",
    "1 if 2 else 3",
    "1 or 2",
    "[]",
    "[one for one in held if one]",
    "call(one=1, *held)",
    "f''",
    "f'{one!r:{held}}'",
    "f'{one:>{held}}'",
    "f'{one=}'",
    "held[1:2, 3]",
    "lambda one=1, *rest: 2",
    "not one",
    "one ** held",
    "one < held",
    "one, held",
    "one.held",
    "{1, 2}",
    "{1: 2}",
};

pub const python_flat = [_]Nesting{
    .{ .name = "a run of and operands", .open = "1 and " },
    .{ .name = "a run of comparisons", .open = "1 < " },
    .{ .name = "a run of membership tests", .open = "1 not in " },
    .{ .name = "a run of or operands", .open = "1 or " },
    .{ .head = "", .held = "one", .name = "a target", .open = "one, ", .tail = " = held\n" },
    .{ .head = "del ", .held = "one", .name = "a deleted target", .open = "one, " },
    .{ .head = case_head, .name = "an open sequence", .open = "1, ", .tail = case_tail },
    .{ .head = case_head, .name = "an or-pattern", .open = "1 | ", .tail = case_tail },
    .{ .head = "held = f'", .held = "", .name = "a run of fields", .open = "{1}", .tail = "'\n" },
    .{
        .head = "held = f'{1:",
        .held = "",
        .name = "a run of fields in a specification",
        .open = "{2}",
        .tail = "}'\n",
    },
    .{
        .head = "held = (",
        .held = "''",
        .name = "a run of format strings",
        .open = "f'{1}' ",
        .tail = ")\n",
    },
    .{
        .head = "held = [1 for one in held ",
        .held = "",
        .name = "a run of filters",
        .open = "if 1 ",
        .tail = "]\n",
    },
    .{
        .head = "held = [1 for ",
        .held = "one",
        .name = "a comprehension target",
        .open = "one, ",
        .tail = " in held]\n",
    },
    .{
        .head = "for ",
        .held = "one",
        .name = "a loop target",
        .open = "one, ",
        .tail = " in held:\n    pass\n",
    },
    .{
        .head = case_head ++ "Held(",
        .name = "a class pattern",
        .open = "1, ",
        .tail = ")" ++ case_tail,
    },
    .{
        .head = case_head ++ "[",
        .name = "a sequence pattern",
        .open = "1, ",
        .tail = "]" ++ case_tail,
    },
    .{
        .head = case_head ++ "[",
        .name = "a sequence pattern of sequences",
        .open = "[], ",
        .tail = "]" ++ case_tail,
    },
};

comptime {
    assert(format_level_max < bracket_level_max);
    assert(bracket_level_max < prefix_level_max);
}

test "a nesting repeats its opening and its closing text around what it holds" {
    const nesting: Nesting = .{ .close = "]", .name = "a list", .open = "[" };
    var buffer: [32]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);

    try nesting.write(3, &writer);

    try std.testing.expectEqualStrings("held = [[[1]]]\n", writer.buffered());
}

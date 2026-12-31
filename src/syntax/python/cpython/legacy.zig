const std = @import("std");
const assert = std.debug.assert;
const separators = " \t\r\n";

pub fn write(line: []const u8, out: *std.Io.Writer) std.Io.Writer.Error!bool {
    assert(line.len <= std.math.maxInt(u32));
    assert(std.mem.findScalar(u8, line, '\n') == null);

    if (std.mem.findScalar(u8, line, '(') != null) return false;
    if (try statement_write(line, out)) return true;

    const colon = std.mem.findScalar(u8, line, ':') orelse return false;

    return statement_write(line[colon + 1 ..], out);
}

fn statement_write(text: []const u8, out: *std.Io.Writer) std.Io.Writer.Error!bool {
    assert(std.mem.findAny(u8, text, "\r\n") == null);

    const start = std.mem.findNone(u8, text, &std.ascii.whitespace) orelse return false;
    const statement = text[start..];

    assert(statement.len > 0);

    if (std.mem.startsWith(u8, statement, "exec ")) {
        try out.writeAll("Missing parentheses in call to 'exec'");

        return true;
    }

    if (!std.mem.startsWith(u8, statement, "print ")) return false;

    const value = std.mem.trim(u8, statement["print ".len..], separators);
    const ending = if (std.mem.endsWith(u8, value, ",")) " end=\" \"" else "";

    try out.print(
        "Missing parentheses in call to 'print'. Did you mean print({s}{s})?",
        .{ value, ending },
    );

    return true;
}

test "a print or exec statement replaces the message of its line" {
    const cases = [_]struct { []const u8, []const u8 }{
        .{ "print x", "Missing parentheses in call to 'print'. Did you mean print(x)?" },
        .{
            "  print a, ",
            "Missing parentheses in call to 'print'. Did you mean print(a, end=\" \")?",
        },
        .{ "if x: exec y", "Missing parentheses in call to 'exec'" },
        .{ "print (x) y", "" },
        .{ "printer x", "" },
        .{ "x = 1: y: print z", "" },
        .{ "", "" },
    };

    for (cases) |case| {
        const line, const expected = case;
        var storage: [128]u8 = undefined;
        var out: std.Io.Writer = .fixed(&storage);
        const is_written = try write(line, &out);

        try std.testing.expectEqual(expected.len > 0, is_written);
        try std.testing.expectEqualStrings(expected, out.buffered());
    }
}

const std = @import("std");
const assert = std.debug.assert;
const scan = @import("../text.zig").scan;

const Clause = struct {
    numeric_count: u32,
    text: []const u8,
};

const Operator = enum {
    caret,
    compatible,
    equal,
    greater,
    greater_equal,
    less,
    less_equal,
    not_equal,
};

const Spelled = struct {
    operator: Operator,
    rest: []const u8,
    wildcard_allowed: bool,
};

const Spelling = struct {
    operator: Operator,
    text: []const u8,
    wildcard_allowed: bool,
};

pub const CapacityError = error{ClausesExhausted};
pub const Error = CapacityError || SyntaxError;
pub const SyntaxError = error{ClauseInvalid};

pub const Check = struct {
    held: []const u8,
    requirement: []const u8,
};

pub const clause_count_max: u32 = 16;

const spellings = [_]Spelling{
    .{ .operator = .compatible, .text = "~=", .wildcard_allowed = false },
    .{ .operator = .equal, .text = "==", .wildcard_allowed = true },
    .{ .operator = .greater_equal, .text = ">=", .wildcard_allowed = false },
    .{ .operator = .less_equal, .text = "<=", .wildcard_allowed = false },
    .{ .operator = .not_equal, .text = "!=", .wildcard_allowed = true },
    .{ .operator = .greater, .text = ">", .wildcard_allowed = false },
    .{ .operator = .less, .text = "<", .wildcard_allowed = false },
    .{ .operator = .caret, .text = "^", .wildcard_allowed = false },
    .{ .operator = .equal, .text = "=", .wildcard_allowed = false },
};

comptime {
    assert(clause_count_max > 0);
}

pub fn satisfies(check: *const Check) Error!bool {
    assert(check.held.len <= std.math.maxInt(u32));
    assert(check.requirement.len <= std.math.maxInt(u32));

    const requirement = check.requirement;
    var satisfied = true;
    var start: usize = 0;

    for (0..clause_count_max) |_| {
        if (start >= requirement.len) return satisfied;

        const end = std.mem.findScalarPos(u8, requirement, start, ',') orelse requirement.len;

        assert(end >= start);
        assert(end <= requirement.len);

        const clause: Check = .{ .held = check.held, .requirement = requirement[start..end] };

        if (!try clause_satisfied(&clause)) satisfied = false;

        start = end + 1;
    }

    if (start < requirement.len) return error.ClausesExhausted;
    return satisfied;
}

fn clause_satisfied(check: *const Check) SyntaxError!bool {
    assert(check.held.len <= std.math.maxInt(u32));
    assert(check.requirement.len <= std.math.maxInt(u32));

    const trimmed = std.mem.trim(u8, check.requirement, scan.ascii_whitespace);
    if (trimmed.len == 0) return true;

    const spelled = operator_of(trimmed);
    const wanted = std.mem.trim(u8, spelled.rest, scan.ascii_whitespace);
    const clause = try parse_clause(wanted, spelled.wildcard_allowed);
    const order = order_versions(&.{ .held = check.held, .wanted = clause.text });

    assert(clause.numeric_count > 0);
    assert(clause.text.len > 0);

    return switch (spelled.operator) {
        .caret => order != .lt and prefix_equal(&.{ .held = check.held, .wanted = clause.text }, 1),
        .compatible => order != .lt and same_series(
            &.{ .held = check.held, .wanted = clause.text },
            clause.numeric_count,
        ),
        .equal => prefix_equal(
            &.{ .held = check.held, .wanted = clause.text },
            clause.numeric_count,
        ),
        .greater => order == .gt,
        .greater_equal => order != .lt,
        .less => order == .lt,
        .less_equal => order != .gt,
        .not_equal => !prefix_equal(
            &.{ .held = check.held, .wanted = clause.text },
            clause.numeric_count,
        ),
    };
}

fn parse_clause(wanted: []const u8, wildcard_allowed: bool) SyntaxError!Clause {
    assert(wanted.len <= std.math.maxInt(u32));

    if (wanted.len == 0) return error.ClauseInvalid;

    var fields = std.mem.splitScalar(u8, wanted, '.');
    var numeric_count: u32 = 0;
    var wildcard_seen = false;

    for (0..wanted.len + 1) |_| {
        const field = fields.next() orelse break;
        if (wildcard_seen) return error.ClauseInvalid;
        if (field.len == 0) return error.ClauseInvalid;

        if (std.mem.eql(u8, field, "*")) {
            if (!wildcard_allowed) return error.ClauseInvalid;
            if (numeric_count == 0) return error.ClauseInvalid;

            wildcard_seen = true;

            continue;
        }

        _ = try field_strict(field);
        numeric_count += 1;
    }

    assert(fields.peek() == null);

    if (numeric_count == 0) return error.ClauseInvalid;

    if (wildcard_seen) {
        assert(wanted.len >= 3);
        assert(std.mem.eql(u8, wanted[wanted.len - 2 ..], ".*"));

        return .{ .numeric_count = numeric_count, .text = wanted[0 .. wanted.len - 2] };
    }

    return .{ .numeric_count = numeric_count, .text = wanted };
}

fn field_strict(field: []const u8) SyntaxError!u64 {
    assert(field.len > 0);
    assert(field.len <= std.math.maxInt(u32));

    var value: u64 = 0;
    var digit_count: usize = 0;

    for (field) |byte| {
        if (!std.ascii.isDigit(byte)) return error.ClauseInvalid;

        const scaled = std.math.mul(u64, value, 10) catch return error.ClauseInvalid;
        value = std.math.add(u64, scaled, byte - '0') catch return error.ClauseInvalid;
        digit_count += 1;
    }

    assert(digit_count == field.len);
    assert(value >= field[field.len - 1] - '0');

    return value;
}

fn numbered_field(field: []const u8) u64 {
    assert(field.len <= std.math.maxInt(u32));

    var value: u64 = 0;
    var digit_count: usize = 0;

    for (field) |byte| {
        if (!std.ascii.isDigit(byte)) break;

        value = value *| 10 +| (byte - '0');
        digit_count += 1;
    }

    assert(digit_count <= field.len);
    if (digit_count == 0) assert(value == 0);

    return value;
}

fn operator_of(clause: []const u8) Spelled {
    assert(clause.len > 0);

    for (spellings) |spelling| {
        if (std.mem.startsWith(u8, clause, spelling.text)) {
            assert(spelling.text.len <= clause.len);

            return .{
                .operator = spelling.operator,
                .rest = clause[spelling.text.len..],
                .wildcard_allowed = spelling.wildcard_allowed,
            };
        }
    }

    return .{ .operator = .equal, .rest = clause, .wildcard_allowed = false };
}

fn order_versions(options: *const struct { held: []const u8, wanted: []const u8 }) std.math.Order {
    assert(options.held.len <= std.math.maxInt(u32));
    assert(options.wanted.len > 0);
    assert(options.wanted.len <= std.math.maxInt(u32));

    var left_fields = std.mem.splitScalar(u8, options.held, '.');
    var right_fields = std.mem.splitScalar(u8, options.wanted, '.');
    const steps_max = @max(options.held.len, options.wanted.len) + 2;

    for (0..steps_max) |_| {
        const left_field = left_fields.next();
        const right_field = right_fields.next();

        if (left_field == null) {
            if (right_field == null) return .eq;
        }

        const left_value = if (left_field) |field| numbered_field(field) else 0;
        const right_value = if (right_field) |field|
            field_strict(field) catch unreachable
        else
            0;

        if (left_value < right_value) return .lt;
        if (left_value > right_value) return .gt;
    }

    unreachable;
}

fn prefix_equal(options: *const struct { held: []const u8, wanted: []const u8 }, count: u32) bool {
    assert(options.held.len <= std.math.maxInt(u32));
    assert(options.wanted.len > 0);
    assert(count > 0);

    var left_fields = std.mem.splitScalar(u8, options.held, '.');
    var right_fields = std.mem.splitScalar(u8, options.wanted, '.');

    for (0..count) |_| {
        const left_value = if (left_fields.next()) |field| numbered_field(field) else 0;
        const right_field = right_fields.next() orelse unreachable;
        const right_value = field_strict(right_field) catch unreachable;
        if (left_value != right_value) return false;
    }

    return true;
}

fn same_series(options: *const struct { held: []const u8, wanted: []const u8 }, count: u32) bool {
    assert(options.held.len <= std.math.maxInt(u32));
    assert(options.wanted.len > 0);
    assert(count > 0);

    if (count <= 1) return true;
    return prefix_equal(&.{ .held = options.held, .wanted = options.wanted }, count - 1);
}

fn test_satisfies(check: *const Check) Error!bool {
    assert(check.held.len <= std.math.maxInt(u32));
    assert(check.requirement.len <= std.math.maxInt(u32));

    return satisfies(check);
}

test satisfies {
    const check: Check = .{ .held = "1.4.0", .requirement = ">=1.2, <2" };
    const garbled: Check = .{ .held = "1.4.0", .requirement = ">=one" };

    try std.testing.expect(try satisfies(&check));
    try std.testing.expectError(error.ClauseInvalid, satisfies(&garbled));
}

test "an empty requirement is satisfied by every version" {
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "   " }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = " , " }));
}

test "each operator compares the way its spelling says" {
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = ">=1.2.3" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = ">= 1.2" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = ">=1.3" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = ">1.2.2" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = ">1.2.3" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "<=1.2.3" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = "<=1.2.2" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "<2" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = "<1.2.3" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "!=1.2.4" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = "!=1.2" }));
}

test "an equality holds over the parts the requirement spells" {
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "==1.2.3" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "==1.2" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "=1" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "1.2.3" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = "==1.2.4" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.3", .requirement = "1.3" }));
}

test "a wildcard matches the numeric prefix after equal or not equal" {
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0", .requirement = "==0.*" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.0.0", .requirement = "==0.*" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "0.1.0", .requirement = "!=0.*" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.0.0", .requirement = "!=0.*" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0", .requirement = "==0.1.*" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.1", .requirement = "==0.1.*" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "0.2.0", .requirement = "==0.1.*" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "0.1.1", .requirement = "!=0.1.*" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.2.0", .requirement = "!=0.1.*" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0.5", .requirement = "==0.1.0.*" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0", .requirement = "== 0.*" }));
}

test "versions with four or more parts compare every field" {
    try std.testing.expect(!try test_satisfies(&.{ .held = "0.1.0", .requirement = ">=0.1.0.1" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0.1", .requirement = ">=0.1.0.1" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0", .requirement = "==0.1.0.0" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "0.1.0", .requirement = "==0.1.0.1" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0.1", .requirement = "==0.1.0" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0", .requirement = "<0.1.0.1" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "0.1.0.1", .requirement = ">0.1.0" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3.5", .requirement = "~=1.2.3.1" }));
    try std.testing.expect(!try test_satisfies(&.{
        .held = "1.2.4.0",
        .requirement = "~=1.2.3.1",
    }));
}

test "a compatible release stays in its series" {
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "~=1.2" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.9.0", .requirement = "~=1.2" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "2.0.0", .requirement = "~=1.2" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.9", .requirement = "~=1.2.3" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.3.0", .requirement = "~=1.2.3" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.2", .requirement = "~=1.2.3" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "7.0.0", .requirement = "~=1" }));
}

test "a caret stays in its major" {
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = "^1.2" }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.9.9", .requirement = "^1.2.3" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "2.0.0", .requirement = "^1.2.3" }));
    try std.testing.expect(!try test_satisfies(&.{ .held = "1.2.2", .requirement = "^1.2.3" }));
}

test "comma clauses all have to hold" {
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = ">=1.0, <2.0" }));
    try std.testing.expect(!try test_satisfies(&.{
        .held = "2.1.0",
        .requirement = ">=1.0, <2.0",
    }));
    try std.testing.expect(!try test_satisfies(&.{
        .held = "0.9.0",
        .requirement = ">=1.0,<2.0",
    }));
    try std.testing.expect(try test_satisfies(&.{
        .held = "1.2.3",
        .requirement = ">=1.0,,<2.0,",
    }));
}

test "a held version with a suffix reads its digits only" {
    try std.testing.expect(try test_satisfies(&.{
        .held = "1.2.3-beta",
        .requirement = "==1.2.3",
    }));
    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3-beta", .requirement = ">=1.2" }));
    try std.testing.expectEqual(@as(u64, 3), numbered_field("3-beta"));
    try std.testing.expectEqual(@as(u64, 0), numbered_field(""));
}

test "a clause that names no version or carries invalid syntax is refused" {
    const invalid_clauses = [_][]const u8{
        "abc",
        ">=",
        "v1.2",
        "<1.0, >=x",
        ">=0.1 <1",
        ">=0.1;<1",
        "==0.1.0+local",
        "==0.1.0-alpha",
        "==*",
        "!=*",
        ">=0.*",
        "<=0.*",
        ">0.*",
        "<0.*",
        "~=0.*",
        "^0.*",
        "=0.*",
        "0.*",
        "==0.*.1",
        "==0.1*",
        "==0.*1",
        "==0.**",
        "==0..1",
        "==0.1.",
        "==.1",
        "==0. *",
        "==999999999999999999999999999999",
    };

    for (invalid_clauses) |requirement| {
        try std.testing.expectError(
            error.ClauseInvalid,
            test_satisfies(&.{ .held = "0.1.0", .requirement = requirement }),
        );
    }
}

test "a requirement with more clauses than the bound is refused" {
    const long = ">=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1,>=1";

    try std.testing.expect(try test_satisfies(&.{ .held = "1.2.3", .requirement = long }));
    try std.testing.expectError(
        error.ClausesExhausted,
        test_satisfies(&.{ .held = "1.2.3", .requirement = long ++ ",>=1" }),
    );
}

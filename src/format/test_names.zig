const std = @import("std");
const assert = std.debug.assert;
const walk = @import("walk.zig");
pub const name_max: u32 = 8;
const describe_steps: [4][]const u8 = .{ "only", "parallel", "serial", "skip" };
const describe_tails: [2][]const u8 = .{ "parallel", "serial" };

const mode_names: [7][]const u8 = .{
    "concurrent",
    "failing",
    "fails",
    "only",
    "sequential",
    "skip",
    "todo",
};

const skip_names: [7][]const u8 = .{
    "fdescribe",
    "fit",
    "ftest",
    "skip",
    "xdescribe",
    "xit",
    "xtest",
};

const step_names: [6][]const u8 = .{
    "concurrent",
    "only",
    "sequential",
    "shuffle",
    "skip",
    "todo",
};

pub fn listed(names: []const []const u8) bool {
    assert(names.len > 0);
    assert(names.len <= name_max);

    if (repeated(names)) return false;

    const first = names[names.len - 1];
    const second = name_at(names, 2);
    const third = name_at(names, 3);

    if (walk.eql(first, "describe")) {
        const held = second orelse return true;
        return modes_listed(&step_names, held, third);
    }

    const cased = walk.eql(first, "it") or walk.eql(first, "test");

    if (cased) {
        const held = second orelse return true;
        if (walk.eql(held, "step")) return names.len == 2;
        if (walk.eql(held, "describe")) return described(names);
        return modes_listed(&mode_names, held, third);
    }

    if (walk.eql(first, "Deno")) {
        const held = second orelse return false;
        return walk.eql(held, "test") and names.len == 2;
    }

    return word_listed(&skip_names, first);
}

fn repeated(names: []const []const u8) bool {
    assert(names.len > 0);
    assert(names.len <= name_max);

    for (names, 0..) |name, index| {
        for (names[index + 1 ..]) |other| {
            if (walk.eql(other, name)) return true;
        }
    }

    return false;
}

fn described(names: []const []const u8) bool {
    assert(names.len >= 2);
    assert(names.len <= name_max);

    if (names.len == 2) return true;

    const third = name_at(names, 3) orelse return false;
    if (names.len == 3) return word_listed(&describe_steps, third);
    if (names.len != 4) return false;

    const fourth = name_at(names, 4) orelse return false;
    return word_listed(&describe_tails, third) and walk.eql(fourth, "only");
}

fn name_at(names: []const []const u8, rank: u32) ?[]const u8 {
    assert(rank >= 2);
    assert(names.len <= name_max);

    if (names.len < rank) return null;
    return names[names.len - rank];
}

fn modes_listed(words: []const []const u8, held: []const u8, third: ?[]const u8) bool {
    assert(words.len > 0);
    assert(held.len > 0);

    if (!word_listed(words, held)) return false;
    if (third) |unwrapped| assert(unwrapped.len <= std.math.maxInt(u32));

    const at = third orelse return true;
    return word_listed(words, at);
}

fn word_listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    for (words) |held| {
        if (walk.eql(held, word)) return true;
    }

    return false;
}

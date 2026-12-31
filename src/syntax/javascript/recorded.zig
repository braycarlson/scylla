const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Scratch = @import("scratch.zig");
const TrieType = @import("trie.zig").TrieType;

pub const Recorded = struct {
    count: u32 = 0,
    offsets: Offsets = .empty,

    const Offsets = TrieType(u32);

    pub fn find(
        recorded: *Recorded,
        scratch: *Scratch,
        diagnostics: []Diagnostic,
        offset: u32,
    ) ?*Diagnostic {
        assert(offset < std.math.maxInt(u32));
        assert(recorded.count <= diagnostics.len);
        assert(scratch.used <= scratch.kept);

        if (diagnostics.len <= scanned_max) return scan(diagnostics, offset);

        for (diagnostics[recorded.count..], recorded.count..) |*held, position| {
            const start = held.span.offset;

            if (recorded.offsets.first(scratch, start) == null) {
                if (scratch.unused().len < @sizeOf(Offsets.Entry)) break;

                _ = recorded.offsets.insert_kept(scratch, start, @intCast(position)).?;
            }

            recorded.count += 1;
        }

        if (recorded.offsets.first(scratch, offset)) |position| return &diagnostics[position.*];

        return scan(diagnostics[recorded.count..], offset);
    }
};

const scanned_max: u32 = 16;

pub fn scan(diagnostics: []Diagnostic, offset: u32) ?*Diagnostic {
    assert(offset < std.math.maxInt(u32));
    assert(diagnostics.len <= std.math.maxInt(u32));

    for (diagnostics) |*held| {
        if (held.span.offset == offset) return held;
    }

    return null;
}

test "a kept index finds the diagnostic that a scan finds" {
    const count: u32 = 400;
    var bytes: [count * 24]u8 align(Scratch.alignment) = undefined;
    var diagnostics: [count]Diagnostic = undefined;
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = prng.random();

    for ([_]u32{ 64, 4096, bytes.len }) |size| {
        var recorded: Recorded = .{};
        var scratch: Scratch = .init(bytes[0..size]);

        for (0..count) |filled| {
            const held = diagnostics[0..filled];
            const offset = random.uintLessThan(u32, count);
            const expected = scan(held, offset);

            try std.testing.expectEqual(expected, recorded.find(&scratch, held, offset));
            try std.testing.expect(!scratch.refused);

            diagnostics[filled] = .{
                .expected = null,
                .found = null,
                .kind = .unexpected_token,
                .span = .{ .length = 1, .offset = random.uintLessThan(u32, count) },
            };
        }
    }
}

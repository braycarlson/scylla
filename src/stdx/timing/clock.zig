const std = @import("std");
const assert = std.debug.assert;
const builtin = @import("builtin");

io: std.Io,
source: std.Io.Clock,
started: std.Io.Timestamp,

const Clock = @This();
const source_fine: std.Io.Clock = if (builtin.target.os.tag == .windows) .awake else .cpu_thread;

pub fn init(io: std.Io) Clock {
    return started_on(io, .awake);
}

pub fn fine(io: std.Io) Clock {
    return started_on(io, source_fine);
}

pub fn thread(io: std.Io) Clock {
    return started_on(io, .cpu_thread);
}

fn started_on(io: std.Io, source: std.Io.Clock) Clock {
    assert(source != .real);

    const started = std.Io.Timestamp.now(io, source);

    assert(started.nanoseconds >= 0);

    return .{ .io = io, .source = source, .started = started };
}

pub fn nanoseconds(clock: *const Clock) u64 {
    assert(clock.started.nanoseconds >= 0);

    const elapsed = clock.started.untilNow(clock.io, clock.source).toNanoseconds();

    assert(elapsed >= 0);
    assert(elapsed <= std.math.maxInt(u64));

    return @intCast(elapsed);
}

test Clock {
    const clock: Clock = .init(std.testing.io);
    const elapsed = clock.nanoseconds();

    try std.testing.expect(elapsed < std.math.maxInt(u64));
    try std.testing.expect(clock.nanoseconds() >= elapsed);
}

test "a thread clock stands still while the thread sleeps" {
    const io = std.testing.io;
    const awake: Clock = .init(io);
    const thread_clock: Clock = .thread(io);

    try io.sleep(.fromMilliseconds(20), .awake);

    const nanoseconds_thread = thread_clock.nanoseconds();
    const nanoseconds_awake = awake.nanoseconds();

    try std.testing.expect(nanoseconds_awake >= 20 * std.time.ns_per_ms);
    try std.testing.expect(nanoseconds_thread < nanoseconds_awake);
}

test "a fine clock measures a computation shorter than a scheduler tick" {
    const clock: Clock = .fine(std.testing.io);
    var digest: u64 = 0;

    for (0..1 << 12) |index| digest = std.hash.Wyhash.hash(digest, std.mem.asBytes(&index));

    const nanoseconds_computed = clock.nanoseconds();

    try std.testing.expect(digest != 0);
    try std.testing.expect(nanoseconds_computed > 0);
}

test "a clock reads forward on a frozen thread" {
    const clock: Clock = .init(std.testing.io);
    const nanoseconds_before = clock.nanoseconds();
    const nanoseconds_after = clock.nanoseconds();

    try std.testing.expect(nanoseconds_before <= nanoseconds_after);
    try std.testing.expect(nanoseconds_after < std.math.maxInt(u64));
}

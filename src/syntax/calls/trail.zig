const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Shape = @import("../calls.zig").Shape;
const Trail = @This();
const frame_depth_max = @import("../tree.zig").frame_depth_max;

base: ?Shape,
head: u32,
round: u32,
steps: ArrayType(Step),

pub const Step = struct {
    held: Shape,
    prefix_end: u32,
    resume_at: u32,

    fn resumes_within(position: u32, step: Step) bool {
        assert(position < std.math.maxInt(u32));
        assert(step.resume_at > 0);

        return step.resume_at <= position;
    }
};

pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Trail {
    comptime assert(frame_depth_max > 0);

    const steps: ArrayType(Step) = try .init(gpa, frame_depth_max);

    assert(steps.empty());

    return .{ .base = null, .head = 0, .round = 0, .steps = steps };
}

pub fn deinit(trail: *Trail, gpa: std.mem.Allocator) void {
    assert(trail.steps.capacity() == frame_depth_max);
    assert(trail.steps.count() <= trail.steps.capacity());

    trail.steps.deinit(gpa);
    trail.* = undefined;
}

pub fn create(gpa: std.mem.Allocator) std.mem.Allocator.Error!*Trail {
    comptime assert(frame_depth_max > 0);

    const trail = try gpa.create(Trail);
    errdefer gpa.destroy(trail);

    trail.* = try .init(gpa);

    assert(trail.base == null);

    return trail;
}

pub fn destroy(trail: *Trail, gpa: std.mem.Allocator) void {
    assert(trail.steps.capacity() == frame_depth_max);
    assert(trail.steps.count() <= trail.steps.capacity());

    trail.deinit(gpa);
    gpa.destroy(trail);
}

pub fn begin(trail: *Trail, head: u32, base: Shape) u32 {
    assert(base.spelled.length > 0);
    assert(head < std.math.maxInt(u32));

    const same = if (trail.base) |held| trail.head == head and std.meta.eql(held, base) else false;
    if (same) return trail.round;

    trail.base = base;
    trail.head = head;
    trail.round +%= 1;
    trail.steps.clear();

    return trail.round;
}

pub fn clear(trail: *Trail) void {
    assert(trail.steps.capacity() == frame_depth_max);

    trail.base = null;
    trail.round +%= 1;
    trail.steps.clear();

    assert(trail.steps.empty());
}

pub fn push(trail: *Trail, round: u32, step: Step) void {
    assert(step.held.spelled.length > 0);
    assert(step.prefix_end < step.resume_at);

    if (round != trail.round) return;
    if (trail.steps.full()) return;

    assert(step.resume_at > trail.head);

    const steps = trail.steps.const_slice();
    const reached = if (steps.len == 0) trail.head else steps[steps.len - 1].resume_at;
    if (step.resume_at <= reached) return;

    trail.steps.push(step);
}

pub fn within(trail: *const Trail, position: u32) ?Step {
    assert(position < std.math.maxInt(u32));
    assert(trail.base != null);

    const steps = trail.steps.const_slice();
    const count = std.sort.partitionPoint(Step, steps, position, Step.resumes_within);
    if (count == 0) return null;

    assert(steps[count - 1].resume_at <= position);

    return steps[count - 1];
}

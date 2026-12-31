const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Comment = @import("comments.zig").Comment;
const Comments = @import("comments.zig").Comments;
const Documents = @import("document.zig").Documents;
const Error = @import("document.zig").Error;
const Group = @import("document.zig").Group;
const GroupName = @import("document.zig").GroupName;
const Handle = @import("document.zig").Handle;
const Lines = @import("../lines.zig").Lines;
const Mode = @import("document.zig").Mode;
const Position = @import("../lines.zig").Position;
const Space = @import("document.zig").Space;

pub fn MachineType(comptime Visit: type) type {
    return struct {
        comment_next: u32,
        comments: Comments,
        documents: Documents,
        indentation: []const u8,
        indented: ArrayType(bool),
        lines: Lines,
        position: Position,
        region_end: u32,
        tasks: ArrayType(Step),
        values: ArrayType(Handle),

        const Machine = @This();

        pub const Step = union(enum) {
            alignment,
            choice: GroupName,
            comments: u32,
            comments_enclosed: u32,
            comments_joined: u32,
            comments_lead: u32,
            concatenate: u32,
            glue,
            group: struct { mode: Mode = .flat, name: GroupName = .unnamed },
            handle: Handle,
            hard_line,
            locate: Position,
            mark: Position,
            move: Move,
            nest: struct { columns: u32 = 0, is_negated: bool = false },
            nest_broken: GroupName,
            newline: u32,
            phantom,
            region: Disabled,
            separate,
            shut: Position,
            space: Space,
            text: []const u8,
            visit: Visit,
        };

        pub fn init(gpa: std.mem.Allocator, capacity: u32) std.mem.Allocator.Error!Machine {
            assert(capacity > 2);

            var machine: Machine = undefined;

            machine.comments = try .init(gpa, capacity);
            errdefer machine.comments.deinit(gpa);

            machine.documents = try .init(gpa, capacity *| documents_per_element);
            errdefer machine.documents.deinit(gpa);

            machine.indented = try .init(gpa, capacity);
            errdefer machine.indented.deinit(gpa);

            machine.lines = try .init(gpa, capacity);
            errdefer machine.lines.deinit(gpa);

            machine.tasks = try .init(gpa, capacity *| tasks_per_element);
            errdefer machine.tasks.deinit(gpa);

            machine.values = try .init(gpa, capacity *| documents_per_element);

            machine.comment_next = 0;
            machine.indentation = "\t";
            machine.position = .start;
            machine.region_end = 0;

            return machine;
        }

        pub fn deinit(machine: *Machine, gpa: std.mem.Allocator) void {
            assert(machine.documents.nodes.capacity() == machine.values.capacity());

            machine.values.deinit(gpa);
            machine.tasks.deinit(gpa);
            machine.lines.deinit(gpa);
            machine.indented.deinit(gpa);
            machine.documents.deinit(gpa);
            machine.comments.deinit(gpa);
            machine.* = undefined;
        }

        pub fn clear(machine: *Machine) Error!void {
            assert(machine.lines.count() > 0);

            machine.comment_next = 0;
            machine.documents.clear();
            machine.indented.clear();
            machine.position = .start;
            machine.region_end = 0;
            machine.tasks.clear();
            machine.values.clear();

            for (0..machine.lines.count() + 1) |_| try machine.indented.pushed(false);
        }

        pub fn step(machine: *Machine, held: *const Step) Error!void {
            const documents = &machine.documents;

            const value = switch (held.*) {
                .alignment => try documents.alignment(machine.pop()),
                .choice => |name| blk: {
                    const fitting = machine.pop();
                    const broken = machine.pop();

                    break :blk try documents.break_or(.{
                        .broken = broken,
                        .fitting = fitting,
                        .name = name,
                    });
                },
                .comments => |offset| try machine.comments_held(offset),
                .comments_enclosed => |offset| try machine.comments_enclosed(offset),
                .comments_joined => |offset| try machine.comments_joined(offset),
                .comments_lead => |offset| try machine.comments_lead_before(offset),
                .concatenate => |count| try machine.concatenate(count),
                .glue => try machine.join(.{ .breaks = false }),
                .group => |group| try documents.group(.{
                    .inner = machine.pop(),
                    .mode = group.mode,
                    .name = group.name,
                }),
                .handle => |handle| handle,
                .hard_line => try documents.hard_line(),
                .locate => |position| {
                    machine.position = position;

                    return;
                },
                .mark => |position| {
                    machine.indent_mark(position.line);
                    machine.position = position;

                    return;
                },
                .move => |move| (try machine.moved(move)).document,
                .nest => |nest| try documents.nest(.{
                    .columns = nest.columns,
                    .inner = machine.pop(),
                    .is_negated = nest.is_negated,
                }),
                .nest_broken => |name| blk: {
                    const inner = machine.pop();

                    break :blk try documents.break_or(.{
                        .broken = try documents.nest(.{ .inner = inner }),
                        .fitting = inner,
                        .name = name,
                    });
                },
                .newline => |amount| try documents.newline(amount),
                .phantom => try documents.phantom(),
                .region => |region| try machine.region_emit(&region),
                .separate => try machine.join(.{ .breaks = true }),
                .shut => |position| try machine.shut(position),
                .space => |*space| try documents.space(space),
                .text => |bytes| try documents.text(bytes),
                .visit => unreachable,
            };

            try machine.values.pushed(value);
        }

        pub fn comments_before(machine: *Machine, reach: Reach) Error!Emitted {
            assert(reach.joint <= reach.offset);
            assert(machine.comment_next <= machine.comments.groups.count());

            var document: Handle = .nil;
            var line_count: i64 = 0;

            for (machine.comment_next..machine.comments.groups.count()) |index| {
                const items = machine.comments.group_items(@intCast(index));
                if (items[0].position.offset >= reach.offset) break;

                for (items) |*comment| {
                    const is_joined = comment.position.offset < reach.joint;

                    const emitted = if (is_joined)
                        try machine.comment_join(comment, reach.joint)
                    else
                        try machine.comment_emit(.{
                            .comment = comment,
                            .is_breakable = machine.is_breakable(comment, reach.is_free),
                        });

                    const parts = [_]Handle{ document, emitted.document };

                    document = try machine.documents.concatenate(&parts);
                    line_count += emitted.line_count;
                }

                machine.comment_next += 1;
            }

            return .{ .document = document, .line_count = line_count };
        }

        fn comments_held(machine: *Machine, offset: u32) Error!Handle {
            assert(offset < std.math.maxInt(u32));

            const joint = machine.comments.joint_before(offset);
            const emitted = try machine.comments_before(.{ .joint = joint, .offset = offset });

            return emitted.document;
        }

        fn comments_enclosed(machine: *Machine, offset: u32) Error!Handle {
            assert(offset > 0);
            assert(offset < std.math.maxInt(u32));

            const joint = machine.comments.joint_before(offset - 1);
            const emitted = try machine.comments_before(.{ .joint = joint, .offset = offset });

            return emitted.document;
        }

        fn comments_joined(machine: *Machine, offset: u32) Error!Handle {
            assert(offset < std.math.maxInt(u32));

            const emitted = try machine.comments_before(.{ .joint = offset, .offset = offset });

            return emitted.document;
        }

        fn comments_lead_before(machine: *Machine, offset: u32) Error!Handle {
            assert(offset < std.math.maxInt(u32));
            assert(machine.comment_next <= machine.comments.groups.count());

            const emitted = try machine.comments_before(.{ .offset = offset });
            if (emitted.document == .nil) return .nil;

            const parts = [_]Handle{ emitted.document, try machine.documents.newline(1) };

            return machine.documents.concatenate(&parts);
        }

        pub fn comment_emit(machine: *Machine, held: Placed) Error!Emitted {
            const comment = held.comment;

            assert(comment.text.len > 0);
            assert(comment.position.valid());

            const documents = &machine.documents;
            const line = comment.position.line;
            const is_inline = line == machine.position.line and machine.position.column != 1;
            const line_count = @as(i64, line) - machine.position.line;
            const breaks = try documents.newline(limited(line_count, blank_line_max + 1));

            machine.position = comment.position;
            machine.position.line = comment.line_end;

            if (machine.comments.region_at(line)) |region| {
                const is_start = region.is_empty and region.line_start == line;
                const is_whole = is_start and !comment.is_block;

                if (!is_whole) return .{ .document = .nil, .line_count = 1 };

                const parts = [_]Handle{
                    try documents.nest(.{ .inner = breaks, .is_negated = true }),
                    try documents.text(region.text),
                };

                return .{
                    .document = try documents.concatenate(&parts),
                    .line_count = region.line_end - region.line_start,
                };
            }

            var parts: [4]Handle = @splat(.nil);

            parts[0] = breaks;

            if (is_inline) {
                parts[1] = try documents.space(&.{ .breaks = held.is_breakable });
            }

            if (comment.is_block) {
                parts[3] = try documents.text(comment.text);
            } else {
                if (is_inline) {
                    if (machine.indent_take(line)) {
                        parts[2] = try documents.text(machine.indentation);
                    }
                }

                parts[3] = try documents.suffix(comment.text);
            }

            return .{
                .document = try documents.concatenate(&parts),
                .line_count = line_count + (comment.line_end - line),
            };
        }

        fn is_breakable(machine: *const Machine, comment: *const Comment, is_free: bool) bool {
            assert(comment.text.len > 0);
            assert(comment.position.valid());

            if (!comment.is_block) return false;
            if (is_free) return true;

            const values = machine.values.const_slice();

            if (values.len > 0) {
                if (machine.documents.is_parted(values[values.len - 1])) return true;
            }

            return machine.comments.joint_before(comment.position.offset) == 0;
        }

        fn comment_join(machine: *Machine, comment: *const Comment, joint: u32) Error!Emitted {
            assert(comment.position.offset < joint);
            assert(comment.text.len > 0);
            assert(comment.position.valid());

            const documents = &machine.documents;
            const line = comment.position.line;

            if (machine.comments.region_at(line) != null) {
                return machine.comment_emit(.{ .comment = comment, .is_breakable = false });
            }

            machine.position = machine.lines.position_of(joint);

            if (!comment.is_block) {
                return .{ .document = try documents.suffix(comment.text), .line_count = 0 };
            }

            const parts = [_]Handle{
                try documents.space(&.{ .breaks = false }),
                try documents.text(comment.text),
            };

            return .{ .document = try documents.concatenate(&parts), .line_count = 0 };
        }

        fn region_emit(machine: *Machine, held: *const Disabled) Error!Handle {
            assert(held.text.len > 0);

            const documents = &machine.documents;
            var position = held.position;

            position.line -|= 1;

            const lead = try machine.moved(.{ .position = position });
            const settled = try machine.moved(.{ .position = held.position });

            machine.position = held.end;

            var document = try documents.concatenate(&.{
                lead.document,
                try documents.nest(.{ .inner = settled.document, .is_negated = true }),
                try documents.text(held.text),
            });

            for (machine.comment_next..machine.comments.groups.count()) |index| {
                const items = machine.comments.group_items(@intCast(index));
                if (items[0].position.line > held.end.line) break;

                for (items) |*comment| {
                    if (comment.position.line <= held.end.line) continue;

                    const emitted = try machine.comment_emit(.{
                        .comment = comment,
                        .is_breakable = comment.is_block,
                    });

                    document = try documents.concatenate(&.{ document, emitted.document });
                }

                machine.comment_next += 1;
            }

            return document;
        }

        fn shut(machine: *Machine, position: Position) Error!Handle {
            assert(position.valid());

            const settled = try machine.moved(.{ .limit = 1, .position = position });
            if (settled.is_down) return settled.document;

            const parts = [_]Handle{ settled.document, try machine.documents.newline(1) };

            return machine.documents.concatenate(&parts);
        }

        fn indent_take(machine: *Machine, line: u32) bool {
            assert(line < machine.indented.count());

            const is_indented = machine.indented.get(line);

            machine.indented.slice()[line] = false;

            return is_indented;
        }

        pub fn indent_mark(machine: *Machine, line: u32) void {
            assert(line > 0);
            assert(line < machine.indented.count());

            machine.indented.slice()[line] = true;
        }

        pub fn moved(machine: *Machine, move: Move) Error!Moved {
            assert(move.limit <= blank_line_max + 1);

            const position = move.position;

            if (position.line < machine.position.line) {
                return .{ .document = .nil, .is_down = false };
            }

            const line_count = @as(i64, position.line) - machine.position.line;
            const emitted = try machine.comments_before(.{
                .is_free = true,
                .offset = position.offset,
            });

            const amount = limited(line_count - emitted.line_count, move.limit);

            machine.position = position;

            const parts = [_]Handle{ emitted.document, try machine.documents.newline(amount) };

            return .{
                .document = try machine.documents.concatenate(&parts),
                .is_down = line_count > 0,
            };
        }

        fn concatenate(machine: *Machine, count: u32) Error!Handle {
            assert(count <= machine.values.count());

            const start = machine.values.count() - count;
            const parts = machine.values.const_slice()[start..];
            const document = try machine.documents.concatenate(parts);

            machine.values.truncate(start);

            return document;
        }

        fn join(machine: *Machine, options: struct { breaks: bool }) Error!Handle {
            assert(machine.values.count() >= 2);

            const right = machine.pop();
            const left = machine.pop();

            if (left == .nil) return right;
            if (right == .nil) return left;

            const parts = [_]Handle{
                left,
                try machine.documents.space(&.{ .breaks = options.breaks }),
                right,
            };

            return machine.documents.concatenate(&parts);
        }

        fn pop(machine: *Machine) Handle {
            assert(!machine.values.empty());

            return machine.values.pop().?;
        }

        pub fn plan(machine: *Machine, steps: []const Step) Error!void {
            assert(steps.len <= std.math.maxInt(u32));

            for (0..steps.len) |offset| {
                try machine.tasks.pushed(steps[steps.len - 1 - offset]);
            }
        }

        pub fn is_commented(machine: *const Machine, range: struct { end: u32, start: u32 }) bool {
            assert(range.start <= range.end);

            return machine.comments.is_any_within(.{
                .end = range.end,
                .group_first = machine.comment_next,
                .start = range.start,
            });
        }
    };
}

pub const Disabled = struct { end: Position, position: Position, text: []const u8 };
pub const Emitted = struct { document: Handle, line_count: i64 };

pub const Move = struct {
    limit: u32 = blank_line_max + 1,
    position: Position,
};

pub const Moved = struct { document: Handle, is_down: bool };
pub const Placed = struct { comment: *const Comment, is_breakable: bool };
pub const Reach = struct { is_free: bool = false, joint: u32 = 0, offset: u32 };
const blank_line_max = 2;
const documents_per_element = 12;
const tasks_per_element = 24;

fn limited(line_count: i64, limit: u32) u32 {
    assert(limit <= blank_line_max + 1);

    return @intCast(std.math.clamp(line_count, 0, limit));
}

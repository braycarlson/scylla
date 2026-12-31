const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const ascii_whitespace = @import("../../text.zig").scan.ascii_whitespace;
const escape = @import("printer.zig").escape;
const form_feed = @import("printer.zig").form_feed;

pub const Build = struct {
    frames: ArrayType(Frame),
    held: ArrayType(Node),
    lowering_tasks: ArrayType(LoweringTask),
    lowering_values: ArrayType(u32),
    rendering_tasks: ArrayType(Rendering),
    walk_and: ArrayType(Visit),
    walk_lit: ArrayType(Visit),
    walk_or: ArrayType(Visit),

    pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Build {
        var build: Build = undefined;

        build.frames = try .init(gpa, go_build_size_max);
        errdefer build.frames.deinit(gpa);

        build.held = try .init(gpa, constraint_max);
        errdefer build.held.deinit(gpa);

        build.lowering_tasks = try .init(gpa, lowering_task_max);
        errdefer build.lowering_tasks.deinit(gpa);

        build.lowering_values = try .init(gpa, constraint_max + 1);
        errdefer build.lowering_values.deinit(gpa);

        build.rendering_tasks = try .init(gpa, rendering_task_max);
        errdefer build.rendering_tasks.deinit(gpa);

        build.walk_and = try .init(gpa, constraint_max + 1);
        errdefer build.walk_and.deinit(gpa);

        build.walk_lit = try .init(gpa, constraint_max + 1);
        errdefer build.walk_lit.deinit(gpa);

        build.walk_or = try .init(gpa, constraint_max + 1);

        assert(build.frames.capacity() == go_build_size_max);
        assert(build.held.capacity() == constraint_max);

        return build;
    }

    pub fn deinit(build: *Build, gpa: std.mem.Allocator) void {
        assert(build.frames.capacity() == go_build_size_max);
        assert(build.held.capacity() == constraint_max);

        build.walk_or.deinit(gpa);
        build.walk_lit.deinit(gpa);
        build.walk_and.deinit(gpa);
        build.rendering_tasks.deinit(gpa);
        build.lowering_values.deinit(gpa);
        build.lowering_tasks.deinit(gpa);
        build.held.deinit(gpa);
        build.frames.deinit(gpa);
        build.* = undefined;
    }
};

const Constraint = struct {
    at: u32,
    build: *Build,
    line: []const u8,
    tagged: bool,
    token_end: u32,
    token_start: u32,

    fn init(build: *Build) Constraint {
        assert(build.held.capacity() == constraint_max);
        assert(build.frames.capacity() == go_build_size_max);

        build.held.clear();

        return .{
            .at = 0,
            .build = build,
            .line = "",
            .tagged = false,
            .token_end = 0,
            .token_start = 0,
        };
    }

    fn count(constraint: *const Constraint) u32 {
        assert(constraint.build.held.count() <= constraint_max);

        return constraint.build.held.count();
    }

    fn node_at(constraint: *const Constraint, index: u32) Node {
        assert(index < constraint.build.held.count());

        return constraint.build.held.get(index);
    }

    fn read(constraint: *Constraint, expression: []const u8) ?u32 {
        assert(constraint.count() <= constraint_max);
        assert(expression.len < std.math.maxInt(u32));

        constraint.at = 0;
        constraint.line = expression;
        constraint.build.frames.clear();
        constraint.build.frames.push(Frame.empty);

        var size: u32 = 0;

        for (0..expression.len + 1) |_| {
            size += 1;

            if (size > go_build_size_max) return null;

            const depth = constraint.build.frames.count() - 1;

            assert(depth < go_build_size_max);

            const frame = &constraint.build.frames.slice()[depth];

            frame.negated = constraint.read_negation() orelse return null;

            if (constraint.token_is("(")) {
                if (constraint.build.frames.full()) return null;

                constraint.build.frames.push(Frame.empty);

                continue;
            }

            const atom = constraint.read_tag() orelse return null;
            const step = constraint.read_closed(atom) orelse return null;

            switch (step) {
                .more => {},
                .root => |root| return root,
            }
        }

        unreachable;
    }

    fn read_negation(constraint: *Constraint) ?bool {
        if (!constraint.lex()) return null;
        if (!constraint.token_is("!")) return false;
        if (!constraint.lex()) return null;
        if (constraint.token_is("!")) return null;

        assert(constraint.at <= constraint.line.len);

        return true;
    }

    fn read_tag(constraint: *Constraint) ?u32 {
        assert(constraint.token_start <= constraint.token_end);

        if (!constraint.tagged) return null;

        const word = constraint.text();

        assert(valid_tag(word));

        if (!constraint.lex()) return null;
        return constraint.tag(word);
    }

    fn read_closed(constraint: *Constraint, atom: u32) ?Step {
        assert(!constraint.build.frames.empty());
        assert(atom < constraint.count());

        var held = atom;

        for (0..go_build_size_max) |_| {
            const depth = constraint.build.frames.count() - 1;
            const frame = &constraint.build.frames.slice()[depth];

            if (frame.negated) held = constraint.negate(held) orelse return null;

            if (frame.conjunction) |left| {
                held = constraint.joined(
                    .conjunction,
                    .{ .left = left, .right = held },
                ) orelse return null;
            }

            if (constraint.token_is("&&")) {
                frame.conjunction = held;

                return .more;
            }

            frame.conjunction = null;

            if (frame.disjunction) |left| {
                held = constraint.joined(
                    .disjunction,
                    .{ .left = left, .right = held },
                ) orelse return null;
            }

            if (constraint.token_is("||")) {
                frame.disjunction = held;

                return .more;
            }

            if (depth == 0) return .{ .root = held };
            if (!constraint.token_is(")")) return null;
            if (!constraint.lex()) return null;

            _ = constraint.build.frames.pop();
        }

        unreachable;
    }

    fn read_plus(constraint: *Constraint, arguments: []const u8) ?u32 {
        assert(constraint.count() <= constraint_max);
        assert(arguments.len < std.math.maxInt(u32));

        var clauses: ?u32 = null;
        var pieces = std.mem.splitAny(u8, arguments, " \t");
        var size: u32 = 0;

        for (0..arguments.len + 1) |_| {
            const clause = pieces.next() orelse break;
            if (clause.len == 0) continue;

            const found = constraint.read_plus_clause(clause, &size) orelse return null;

            if (clauses) |held| {
                size += 1;

                if (size > plus_build_size_max) return null;

                clauses = constraint.joined(
                    .disjunction,
                    .{ .left = held, .right = found },
                ) orelse return null;
            } else {
                clauses = found;
            }
        }

        if (clauses) |held| return held;
        return constraint.tag(ignore_tag);
    }

    fn read_plus_clause(constraint: *Constraint, clause: []const u8, size: *u32) ?u32 {
        assert(clause.len > 0);
        assert(std.mem.findAny(u8, clause, " \t") == null);

        var words: ?u32 = null;
        var pieces = std.mem.splitScalar(u8, clause, ',');

        for (0..clause.len + 1) |_| {
            const piece = pieces.next() orelse break;
            const one = constraint.read_plus_word(piece) orelse return null;

            if (words) |held| {
                size.* += 1;

                if (size.* > plus_build_size_max) return null;

                words = constraint.joined(
                    .conjunction,
                    .{ .left = held, .right = one },
                ) orelse return null;
            } else {
                words = one;
            }
        }

        assert(words != null);

        return words;
    }

    fn read_plus_word(constraint: *Constraint, piece: []const u8) ?u32 {
        assert(std.mem.findScalar(u8, piece, ',') == null);

        const doubled = std.mem.startsWith(u8, piece, "!!") or std.mem.eql(u8, piece, "!");
        var negated = false;
        var word = piece;

        if (doubled) {
            word = ignore_tag;
        } else {
            if (std.mem.startsWith(u8, word, "!")) {
                negated = true;
                word = word[1..];
            }

            if (!valid_tag(word)) word = ignore_tag;
        }

        assert(valid_tag(word));

        const one = constraint.tag(word) orelse return null;
        if (!negated) return one;
        return constraint.negate(one);
    }

    fn lowered(constraint: *Constraint, start: Visit) ?u32 {
        assert(start.node < constraint.count());
        assert(start.budget <= constraint_max);

        var lowering: Lowering = .{
            .tasks = &constraint.build.lowering_tasks,
            .values = &constraint.build.lowering_values,
        };

        lowering.tasks.clear();
        lowering.values.clear();

        lowering.task_push(.{
            .visit = .{ .budget = start.budget, .negated = false, .node = start.node },
        });

        for (0..lowering_step_max) |_| {
            const task = lowering.task_pop() orelse break;

            switch (task) {
                .join => |join| {
                    const right = lowering.value_pop();
                    const left = lowering.value_pop();
                    const original = constraint.node_at(join.original);

                    const unchanged = !join.flipped and left == original.left and
                        right == original.right;

                    const held = if (unchanged)
                        join.original
                    else
                        constraint.joined(
                            join.kind,
                            .{ .left = left, .right = right },
                        ) orelse return null;

                    lowering.value_push(held);
                },
                .visit => |visit| {
                    if (!constraint.lowered_visit(&lowering, visit)) return null;
                },
            }
        }

        assert(lowering.tasks.empty());
        assert(lowering.values.count() == 1);

        return lowering.values.get(0);
    }

    fn lowered_visit(constraint: *Constraint, lowering: *Lowering, visit: LoweringVisit) bool {
        assert(visit.node < constraint.count());
        assert(visit.budget <= constraint_max);

        if (visit.budget == 0) return false;

        const one = constraint.node_at(visit.node);
        const budget = visit.budget - 1;

        switch (one.kind) {
            .tag => {
                if (!visit.negated) {
                    lowering.value_push(visit.node);

                    return true;
                }

                const held = constraint.negate(visit.node) orelse return false;

                lowering.value_push(held);
            },
            .negation => {
                const kept = constraint.node_at(one.left).kind == .tag and !visit.negated;

                if (kept) {
                    lowering.value_push(visit.node);

                    return true;
                }

                lowering.task_push(.{
                    .visit = .{ .budget = budget, .negated = !visit.negated, .node = one.left },
                });
            },
            .conjunction, .disjunction => {
                const flipped = visit.negated == (one.kind == .conjunction);
                const kind: Operator = if (flipped) .disjunction else .conjunction;

                lowering.task_push(.{ .join = .{
                    .flipped = visit.negated,
                    .kind = kind,
                    .original = visit.node,
                } });

                lowering.task_push(.{
                    .visit = .{ .budget = budget, .negated = visit.negated, .node = one.right },
                });

                lowering.task_push(.{
                    .visit = .{ .budget = budget, .negated = visit.negated, .node = one.left },
                });
            },
        }

        return true;
    }

    fn lex(constraint: *Constraint) bool {
        assert(constraint.at <= constraint.line.len);

        const source = constraint.line;

        constraint.tagged = false;

        constraint.at += @intCast(std.mem.findNone(u8, source[constraint.at..], " \t") orelse
            source.len - constraint.at);

        const at = constraint.at;

        if (at >= source.len) {
            constraint.token_start = at;
            constraint.token_end = at;

            return true;
        }

        const byte = source[at];
        const doubled = byte == '&' or byte == '|';

        if (doubled) {
            if (at + 1 >= source.len) return false;
            if (source[at + 1] != byte) return false;
        }

        const width: u32 = switch (byte) {
            '(', ')', '!' => 1,
            '&', '|' => 2,
            else => tagged_length(source[at..]),
        };

        if (width == 0) return false;

        constraint.token_start = at;
        constraint.token_end = at + width;
        constraint.at = at + width;
        constraint.tagged = tagging(byte);

        assert(constraint.at <= source.len);
        assert(constraint.token_start < constraint.token_end);

        return true;
    }

    fn token_is(constraint: *const Constraint, word: []const u8) bool {
        assert(word.len > 0);
        assert(constraint.token_end <= constraint.line.len);

        return std.mem.eql(u8, constraint.text(), word);
    }

    fn text(constraint: *const Constraint) []const u8 {
        assert(constraint.token_start <= constraint.token_end);
        assert(constraint.token_end <= constraint.line.len);

        return constraint.line[constraint.token_start..constraint.token_end];
    }

    fn push(constraint: *Constraint, node: *const Node) ?u32 {
        assert(constraint.count() <= constraint_max);

        if (constraint.build.held.full()) return null;

        if (node.kind != .tag) assert(node.left < constraint.count());
        if (node.kind == .conjunction) assert(node.right < constraint.count());
        if (node.kind == .disjunction) assert(node.right < constraint.count());

        const index = constraint.build.held.count();

        constraint.build.held.push(node.*);

        return index;
    }

    fn tag(constraint: *Constraint, word: []const u8) ?u32 {
        assert(word.len > 0);
        assert(constraint.count() <= constraint_max);

        return constraint.push(&.{ .kind = .tag, .left = 0, .right = 0, .text = word });
    }

    fn joined(constraint: *Constraint, kind: Operator, pair: Pair) ?u32 {
        assert(pair.left < constraint.count());
        assert(pair.right < constraint.count());

        return constraint.push(&.{
            .kind = kind,
            .left = pair.left,
            .right = pair.right,
            .text = "",
        });
    }

    fn negate(constraint: *Constraint, held: u32) ?u32 {
        assert(held < constraint.count());
        assert(constraint.count() <= constraint_max);

        return constraint.push(&.{ .kind = .negation, .left = held, .right = 0, .text = "" });
    }
};

const Frame = struct {
    conjunction: ?u32,
    disjunction: ?u32,
    negated: bool,

    const empty: Frame = .{ .conjunction = null, .disjunction = null, .negated = false };
};

const Lowering = struct {
    tasks: *ArrayType(LoweringTask),
    values: *ArrayType(u32),

    fn task_pop(lowering: *Lowering) ?LoweringTask {
        assert(lowering.tasks.count() <= lowering_task_max);

        if (lowering.tasks.empty()) return null;
        return lowering.tasks.pop();
    }

    fn task_push(lowering: *Lowering, task: LoweringTask) void {
        assert(!lowering.tasks.full());
        assert(task == .join or task == .visit);

        switch (task) {
            .join => |join| assert(join.kind == .conjunction or join.kind == .disjunction),
            .visit => |visit| assert(visit.node < constraint_max),
        }

        lowering.tasks.push(task);
    }

    fn value_pop(lowering: *Lowering) u32 {
        assert(!lowering.values.empty());
        assert(lowering.values.count() <= constraint_max + 1);

        return lowering.values.pop() orelse unreachable;
    }

    fn value_push(lowering: *Lowering, value: u32) void {
        assert(!lowering.values.full());
        assert(value < constraint_max);

        lowering.values.push(value);
    }
};

const LoweringJoin = struct {
    flipped: bool,
    kind: Operator,
    original: u32,
};

const LoweringTask = union(enum) {
    join: LoweringJoin,
    visit: LoweringVisit,
};

const LoweringVisit = struct {
    budget: u32,
    negated: bool,
    node: u32,
};

const Node = struct {
    kind: Operator,
    left: u32,
    right: u32,
    text: []const u8,
};

const Operator = enum(u8) {
    tag,
    negation,
    conjunction,
    disjunction,
};

const Pair = struct {
    left: u32,
    right: u32,
};

const Rendered = struct {
    budget: u32,
    node: u32,
    rank: Operator,
};

const Rendering = union(enum) {
    close,
    node: Rendered,
    word: Operator,
};

const Step = union(enum) {
    more,
    root: u32,
};

const Visit = struct {
    budget: u32,
    node: u32,
};

const Walk = struct {
    visits: *ArrayType(Visit),

    fn init(visits: *ArrayType(Visit), start: Visit) Walk {
        assert(start.node < constraint_max);
        assert(start.budget <= constraint_max);

        visits.clear();
        visits.push(start);

        return .{ .visits = visits };
    }

    fn leaf(walk: *Walk, constraint: *const Constraint, kind: Operator) error{Overflow}!Visit {
        assert(kind == .conjunction or kind == .disjunction);
        assert(walk.visits.count() <= constraint_max + 1);

        for (0..constraint_max + 1) |_| {
            assert(!walk.visits.empty());

            const visit = walk.visits.pop() orelse unreachable;
            if (visit.budget == 0) return error.Overflow;

            const one = constraint.node_at(visit.node);
            if (one.kind != kind) return visit;

            assert(walk.visits.count() + 2 <= walk.visits.capacity());

            walk.visits.push(.{ .budget = visit.budget - 1, .node = one.right });
            walk.visits.push(.{ .budget = visit.budget - 1, .node = one.left });
        }

        unreachable;
    }
};

const comment = "//";
const constraint_max = 8192;
const go_build = "//go:build";
const go_build_size_max = 1000;
const ignore_tag = "ignore";
const lowering_step_max = 3 * constraint_max + 1;
const lowering_task_max = 2 * constraint_max + 1;
const newlines: []const u8 = &.{ '\n', form_feed };
const plus_build = "+build";
const plus_build_size_max = 100;
const rendering_step_max = 4 * constraint_max;
const rendering_task_max = 4 * constraint_max;

pub const Marked = struct {
    goes: []const u32,
    output: []const u8,
    plus: []const u32,

    fn insertion(marked: *const Marked) u32 {
        const output = marked.output;
        var insert: u32 = 0;
        var offset: u32 = 0;

        assert(output.len < std.math.maxInt(u32));

        for (0..output.len) |_| {
            offset = @intCast(std.mem.findNonePos(u8, output, offset, " \t") orelse break);

            const is_comment = std.mem.startsWith(u8, output[offset..], &.{ escape, '/', '/' });

            if (is_comment) {
                offset = @intCast(std.mem.findAnyPos(u8, output, offset, newlines) orelse break);
            }

            if (std.mem.findScalar(u8, newlines, output[offset]) == null) break;

            offset += 1;

            if (!is_comment) insert = offset;
            if (offset == output.len) break;
        }

        const plus = offset_before(marked.plus, insert) orelse insert;
        const place = offset_before(marked.goes, insert) orelse plus;

        assert(place <= insert);

        return place;
    }

    fn line_at(marked: *const Marked, offset: u32) []const u8 {
        assert(offset <= marked.output.len);

        const rest = marked.output[offset..];
        const end = std.mem.findAny(u8, rest, newlines) orelse return rest;

        return rest[0 .. end + 1];
    }

    fn text_at(marked: *const Marked, offset: u32) []const u8 {
        assert(offset <= marked.output.len);

        const rest = marked.output[offset..];
        const start = @intFromBool(rest.len > 0 and rest[0] == escape);
        const text = rest[start..];

        return text[0 .. std.mem.findAny(u8, text, newlines ++ .{escape}) orelse text.len];
    }
};

pub fn fix(build: *Build, marked: *const Marked, out: *Buffer) error{Overflow}!void {
    assert(marked.goes.len + marked.plus.len > 0);
    assert(out.empty());

    const insert = marked.insertion();

    try out.push(marked.output[0..insert]);
    try push_block(build, marked, out);

    const after = out.count();
    var goes = marked.goes;
    var plus = marked.plus;
    var start = insert;

    for (0..marked.goes.len + marked.plus.len) |_| {
        const is_go = plus.len == 0 or (goes.len > 0 and goes[0] < plus[0]);
        const list = if (is_go) &goes else &plus;
        const end = list.*[0];

        list.* = list.*[1..];

        if (end < start) continue;

        try push_lines(out, after, marked.output[start..end]);

        start = end + @as(u32, @intCast(marked.line_at(end).len));
    }

    try push_lines(out, after, marked.output[start..]);

    if (is_blank_ended(out.const_slice()[after..])) out.truncate(out.count() - 1);
}

fn is_blank_ended(text: []const u8) bool {
    assert(text.len < std.math.maxInt(u32));

    if (text.len < 2) return false;
    return std.mem.findNone(u8, text[text.len - 2 ..], newlines) == null;
}

fn offset_before(offsets: []const u32, insert: u32) ?u32 {
    assert(insert < std.math.maxInt(u32));

    if (offsets.len == 0) return null;
    if (offsets[0] >= insert) return null;
    return offsets[0];
}

fn push_block(build: *Build, marked: *const Marked, out: *Buffer) error{Overflow}!void {
    assert(marked.goes.len + marked.plus.len > 0);

    var constraint = Constraint.init(build);

    const root = root_of(marked, &constraint) orelse {
        for ([_][]const u32{ marked.goes, marked.plus }) |offsets| {
            for (offsets) |offset| try out.push(marked.line_at(offset));
        }

        return out.push("\n");
    };

    const start: Visit = .{ .budget = constraint_max, .node = root };

    try out.push(.{escape} ++ "//go:build ");
    try rendered(&constraint, start, .tag, out);
    try out.push(.{escape} ++ "\n");

    if (marked.plus.len > 0) try written_plus(&constraint, start, out);

    try out.push("\n");
}

fn push_lines(out: *Buffer, after: u32, lines: []const u8) error{Overflow}!void {
    assert(after <= out.count());

    if (lines.len == 0) return;

    const held = out.const_slice()[after..];
    const is_blank = std.mem.findScalar(u8, newlines, lines[0]) != null;
    const is_ended = held.len == 0 or is_blank_ended(held);
    const is_doubled = is_blank and is_ended;

    try out.push(if (is_doubled) lines[1..] else lines);
}

fn root_of(marked: *const Marked, constraint: *Constraint) ?u32 {
    assert(marked.goes.len + marked.plus.len > 0);
    assert(constraint.count() == 0);

    if (marked.goes.len == 1) {
        const text = constrained(marked.text_at(marked.goes[0])) orelse return null;

        return constraint.read(text);
    }

    if (marked.goes.len > 0) return null;

    var root: ?u32 = null;

    for (marked.plus) |offset| {
        const text = plussed(marked.text_at(offset)) orelse return null;
        const right = constraint.read_plus(text) orelse return null;

        root = if (root) |left|
            constraint.joined(.conjunction, .{ .left = left, .right = right }) orelse return null
        else
            right;
    }

    return root;
}

fn written_plus(
    constraint: *Constraint,
    start: Visit,
    out: *Buffer,
) error{Overflow}!void {
    assert(start.node < constraint.count());
    assert(start.budget == constraint_max);

    var flat = true;
    var held = constraint.lowered(start);

    if (held) |found| {
        if (!plus_read_ok(constraint, .{ .budget = start.budget, .node = found }, &flat)) {
            held = null;
        }
    }

    const root = held orelse {
        return out.push("// +build error: expression too complex for // +build lines\n");
    };

    const next: Visit = .{ .budget = start.budget, .node = root };

    if (!flat) return plus_lines(constraint, next, out);

    try out.push("// +build ");
    try plus_commas(constraint, next, out);
    try out.push("\n");
}

fn rendered(
    constraint: *const Constraint,
    start: Visit,
    rank: Operator,
    out: *Buffer,
) error{Overflow}!void {
    assert(start.node < constraint.count());
    assert(rank != .negation);
    assert(start.budget < std.math.maxInt(u32));

    const tasks = &constraint.build.rendering_tasks;

    tasks.clear();
    tasks.push(.{ .node = .{ .budget = start.budget, .node = start.node, .rank = rank } });

    for (0..rendering_step_max) |_| {
        const current = tasks.pop() orelse break;

        switch (current) {
            .close => try out.push(")"),
            .node => |task| try rendered_node(constraint, task, out, tasks),
            .word => |kind| try out.push(if (kind == .conjunction) " && " else " || "),
        }
    }

    assert(tasks.empty());
}

fn rendered_node(
    constraint: *const Constraint,
    task: Rendered,
    out: *Buffer,
    tasks: *ArrayType(Rendering),
) error{Overflow}!void {
    assert(task.node < constraint.count());
    assert(tasks.count() + 4 <= rendering_task_max);

    if (task.budget == 0) return error.Overflow;

    const one = constraint.node_at(task.node);
    const budget = task.budget - 1;
    const inner = if (one.kind == .tag) Operator.tag else constraint.node_at(one.left).kind;

    const wrapped = switch (one.kind) {
        .tag => false,
        .negation => inner == .conjunction or inner == .disjunction,
        .conjunction, .disjunction => task.rank != .tag and one.kind != task.rank,
    };

    if (one.kind == .tag) return out.push(one.text);

    if (one.kind == .negation) try out.push("!");
    if (wrapped) try out.push("(");
    if (wrapped) tasks.push(.close);

    if (one.kind == .negation) {
        tasks.push(.{ .node = .{ .budget = budget, .node = one.left, .rank = .tag } });

        return;
    }

    tasks.push(.{ .node = .{ .budget = budget, .node = one.right, .rank = one.kind } });
    tasks.push(.{ .word = one.kind });
    tasks.push(.{ .node = .{ .budget = budget, .node = one.left, .rank = one.kind } });

    assert(tasks.count() <= rendering_task_max);
}

fn plus_read_ok(constraint: *const Constraint, start: Visit, flat: *bool) bool {
    assert(start.node < constraint.count());
    assert(start.budget <= constraint_max);

    var walk = Walk.init(&constraint.build.walk_and, start);

    for (0..constraint_max + 1) |_| {
        if (walk.visits.empty()) return true;

        const leaf = walk.leaf(constraint, .conjunction) catch |err| switch (err) {
            error.Overflow => return false,
        };

        if (constraint.node_at(leaf.node).kind == .disjunction) flat.* = false;
        if (!ored_literals(constraint, leaf)) return false;
    }

    unreachable;
}

fn ored_literals(constraint: *const Constraint, start: Visit) bool {
    assert(start.node < constraint.count());
    assert(start.budget <= constraint_max);

    var walk = Walk.init(&constraint.build.walk_or, start);

    for (0..constraint_max + 1) |_| {
        if (walk.visits.empty()) return true;

        const leaf = walk.leaf(constraint, .disjunction) catch |err| switch (err) {
            error.Overflow => return false,
        };

        if (leaf.budget == 0) return false;

        if (!anded_literals(constraint, .{ .budget = leaf.budget - 1, .node = leaf.node })) {
            return false;
        }
    }

    unreachable;
}

fn anded_literals(constraint: *const Constraint, start: Visit) bool {
    assert(start.node < constraint.count());
    assert(start.budget <= constraint_max);

    var walk = Walk.init(&constraint.build.walk_lit, start);

    for (0..constraint_max + 1) |_| {
        if (walk.visits.empty()) return true;

        const leaf = walk.leaf(constraint, .conjunction) catch |err| switch (err) {
            error.Overflow => return false,
        };

        if (!literal(constraint, leaf.node)) return false;
    }

    unreachable;
}

fn literal(constraint: *const Constraint, node: u32) bool {
    assert(node < constraint.count());
    assert(constraint.count() <= constraint_max);

    const one = constraint.node_at(node);
    if (one.kind == .tag) return true;
    if (one.kind != .negation) return false;
    return constraint.node_at(one.left).kind == .tag;
}

fn plus_lines(
    constraint: *const Constraint,
    start: Visit,
    out: *Buffer,
) error{Overflow}!void {
    assert(start.node < constraint.count());
    assert(start.budget <= constraint_max);

    var walk = Walk.init(&constraint.build.walk_and, start);

    for (0..constraint_max + 1) |_| {
        if (walk.visits.empty()) return;

        const leaf = try walk.leaf(constraint, .conjunction);

        try out.push("// +build");
        try plus_spaces(constraint, leaf, out);
        try out.push("\n");
    }

    unreachable;
}

fn plus_spaces(
    constraint: *const Constraint,
    start: Visit,
    out: *Buffer,
) error{Overflow}!void {
    assert(start.node < constraint.count());
    assert(start.budget <= constraint_max);

    var walk = Walk.init(&constraint.build.walk_or, start);

    for (0..constraint_max + 1) |_| {
        if (walk.visits.empty()) return;

        const leaf = try walk.leaf(constraint, .disjunction);

        try out.push(" ");
        try plus_commas(constraint, leaf, out);
    }

    unreachable;
}

fn plus_commas(
    constraint: *const Constraint,
    start: Visit,
    out: *Buffer,
) error{Overflow}!void {
    assert(start.node < constraint.count());
    assert(start.budget <= constraint_max);

    var walk = Walk.init(&constraint.build.walk_lit, start);
    var separated = false;

    for (0..constraint_max + 1) |_| {
        if (walk.visits.empty()) return;

        const leaf = try walk.leaf(constraint, .conjunction);

        if (separated) try out.push(",");

        separated = true;

        try rendered(constraint, leaf, .tag, out);
    }

    unreachable;
}

pub fn constrained(line: []const u8) ?[]const u8 {
    assert(std.mem.findScalar(u8, line, '\n') == null);

    if (!std.mem.startsWith(u8, line, go_build)) return null;

    const held = line[go_build.len..];
    const trim = std.mem.trim(u8, held, ascii_whitespace);

    if (held.len == trim.len) {
        if (held.len > 0) return null;
    }

    if (trim.len > 0) assert(std.mem.findScalar(u8, ascii_whitespace, trim[0]) == null);

    return trim;
}

pub fn plussed(line: []const u8) ?[]const u8 {
    assert(std.mem.findScalar(u8, line, '\n') == null);

    if (!std.mem.startsWith(u8, line, comment)) return null;

    const held = std.mem.trim(u8, line[comment.len..], ascii_whitespace);
    if (!std.mem.startsWith(u8, held, plus_build)) return null;

    const rest = held[plus_build.len..];
    const trim = std.mem.trim(u8, rest, ascii_whitespace);

    if (rest.len == trim.len) {
        if (rest.len > 0) return null;
    }

    if (trim.len > 0) assert(std.mem.findScalar(u8, ascii_whitespace, trim[0]) == null);

    return trim;
}

fn tagging(byte: u8) bool {
    if (byte < '.') return false;

    return std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '.' or byte >= 0x80;
}

fn tagged_length(text: []const u8) u32 {
    assert(text.len < std.math.maxInt(u32));

    var width: u32 = 0;

    for (text) |byte| {
        if (!tagging(byte)) break;

        width += 1;
    }

    assert(width <= text.len);
    if (width < text.len) assert(!tagging(text[width]));

    return width;
}

fn valid_tag(word: []const u8) bool {
    if (word.len == 0) return false;

    const width = tagged_length(word);

    assert(width <= word.len);

    return width == word.len;
}

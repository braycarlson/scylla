const std = @import("std");
const assert = std.debug.assert;
const Arena = @import("text.zig").Arena;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Item = @import("list.zig").Item;
const Kind = @import("unit.zig").Kind;
const Link = @import("chain.zig").Link;
const List = @import("import.zig").List;
const Node = @import("unit.zig").Node;
const Parser = @import("snippet.zig").Parser;
const Range = @import("unit.zig").Range;
const Segment = @import("import.zig").Segment;
const Shape = @import("shape.zig").Shape;
const Store = @import("store.zig").Store;
const Unit = @import("unit.zig").Unit;
const Use = @import("import.zig").Use;

pub const Attempt = struct {
    text: ?[]const u8,

    pub const refused: Attempt = .{ .text = null };

    pub fn of(result: *const Failure![]const u8) Stop!Attempt {
        const text = result.* catch |failure| switch (failure) {
            error.Unfit => return .refused,
            error.Exhausted => return error.Exhausted,
            error.Pending => return error.Pending,
        };

        return .{ .text = text };
    }
};

pub const Failure = error{ Exhausted, Pending, Unfit };

pub const Flags = packed struct(u8) {
    choice: bool = false,
    definition: bool = false,
    last: bool = false,
    macro: bool = false,
    one_line_chain: bool = false,
    recovers: bool = false,
    subexpression: bool = false,
    unused: u1 = 0,
};

pub const Query = struct {
    flags: Flags,
    node: u32,
    shape: Shape,
    task: Task,
    unit: u32,
    value: u32,

    fn eql(query: *const Query, other: *const Query) bool {
        if (query.node != other.node) return false;
        if (query.task != other.task) return false;
        if (query.unit != other.unit) return false;
        if (query.value != other.value) return false;
        if (query.flags != other.flags) return false;
        if (query.shape.width != other.shape.width) return false;
        if (query.shape.offset != other.shape.offset) return false;
        if (query.shape.indent.block != other.shape.indent.block) return false;
        return query.shape.indent.alignment == other.shape.indent.alignment;
    }

    fn hash(query: *const Query) u32 {
        assert(query.shape.valid());

        const parts = [_]u32{
            query.node,
            @backingInt(query.task),
            @as(u8, @bitCast(query.flags)),
            query.unit,
            query.value,
            query.shape.width,
            query.shape.offset,
            query.shape.indent.block,
            query.shape.indent.alignment,
        };

        var held: u64 = hash_seed;

        for (parts) |part| held = (held ^ part) *% hash_prime;

        return @truncate(held ^ (held >> 32));
    }
};

pub const Stop = error{ Exhausted, Pending };

pub const Task = enum(u8) {
    arm,
    block,
    bound,
    bounds,
    chain_item,
    choice,
    closure_body,
    definition,
    expression,
    field,
    file,
    generic,
    group,
    item,
    macro,
    meta,
    parameter,
    parse,
    pattern,
    predicate,
    rule,
    signature,
    tool,
    type,
    use_tree,
    variant,
    visit,
};

const Budget = struct {
    limit: u64,
    spent: u64,

    const fresh: Budget = .{ .limit = work_unlimited, .spent = 0 };
};

const Entry = struct {
    next: u32,
    query: Query,
    text: ?[]const u8,
    value: u32,
};

const Frame = struct {
    limit: u64,
    mark: Mark,
    query: Query,
    started: bool,
};

const Mark = struct {
    entries: u32,
    floor: u32,
    indices: u32,
    store: Store.Mark,
    text: u32,
    units: u32,

    const none: Mark = .{
        .entries = 0,
        .floor = 0,
        .indices = 0,
        .store = .{},
        .text = 0,
        .units = 0,
    };
};

const Refusal = struct {
    before: ?u32,
    range: Range,
};

pub const Engine = struct {
    arena: Arena,
    budget: Budget,
    entries: ArrayType(Entry),
    floor: u32 = 0,
    frames: ArrayType(Frame),
    guarded: bool = false,
    heads: ArrayType(u32),
    indices: ArrayType(u32),
    items: ArrayType(Item),
    links: ArrayType(Link),
    lists: ArrayType(List),
    parser: Parser,
    refusals: ArrayType(Refusal),
    segments: ArrayType(Segment),
    store: Store,
    units: ArrayType(Unit),
    uses: ArrayType(Use),

    pub fn init(gpa: std.mem.Allocator, element_count_max: u32) std.mem.Allocator.Error!Engine {
        assert(element_count_max > 0);

        const entry_count = @max(element_count_max / 4, capacity_min);
        const list_count = @max(element_count_max / 8, capacity_min);
        const text_bytes = @max(element_count_max *| 16, text_bytes_floor);
        const token_count = @max(element_count_max / 2 +| 2, capacity_min);
        var arena = try Arena.init(gpa, @min(text_bytes, text_bytes_max));
        errdefer arena.deinit(gpa);

        var entries = try ArrayType(Entry).init(gpa, entry_count);
        errdefer entries.deinit(gpa);

        var frames = try ArrayType(Frame).init(gpa, list_count);
        errdefer frames.deinit(gpa);

        var heads = try ArrayType(u32).init(gpa, bucket_count(entry_count));
        errdefer heads.deinit(gpa);

        var indices = try ArrayType(u32).init(gpa, token_count);
        errdefer indices.deinit(gpa);

        var items = try ArrayType(Item).init(gpa, list_count);
        errdefer items.deinit(gpa);

        var links = try ArrayType(Link).init(gpa, list_count);
        errdefer links.deinit(gpa);

        var lists = try ArrayType(List).init(gpa, list_count);
        errdefer lists.deinit(gpa);

        var parser = try Parser.init(gpa, element_count_max);
        errdefer parser.deinit(gpa);

        const unit_count = @max(@divFloor(list_count, 8), capacity_min);
        var refusals = try ArrayType(Refusal).init(gpa, unit_count);
        errdefer refusals.deinit(gpa);

        var segments = try ArrayType(Segment).init(gpa, list_count);
        errdefer segments.deinit(gpa);

        var store = try Store.init(gpa, token_count);
        errdefer store.deinit(gpa);

        var units = try ArrayType(Unit).init(gpa, unit_count);
        errdefer units.deinit(gpa);

        const uses = try ArrayType(Use).init(gpa, list_count);

        heads.fill(none);

        return .{
            .arena = arena,
            .budget = .fresh,
            .entries = entries,
            .frames = frames,
            .heads = heads,
            .indices = indices,
            .items = items,
            .links = links,
            .lists = lists,
            .parser = parser,
            .refusals = refusals,
            .segments = segments,
            .store = store,
            .units = units,
            .uses = uses,
        };
    }

    pub fn deinit(engine: *Engine, gpa: std.mem.Allocator) void {
        assert(engine.entries.capacity() > 0);
        assert(engine.heads.capacity() > 0);

        engine.uses.deinit(gpa);
        engine.units.deinit(gpa);
        engine.store.deinit(gpa);
        engine.segments.deinit(gpa);
        engine.refusals.deinit(gpa);
        engine.parser.deinit(gpa);
        engine.lists.deinit(gpa);
        engine.links.deinit(gpa);
        engine.items.deinit(gpa);
        engine.indices.deinit(gpa);
        engine.heads.deinit(gpa);
        engine.frames.deinit(gpa);
        engine.entries.deinit(gpa);
        engine.arena.deinit(gpa);
        engine.* = undefined;
    }

    fn allowance(engine: *const Engine, query: *const Query) u64 {
        if (query.task != .expression) return work_unlimited;

        const unit = &engine.units.const_slice()[query.unit];
        const size = unit.offset_end(query.node) - unit.outer_start(query.node);
        const held = (@as(u64, size) + work_size_floor) * work_per_byte;

        assert(held >= work_size_floor * work_per_byte);

        return held;
    }

    pub fn answer(engine: *Engine, query: *const Query, attempt: Attempt, value: u32) Stop!void {
        assert(attempt.text == null or attempt.text.?.len <= std.math.maxInt(u32));
        assert(value <= engine.units.capacity());
        assert(engine.find(query) == null);
        assert(query.shape.valid());

        if (engine.entries.full()) return error.Exhausted;

        const bucket = &engine.heads.slice()[engine.bucket_of(query)];

        engine.entries.push(.{
            .next = bucket.*,
            .query = query.*,
            .text = attempt.text,
            .value = value,
        });

        bucket.* = engine.entries.count() - 1;
    }

    pub fn ask(engine: *Engine, query: *const Query) Failure![]const u8 {
        assert(query.shape.valid());

        if (engine.find(query)) |entry| return entry.text orelse error.Unfit;
        if (engine.frames.full()) return error.Exhausted;

        engine.frames.push(.{
            .limit = engine.budget.limit,
            .mark = .none,
            .query = query.*,
            .started = false,
        });

        return error.Pending;
    }

    pub fn attributes_gather(engine: *Engine, nodes: []const Node) error{Exhausted}![]const u32 {
        const start = engine.indices.count();
        var end: u32 = 0;

        for (nodes, 0..) |*node, index| {
            if (node.kind != .attribute) continue;
            if (node.token_start < end) continue;

            engine.indices.pushed(@intCast(index)) catch return error.Exhausted;
            end = node.token_end;
        }

        assert(engine.indices.count() >= start);

        return engine.indices.const_slice()[start..];
    }

    fn begin(engine: *Engine, index: u32) ?u32 {
        assert(index < engine.frames.count());

        const frames = engine.frames.slice();
        const frame = &frames[index];
        const spent = engine.budget.spent;

        if (!frame.started) {
            frame.limit = @min(frame.limit, spent +| engine.allowance(&frame.query));
            frame.mark = engine.mark();
            frame.started = true;
        }

        engine.budget.limit = frame.limit;

        if (spent <= frame.limit) return null;

        var first = index;

        for (0..index) |_| {
            if (frames[first - 1].limit >= spent) break;

            first -= 1;
        }

        assert(frames[first].started);

        return first;
    }

    fn bucket_of(engine: *const Engine, query: *const Query) u32 {
        const count = engine.heads.count();

        assert(count > 0);
        assert(std.math.isPowerOfTwo(count));

        return query.hash() & (count - 1);
    }

    pub fn clear(engine: *Engine) void {
        engine.arena.release(0);
        engine.budget = .fresh;
        engine.release(&.none);
        engine.frames.clear();
        engine.refusals.clear();
        engine.scratch_clear();

        assert(engine.entries.empty());
        assert(engine.units.empty());
    }

    pub fn comments_gather(engine: *Engine, raw: []const Kind) error{Exhausted}![]const u32 {
        const start = engine.indices.count();

        for (raw, 0..) |kind, index| {
            const commented = kind == .comment or kind == .doc_comment;
            if (!commented) continue;

            engine.indices.pushed(@intCast(index)) catch return error.Exhausted;
        }

        assert(engine.indices.count() >= start);

        return engine.indices.const_slice()[start..];
    }

    fn complete(
        engine: *Engine,
        options: struct { before: u32, index: u32 },
        attempt: Attempt,
    ) Stop!void {
        assert(options.index < engine.frames.count());
        assert(attempt.text == null or attempt.text.?.len <= std.math.maxInt(u32));

        const frame = engine.frames.get(options.index);

        assert(frame.started);
        assert(options.index + 1 == engine.frames.count());

        const crowded = engine.is_crowded(&frame.mark);
        const base = if (crowded) frame.mark.text else @max(options.before, engine.floor);

        if (crowded) engine.release(&frame.mark);

        const text = engine.arena.settled(base, attempt.text orelse "");
        const held: Attempt = if (attempt.text == null) .refused else .{ .text = text };

        try engine.answer(&frame.query, held, 0);
        engine.frames.truncate(options.index);
    }

    pub fn find(engine: *const Engine, query: *const Query) ?*const Entry {
        assert(query.shape.valid());

        const entries = engine.entries.const_slice();
        var index = engine.heads.get(engine.bucket_of(query));

        for (0..entries.len + 1) |_| {
            if (index == none) return null;

            const entry = &entries[index];
            if (entry.query.eql(query)) return entry;

            index = entry.next;
        }

        unreachable;
    }

    fn is_crowded(engine: *const Engine, held: *const Mark) bool {
        assert(held.entries <= engine.entries.count());
        assert(held.text <= engine.arena.used);
        assert(held.units <= engine.units.count());

        const used = engine.arena.used - held.text;
        const added = engine.entries.count() - held.entries;
        if (used > @divFloor(engine.arena.bytes.len, share_kept)) return true;
        if (added > @divFloor(engine.entries.capacity(), share_kept)) return true;
        if (engine.units.count() == held.units) return false;

        return engine.units.count() > @divFloor(engine.units.capacity(), 2);
    }

    pub fn keep(engine: *Engine) void {
        assert(engine.floor <= engine.arena.used);

        engine.floor = engine.arena.used;
    }

    fn mark(engine: *const Engine) Mark {
        assert(engine.floor <= engine.arena.used);

        return .{
            .entries = engine.entries.count(),
            .floor = engine.floor,
            .indices = engine.indices.count(),
            .text = engine.arena.used,
            .store = engine.store.mark(),
            .units = engine.units.count(),
        };
    }

    pub fn refusal_push(engine: *Engine, index: u32, range: Range) error{Exhausted}!void {
        assert(index < engine.units.count());
        assert(range.start < range.end);

        const unit = &engine.units.slice()[index];

        assert(range.end <= unit.source.len);

        if (unit.refusal) |last| {
            const held = engine.refusals.get(last).range;
            const same = held.start == range.start and held.end == range.end;
            if (same) return;
        }

        engine.refusals.pushed(.{
            .before = unit.refusal,
            .range = range,
        }) catch return error.Exhausted;

        unit.refusal = engine.refusals.count() - 1;
    }

    fn release(engine: *Engine, held: *const Mark) void {
        assert(held.entries <= engine.entries.count());
        assert(held.units <= engine.units.count());

        for (held.entries..engine.entries.count()) |_| {
            const entry = engine.entries.pop().?;
            const bucket = &engine.heads.slice()[engine.bucket_of(&entry.query)];

            assert(bucket.* == engine.entries.count());

            bucket.* = entry.next;
        }

        engine.floor = held.floor;
        engine.indices.truncate(held.indices);
        engine.store.truncate(held.store);
        engine.units.truncate(held.units);
    }

    pub fn run(
        engine: *Engine,
        query: *const Query,
        comptime dispatch: fn (*Engine, *const Query) Failure![]const u8,
    ) Failure![]const u8 {
        assert(engine.frames.empty());

        engine.frames.push(.{
            .limit = work_unlimited,
            .mark = .none,
            .query = query.*,
            .started = false,
        });

        for (0..step_count_max) |_| {
            if (engine.frames.empty()) break;

            const index = engine.frames.count() - 1;
            const before = engine.arena.used;
            const held = engine.frames.get(index).query;

            if (engine.find(&held) != null) {
                engine.frames.truncate(index);
                continue;
            }

            if (engine.begin(index)) |spent| {
                engine.frames.truncate(spent + 1);
                try engine.complete(.{ .before = before, .index = spent }, .refused);
                continue;
            }

            const result = dispatch(engine, &held);

            engine.budget.spent += engine.arena.used - before + work_step;
            engine.scratch_clear();

            const text = result catch |failure| switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => {
                    assert(engine.frames.count() > index + 1);

                    engine.arena.release(@max(before, engine.floor));
                    continue;
                },
                error.Unfit => {
                    engine.frames.truncate(index + 1);
                    try engine.complete(.{ .before = before, .index = index }, .refused);
                    continue;
                },
            };

            engine.frames.truncate(index + 1);
            try engine.complete(.{ .before = before, .index = index }, .{ .text = text });
        }

        if (!engine.frames.empty()) return error.Exhausted;

        return engine.find(query).?.text orelse error.Unfit;
    }

    fn scratch_clear(engine: *Engine) void {
        engine.items.clear();
        engine.links.clear();
        engine.lists.clear();
        engine.segments.clear();
        engine.uses.clear();

        assert(engine.items.empty());
    }
};

const capacity_min: u32 = 1 << 8;
const hash_prime: u64 = 0x9E37_79B9_7F4A_7C15;
const hash_seed: u64 = 0xCBF2_9CE4_8422_2325;
const none: u32 = std.math.maxInt(u32);
const share_kept: u32 = 16;
const step_count_max: u64 = 1 << 40;
const text_bytes_floor: u32 = 1 << 16;
const text_bytes_max: u32 = 1 << 30;
const work_per_byte: u64 = 1 << 13;
const work_size_floor: u64 = 1 << 8;
const work_step: u64 = 1 << 6;
const work_unlimited: u64 = std.math.maxInt(u64);

fn bucket_count(entry_count: u32) u32 {
    assert(entry_count > 0);
    assert(entry_count <= 1 << 30);

    const held = std.math.ceilPowerOfTwoAssert(u32, entry_count);

    assert(held >= entry_count);

    return held;
}

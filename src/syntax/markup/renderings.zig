const std = @import("std");
const assert = std.debug.assert;
const Bits = bits_module.Bits;
const Block = Blocks.Block;
const Blocks = @import("blocks.zig").Blocks;
const Construction = @import("construction.zig").Construction;
const Decisions = decisions_module.Decisions;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Failure = @import("failures.zig").Failure;
const Failures = @import("failures.zig").Failures;
const Guard = decisions_module.Guard;
const Kind = @import("kind.zig").Kind;
const Scope = scope_module.Scope;
const Sequence = terms_module.Sequence;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Term = terms_module.Term;
const Token = @import("token.zig").Token;
const Tokenizer = @import("tokenizer.zig").Tokenizer;
const Tree = @import("tree.zig").Tree;
const bits_module = @import("bits.zig");
const decisions_module = @import("decisions.zig");
const fragment = @import("fragment.zig");
const scan = @import("../../text.zig").scan;
const scope_module = @import("scope.zig");
const terms_module = @import("terms.zig");

pub const Input = struct {
    map: *const Blocks,
    source: []const u8,
    tokens: []const Token,
};

pub const Renderings = struct {
    changes: [change_count_max]Change,
    change_count: u32,
    construction: Construction,
    exceeded: bool,
    failures: Failures,
    frame_count: u32,
    frames: [frame_count_max]Frame,
    found: [found_count_max]Found,
    found_count: u32,
    map: *const Blocks,
    path: Guard,
    piece_count: u32,
    region: ?u32,
    scope: Scope,
    source: []const u8,
    tokenizer: Tokenizer,
    tokens: []const Token,
    truncated: bool,
    world: Guard,

    pub const Found = struct {
        diagnostic: Diagnostic,
        phase: Failure.Phase,
    };

    const Change = struct {
        block: u32,
        identity: u64,
        path: u64,
    };

    const Frame = struct {
        block: u32,
        entry: Guard,
        kind: enum { choice, hidden, layer, loop },
        key: u64,
        mark: Scope.Mark,
        pass_next: u32,
        passes: []const scope_module.Pass,
        ran: Guard,
        remaining: Guard,
        weight: u32,
    };

    const Arguments = struct {
        count: u32,
        identity: u64,
        varying: bool,
    };

    const Header = struct {
        iterable: ?[]const u8,
        names: Span,
        reversed: bool,
        variable_count: u32,
    };

    pub fn run(renderings: *Renderings, input: *const Input) void {
        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.tokens.len <= input.source.len);

        renderings.exceeded = false;
        renderings.found_count = 0;
        renderings.map = input.map;
        renderings.piece_count = 0;
        renderings.source = input.source;
        renderings.tokens = input.tokens;
        renderings.truncated = false;

        if (!input.map.is_extending) {
            const token_count: u32 = @intCast(input.tokens.len);

            renderings.region_settle(.{
                .range = .{ .end = token_count, .start = 0 },
                .region = null,
            });
        }

        if (!input.map.has_isolated) return;

        for (input.map.block_slice(), 0..) |*block, index| {
            if (!block.isolated) continue;

            const range: bits_module.Range = .{
                .end = block.close.?.token_start,
                .start = block.open.token_end,
            };

            if (renderings.reads_as_code(range)) continue;

            renderings.region_settle(.{ .range = range, .region = @intCast(index) });
        }
    }

    pub fn emit(renderings: *const Renderings, phase: Failure.Phase, tree: *Tree) Structure {
        assert(renderings.found_count <= found_count_max);
        assert(tree.count() > 0);

        const hidden = phase == .construction and renderings.map.is_partial;
        const count = if (hidden) 0 else renderings.found_count;

        for (renderings.found[0..count]) |*found| {
            if (found.phase != phase) continue;

            tree.push_diagnostic(found.diagnostic) catch |err| switch (err) {
                error.Truncated => return .{ .truncated = .diagnostics },
            };
        }

        if (renderings.exceeded) return .too_deep;
        if (renderings.truncated) return .{ .truncated = .diagnostics };
        return .complete;
    }

    fn region_settle(
        renderings: *Renderings,
        held: struct { range: bits_module.Range, region: ?u32 },
    ) void {
        assert(held.range.start <= held.range.end);
        if (held.region) |index| assert(index < renderings.map.block_slice().len);

        const range = held.range;
        const region = held.region;

        renderings.region_run(.{ .pinned = null, .range = range, .region = region });

        if (!renderings.scope.terms.values.decisions.exhausted) return;

        renderings.exceeded = true;

        for ([2]bool{ true, false }) |pinned| renderings.region_run(.{
            .pinned = pinned,
            .range = range,
            .region = region,
        });
    }

    fn region_run(
        renderings: *Renderings,
        held: struct { pinned: ?bool, range: bits_module.Range, region: ?u32 },
    ) void {
        assert(held.range.start <= held.range.end);
        assert(held.range.end <= renderings.tokens.len);
        if (held.region) |index| assert(index < renderings.map.block_slice().len);

        const decisions = &renderings.scope.terms.values.decisions;

        renderings.scope.reset(renderings.source);
        decisions.pinned = held.pinned;
        renderings.failures.reset(decisions);
        renderings.construction.reset(&renderings.failures, renderings.source);
        renderings.tokenizer.reset(&renderings.construction);
        renderings.change_count = 0;
        renderings.frame_count = 0;
        renderings.path = .always;

        const region = held.region;

        renderings.region = region;
        renderings.world = .always;

        if (region != null) renderings.scope.bind_unknown("block", 0);

        const range = held.range;
        var position = range.start;

        for (0..piece_count_max) |_| {
            if (position >= range.end) break;
            if (decisions.exhausted) break;

            position = renderings.step(.{ .end = range.end, .position = position });
            renderings.collect();
            renderings.piece_count += 1;

            if (renderings.piece_count >= piece_count_max) decisions.exhausted = true;
        }

        if (!decisions.exhausted) {
            assert(renderings.frame_count == 0);

            renderings.tokenizer.finish(.always);
            renderings.construction.finish(.always);
        }

        renderings.region_report();
    }

    fn region_report(renderings: *Renderings) void {
        const decisions = &renderings.scope.terms.values.decisions;
        const failures = &renderings.failures;
        const exhausted = decisions.exhausted;

        if (failures.truncated) renderings.truncated = true;

        decisions.revive();
        decisions.marking_begin();
        decisions.mark(renderings.world);
        failures.guards_mark();
        decisions.collect();
        renderings.world = decisions.forward(renderings.world);
        failures.guards_forward();

        const varying = renderings.scope.terms.values.varying_set();
        const verdict: Failures.Verdict = .{
            .varying = &varying,
            .world = if (decisions.pinned == null) renderings.world else .always,
        };

        for (failures.slice()) |*failure| {
            const reported = failures.is_reported(failure, &verdict);

            if (decisions.exhausted) break;
            if (!reported) continue;

            const repeated = decisions.pinned != null and renderings.is_found(failure);
            if (repeated) continue;

            if (renderings.found_count == found_count_max) {
                renderings.truncated = true;

                break;
            }

            renderings.found[renderings.found_count] = .{
                .diagnostic = failure.diagnostic,
                .phase = failure.phase,
            };
            renderings.found_count += 1;
        }

        if (exhausted) decisions.exhausted = true;
    }

    fn is_found(renderings: *const Renderings, failure: *const Failure) bool {
        assert(renderings.found_count <= found_count_max);

        for (renderings.found[0..renderings.found_count]) |*found| {
            if (found.diagnostic.kind != failure.diagnostic.kind) continue;
            if (found.diagnostic.span.offset == failure.diagnostic.span.offset) return true;
        }

        return false;
    }

    fn collect(renderings: *Renderings) void {
        const values = &renderings.scope.terms.values;
        const decisions = &values.decisions;

        if (decisions.exhausted) return;
        if (!decisions.crowded()) return;

        decisions.marking_begin();
        decisions.mark(renderings.path);
        decisions.mark(renderings.world);
        renderings.construction.guards_mark();
        renderings.failures.guards_mark();
        renderings.scope.guards_mark();
        renderings.tokenizer.guards_mark();
        values.guards_mark();

        for (renderings.frames[0..renderings.frame_count]) |*frame| {
            decisions.mark(frame.entry);
            decisions.mark(frame.ran);
            decisions.mark(frame.remaining);
        }

        decisions.collect();

        renderings.path = decisions.forward(renderings.path);
        renderings.world = decisions.forward(renderings.world);
        renderings.construction.guards_forward();
        renderings.failures.guards_forward();
        renderings.scope.guards_forward();
        renderings.tokenizer.guards_forward();
        values.guards_forward();

        for (renderings.frames[0..renderings.frame_count]) |*frame| {
            frame.entry = decisions.forward(frame.entry);
            frame.ran = decisions.forward(frame.ran);
            frame.remaining = decisions.forward(frame.remaining);
        }

        if (decisions.crowded()) decisions.exhausted = true;
    }

    fn step(renderings: *Renderings, bounds: struct { end: u32, position: u32 }) u32 {
        assert(bounds.position < bounds.end);
        assert(bounds.end <= renderings.tokens.len);

        const token = renderings.tokens[bounds.position];

        switch (token.kind) {
            .comment_open => {
                const stop = renderings.construct_end(bounds.position, .comment_close);
                const tag = renderings.tag_at(bounds.position) orelse return stop;

                return renderings.frame_step(.{
                    .offset = tag.span.offset,
                    .stop = stop,
                }) orelse stop;
            },
            .comment_text => return bounds.position + 1,
            .tag_open => return renderings.step_tag(bounds.position),
            .variable_open => {
                const stop = renderings.construct_end(bounds.position, .variable_close);

                renderings.dynamic(.{ .end = stop, .start = bounds.position });

                return stop;
            },
            else => {},
        }

        const stop = renderings.static_end(.{ .end = bounds.end, .position = bounds.position });
        const marked = bounds.position == 0 and
            std.mem.startsWith(u8, renderings.source, scan.byte_order_mark);

        const first = if (marked) @as(u32, scan.byte_order_mark.len) else token.offset;
        const last = renderings.tokens[stop - 1].end();
        const present = renderings.path.possible() and first < last;

        if (present) {
            renderings.tokenizer.run(&.{
                .end = last,
                .guard = renderings.path,
                .start = first,
                .touching = renderings.is_joined(stop),
            });
        }

        assert(stop > bounds.position);

        return stop;
    }

    fn reads_as_code(renderings: *const Renderings, range: bits_module.Range) bool {
        assert(range.start <= range.end);
        assert(range.end <= renderings.tokens.len);

        var position = range.start;
        var held: fragment.Reading = .undecided;

        for (range.start..range.end) |_| {
            if (position >= range.end) break;

            const start = position;

            position = switch (renderings.tokens[start].kind) {
                .comment_open => renderings.construct_end(start, .comment_close),
                .comment_text => start + 1,
                .tag_open => renderings.construct_end(start, .tag_close),
                .variable_open => renderings.construct_end(start, .variable_close),
                else => renderings.static_end(.{ .end = range.end, .position = start }),
            };

            const kind = renderings.tokens[start].kind;
            const constructs = kind == .comment_text or is_construct(kind);
            if (constructs) continue;

            const reading = fragment.reading(renderings.source, &.{
                .end = renderings.tokens[position - 1].end(),
                .joined = renderings.is_joined(position),
                .start = renderings.tokens[start].offset,
            });

            switch (reading) {
                .code => return true,
                .markup => return false,
                .masked => held = .masked,
                .undecided => {},
            }
        }

        return held == .masked;
    }

    fn static_end(renderings: *const Renderings, bounds: struct { end: u32, position: u32 }) u32 {
        assert(bounds.position < bounds.end);
        assert(bounds.end <= renderings.tokens.len);

        const from = bounds.position + 1;

        for (renderings.tokens[from..bounds.end], from..) |*token, index| {
            const constructs = token.kind == .comment_text or is_construct(token.kind);
            if (!constructs) continue;

            const held: u32 = @intCast(index);

            assert(held > bounds.position);

            return held;
        }

        return bounds.end;
    }

    fn is_joined(renderings: *const Renderings, position: u32) bool {
        assert(position > 0);
        assert(position <= renderings.tokens.len);

        if (position == renderings.tokens.len) return false;

        const token = &renderings.tokens[position];

        return is_construct(token.kind) and
            token.offset == renderings.tokens[position - 1].end();
    }

    fn construct_end(renderings: *const Renderings, start: u32, close: Kind) u32 {
        assert(is_construct(renderings.tokens[start].kind));

        for (renderings.tokens[start + 1 ..], start + 1..) |token, position| {
            if (token.kind != close) continue;

            const held: u32 = @intCast(position + 1);

            assert(held > start);

            return held;
        }

        const held: u32 = @intCast(renderings.tokens.len);

        assert(held > start);

        return held;
    }

    fn dynamic(renderings: *Renderings, range: bits_module.Range) void {
        assert(range.start < range.end);

        if (!renderings.path.possible()) return;

        const span: Span = .between(.{
            .start = renderings.tokens[range.start].offset,
            .stop = renderings.tokens[range.end - 1].end(),
        });

        renderings.tokenizer.dynamic(span, renderings.path);
    }

    fn step_tag(renderings: *Renderings, position: u32) u32 {
        assert(position < renderings.tokens.len);

        const stop = renderings.construct_end(position, .tag_close);
        const tag = renderings.tag_at(position) orelse {
            if (!bits_module.is_silent_tag(
                renderings.tokens,
                renderings.source,
                .{ .end = stop, .start = position },
            )) renderings.dynamic(.{ .end = stop, .start = position });

            return stop;
        };

        if (renderings.frame_step(.{ .offset = tag.span.offset, .stop = stop })) |next| return next;

        if (renderings.block_opened(&tag)) |index| {
            if (renderings.block_enter(.{ .index = index, .stop = stop })) |next| return next;
        }

        if (!renderings.path.possible()) return stop;

        renderings.tag_bind(&tag);

        if (renderings.is_paired(&tag)) return stop;
        if (bits_module.is_silent_tag(
            renderings.tokens,
            renderings.source,
            .{ .end = stop, .start = position },
        )) return stop;

        renderings.dynamic(.{ .end = stop, .start = position });

        return stop;
    }

    fn tag_at(renderings: *const Renderings, position: u32) ?Blocks.Tag {
        assert(position < renderings.tokens.len);

        const tags = renderings.map.tag_slice();
        const slot = std.sort.lowerBound(Blocks.Tag, tags, position, tag_order);

        if (slot == tags.len) return null;
        if (tags[slot].token_start != position) return null;
        return tags[slot];
    }

    fn frame_step(renderings: *Renderings, bounds: struct { offset: u32, stop: u32 }) ?u32 {
        if (renderings.frame_count == 0) return null;

        const block = &renderings.map.block_slice()[renderings.frame_top().block];

        assert(block.is_closed());

        if (bounds.offset == block.close.?.span.offset) return renderings.frame_close(bounds.stop);

        for (renderings.map.intermediates_of(block), 1..) |divider, part| {
            if (divider.span.offset != bounds.offset) continue;

            return renderings.frame_divide(.{ .part = @intCast(part), .stop = bounds.stop });
        }

        return null;
    }

    fn block_opened(renderings: *const Renderings, tag: *const Blocks.Tag) ?u32 {
        const blocks = renderings.map.block_slice();
        const slot = std.sort.lowerBound(Block, blocks, tag.span.offset, block_order);

        if (slot == blocks.len) return null;
        if (blocks[slot].span.offset != tag.span.offset) return null;
        if (!blocks[slot].is_closed()) return null;

        const held: u32 = @intCast(slot);

        assert(held < blocks.len);

        return held;
    }

    fn is_paired(renderings: *const Renderings, tag: *const Blocks.Tag) bool {
        if (renderings.block_opened(tag) != null) return true;

        const name = tag.name(renderings.tokens, renderings.source);

        return std.mem.startsWith(u8, name, "end");
    }

    fn block_enter(renderings: *Renderings, bounds: struct { index: u32, stop: u32 }) ?u32 {
        assert(bounds.index < renderings.map.block_slice().len);

        const block = &renderings.map.block_slice()[bounds.index];
        const close = block.close orelse unreachable;

        assert(block.is_closed());

        if (block.isolated) {
            if (renderings.region != bounds.index) return close.token_end;
        }

        const name = block.open.name(renderings.tokens, renderings.source);
        const hidden = translation_captured(renderings, block, name);

        if (hidden) {
            renderings.frame_push(bounds.index, .hidden);
            renderings.path = .never;

            return close.token_start;
        }

        if (block.repetition == .repeated) {
            if (!renderings.path.possible()) return renderings.block_skip(block);

            renderings.frame_push(bounds.index, .loop);
            renderings.loop_open();

            return renderings.loop_next(bounds.stop);
        }

        if (block.is_branching()) {
            if (!renderings.path.possible()) return renderings.block_skip(block);

            renderings.frame_push(bounds.index, .choice);

            return renderings.choice_part(.{ .part = 0, .stop = bounds.stop });
        }

        const layered = std.mem.eql(u8, name, "with") or std.mem.eql(u8, name, "block");

        if (!layered) return null;
        if (!renderings.path.possible()) return renderings.block_skip(block);

        renderings.frame_push(bounds.index, .layer);

        if (std.mem.eql(u8, name, "block")) {
            renderings.scope.bind_unknown("block", block.span.offset);
        } else {
            renderings.with_bind(&block.open);
        }

        return bounds.stop;
    }

    fn block_skip(renderings: *const Renderings, block: *const Block) u32 {
        assert(!renderings.path.possible());

        return block.close.?.token_end;
    }

    fn frame_push(
        renderings: *Renderings,
        index: u32,
        kind: @FieldType(Frame, "kind"),
    ) void {
        assert(index < renderings.map.block_slice().len);

        if (renderings.frame_count == frame_count_max) {
            renderings.frame_count -= 1;
            renderings.scope.terms.values.decisions.exhausted = true;
        }

        const weight = if (renderings.frame_count > 0)
            renderings.frames[renderings.frame_count - 1].weight
        else
            1;

        renderings.frames[renderings.frame_count] = .{
            .block = index,
            .entry = renderings.path,
            .key = 0,
            .kind = kind,
            .mark = renderings.scope.mark(),
            .pass_next = 0,
            .passes = &.{},
            .ran = .never,
            .remaining = renderings.path,
            .weight = weight,
        };
        renderings.frame_count += 1;
    }

    fn frame_top(renderings: *Renderings) *Frame {
        assert(renderings.frame_count > 0);
        assert(renderings.frame_count <= frame_count_max);

        return &renderings.frames[renderings.frame_count - 1];
    }

    fn frame_close(renderings: *Renderings, stop: u32) u32 {
        const frame = renderings.frame_top();
        const block = &renderings.map.block_slice()[frame.block];
        const site = block.span.offset;

        switch (frame.kind) {
            .choice => {
                renderings.scope.part_end(&frame.mark);
                renderings.scope.parts_merge(&frame.mark, site);
            },
            .hidden => {},
            .layer => renderings.scope.layer_end(&frame.mark, site),
            .loop => {
                const next = renderings.loop_next(block.open.token_end);

                if (renderings.path.possible()) return next;

                renderings.loop_close(frame);
            },
        }

        renderings.path = frame.entry;

        const captured = frame.kind == .hidden;

        renderings.frame_count -= 1;

        if (captured) renderings.translation_bind(block);

        return stop;
    }

    fn frame_divide(renderings: *Renderings, bounds: struct { part: u32, stop: u32 }) u32 {
        const frame = renderings.frame_top();
        const block = &renderings.map.block_slice()[frame.block];

        assert(bounds.part > 0);
        assert(bounds.part <= block.intermediate_count);

        if (frame.kind == .loop) {
            const next = renderings.loop_next(block.open.token_end);

            if (renderings.path.possible()) return next;

            const decisions = &renderings.scope.terms.values.decisions;

            renderings.loop_close(frame);
            frame.kind = .choice;
            frame.mark = renderings.scope.mark();
            renderings.path = decisions.except(.{ .drop = frame.ran, .of = frame.entry });

            if (!renderings.path.possible()) return block.close.?.token_start;

            return bounds.stop;
        }

        renderings.scope.part_end(&frame.mark);

        return renderings.choice_part(.{ .part = bounds.part, .stop = bounds.stop });
    }

    fn choice_part(renderings: *Renderings, bounds: struct { part: u32, stop: u32 }) u32 {
        const frame = renderings.frame_top();
        const block = &renderings.map.block_slice()[frame.block];
        const decisions = &renderings.scope.terms.values.decisions;

        assert(frame.kind == .choice);
        assert(bounds.part <= block.intermediate_count);

        const intermediates = renderings.map.intermediates_of(block);
        const tag = if (bounds.part == 0) &block.open else &intermediates[bounds.part - 1];

        renderings.path = frame.remaining;

        const condition = renderings.part_condition(block, tag, bounds.part);
        const taken = decisions.both(.{ frame.remaining, condition });

        if (renderings.scope.in_loop()) {
            renderings.failures.turn(&.{
                .block = frame.block,
                .missed = decisions.except(.{ .drop = taken, .of = frame.entry }),
                .part = bounds.part,
                .taken = taken,
            });
        }

        frame.remaining = decisions.except(.{ .drop = taken, .of = frame.remaining });
        renderings.path = taken;

        if (taken.possible()) return bounds.stop;
        if (bounds.part < block.intermediate_count) return intermediates[bounds.part].token_start;
        return block.close.?.token_start;
    }

    fn part_condition(
        renderings: *Renderings,
        block: *const Block,
        tag: *const Blocks.Tag,
        part: u32,
    ) Guard {
        assert(part <= block.intermediate_count);

        const opening = block.open.name(renderings.tokens, renderings.source);

        if (std.mem.eql(u8, opening, "if")) {
            const name = tag.name(renderings.tokens, renderings.source);
            if (std.mem.eql(u8, name, "else")) return .always;
            return renderings.scope.condition(tag.condition(renderings.tokens, renderings.source));
        }

        if (block.repetition == .changed) {
            if (part > 0) return .always;
            return renderings.change_condition(block);
        }

        const optional = block.repetition == .optional and !block.exhaustive;
        const final = part == block.intermediate_count and !optional;
        if (final) return .always;

        const frame = renderings.frame_top();
        const arguments = renderings.arguments_reference(&block.open);

        frame.key = terms_module.joined(.{ .seed = arguments.identity, .value = part });

        return renderings.scope.terms.atom(frame.key, arguments.varying);
    }

    fn arguments_reference(renderings: *Renderings, tag: *const Blocks.Tag) Arguments {
        const source = renderings.source;
        const span = tag.condition(renderings.tokens, source);
        var bits: Bits = .init(source, span, .smart);
        var held: Arguments = .{
            .count = 0,
            .identity = terms_module.fold(30, tag.name(renderings.tokens, source)),
            .varying = false,
        };

        for (0..span.length + 1) |_| {
            const bit = bits.next() orelse break;
            const text = bit.text(source);
            const keyword = std.mem.findScalar(u8, text, '=');
            const value = if (keyword) |equals| text[equals + 1 ..] else text;
            const term = renderings.scope.expression(value);

            held.count += 1;

            held.identity = terms_module.joined(.{
                .seed = held.identity,
                .value = term.identity(),
            });

            held.varying = held.varying or term.is_varying();
        }

        return held;
    }

    fn change_condition(renderings: *Renderings, block: *const Block) Guard {
        const scope = &renderings.scope;

        if (!scope.in_loop()) return .always;

        const loop = &scope.loops[scope.loop_count - 1];
        const arguments = renderings.arguments_reference(&block.open);
        const index = renderings.frame_top().block;

        const earlier = for (renderings.changes[0..renderings.change_count]) |*change| {
            if (change.block != index) continue;
            if (change.path == loop.path) break change;
        } else null;

        const same = if (earlier) |change| change.identity == arguments.identity else false;

        if (earlier) |change| {
            change.identity = arguments.identity;
        } else {
            const slot = renderings.change_count % change_count_max;

            renderings.changes[slot] = .{
                .block = index,
                .identity = arguments.identity,
                .path = loop.path,
            };
            renderings.change_count = @min(renderings.change_count + 1, change_count_max);
        }

        if (loop.pass == .first) return .always;

        const repeated = same and arguments.count > 0;
        if (repeated) return .never;

        const key = terms_module.joined(.{
            .seed = arguments.identity,
            .value = block.span.offset,
        });

        return scope.terms.atom(terms_module.joined(.{ .seed = key, .value = scope.path() }), true);
    }

    fn loop_open(renderings: *Renderings) void {
        const frame = renderings.frame_top();
        const block = &renderings.map.block_slice()[frame.block];
        const scope = &renderings.scope;

        assert(frame.kind == .loop);

        const header = renderings.loop_header(block);
        const site = block.span.offset;
        const term = if (header.iterable) |text|
            scope.expression(text)
        else
            Term.of(scope.unknown("iterable", site));
        const sequence = scope.terms.sequence_of(&term);
        const position = scope.loop_push(&sequence, site) orelse return;

        scope.bind("forloop", .{ .loop = position });

        frame.passes = loop_passes(.{ .height = block.loop_height, .weight = frame.weight });

        frame.weight *= @intCast(frame.passes.len);

        if (frame.passes.len == loop_passes_all.len) return;

        const decisions = &scope.terms.values.decisions;
        const unseen = scope.loop_enter(if (frame.passes.len == 1) .last else .middle);
        const skipped = decisions.both(.{ frame.entry, unseen });

        renderings.world = decisions.except(.{ .drop = skipped, .of = renderings.world });
    }

    fn loop_next(renderings: *Renderings, body: u32) u32 {
        const frame = renderings.frame_top();
        const scope = &renderings.scope;
        const decisions = &scope.terms.values.decisions;
        const block = &renderings.map.block_slice()[frame.block];
        const header = renderings.loop_header(block);

        assert(frame.kind == .loop);

        for (frame.pass_next..frame.passes.len) |index| {
            frame.pass_next = @intCast(index + 1);

            if (decisions.exhausted) break;

            const relayered = index > 0 and header.variable_count > 1;

            if (relayered) {
                scope.layer_end(&frame.mark, block.span.offset);
                scope.bind("forloop", .{ .loop = @intCast(scope.loop_count - 1) });
            }

            const pass = frame.passes[index];
            const reached = decisions.both(.{ frame.entry, scope.loop_enter(pass) });

            if (scope.loop_count > 1) {
                renderings.failures.turn(&.{
                    .block = frame.block,
                    .missed = decisions.except(.{ .drop = reached, .of = frame.entry }),
                    .part = part_pass_first + @backingInt(pass),
                    .taken = reached,
                });
            }

            frame.ran = decisions.either(.{ frame.ran, reached });
            renderings.path = reached;

            if (!reached.possible()) continue;

            renderings.loop_bind(&header);

            return body;
        }

        renderings.path = .never;

        if (block.intermediate_count > 0) {
            return renderings.map.intermediates_of(block)[0].token_start;
        }

        return block.close.?.token_start;
    }

    fn loop_close(renderings: *Renderings, frame: *const Frame) void {
        const block = &renderings.map.block_slice()[frame.block];

        assert(frame.kind == .loop);

        if (renderings.scope.terms.values.decisions.exhausted) return;

        renderings.scope.loop_pop();
        renderings.scope.layer_end(&frame.mark, block.span.offset);
        renderings.construction.compact();
    }

    fn loop_header(renderings: *const Renderings, block: *const Block) Header {
        const source = renderings.source;
        const span = block.open.condition(renderings.tokens, source);
        var bits: Bits = .init(source, span, .smart);
        var held: Header = .{
            .iterable = null,
            .names = .empty,
            .reversed = false,
            .variable_count = 0,
        };

        for (0..span.length + 1) |_| {
            const bit = bits.next() orelse break;

            if (!std.mem.eql(u8, bit.text(source), "in")) continue;

            const iterable = bits.next() orelse break;

            held.iterable = iterable.text(source);
            held.names = .between(.{ .start = span.offset, .stop = bit.offset });

            if (bits.next()) |last| held.reversed = std.mem.eql(u8, last.text(source), "reversed");

            break;
        }

        var names = std.mem.tokenizeAny(u8, held.names.text(source), ", \t\r\n");

        for (0..held.names.length) |_| {
            if (names.next() == null) break;

            held.variable_count += 1;
        }

        return held;
    }

    fn loop_bind(renderings: *Renderings, header: *const Header) void {
        const scope = &renderings.scope;
        const item = scope.loop_item(header.reversed);
        var names = std.mem.tokenizeAny(u8, header.names.text(renderings.source), ", \t\r\n");

        assert(scope.loop_count > 0);

        if (header.variable_count == 1) {
            const name = names.next() orelse unreachable;

            return scope.bind(name, item);
        }

        for (0..header.variable_count) |index| {
            const name = names.next() orelse break;

            if (index < digits.len) {
                scope.bind(name, scope.terms.segment(&item, digits[index..][0..1]));
            } else {
                scope.bind_unknown(name, renderings.frame_top().block);
            }
        }
    }

    fn with_bind(renderings: *Renderings, tag: *const Blocks.Tag) void {
        const source = renderings.source;
        const span = tag.condition(renderings.tokens, source);
        const scope = &renderings.scope;
        var bits: Bits = .init(source, span, .smart);
        var pending: [with_count_max]struct { name: []const u8, term: Term } = undefined;
        var count: u32 = 0;
        var earlier: ?[]const u8 = null;

        for (0..span.length + 1) |_| {
            if (count == with_count_max) break;

            const text = (bits.next() orelse break).text(source);

            if (std.mem.eql(u8, text, "as")) {
                const name = bits.next() orelse break;
                const value = earlier orelse break;

                pending[count] = .{ .name = name.text(source), .term = scope.expression(value) };
                count += 1;

                break;
            }

            earlier = text;

            const equals = std.mem.findScalar(u8, text, '=') orelse continue;

            if (equals == 0) continue;
            if (std.mem.findAny(u8, text[0..equals], "\"'|:.") != null) continue;

            pending[count] = .{
                .name = text[0..equals],
                .term = scope.expression(text[equals + 1 ..]),
            };
            count += 1;
        }

        for (pending[0..count]) |*held| scope.bind(held.name, held.term);
    }

    fn tag_bind(renderings: *Renderings, tag: *const Blocks.Tag) void {
        const source = renderings.source;
        const span = tag.condition(renderings.tokens, source);
        const scope = &renderings.scope;
        const name = tag.name(renderings.tokens, source);
        const site = tag.span.offset;
        const cycles = std.mem.eql(u8, name, "cycle");
        var bits: Bits = .init(source, span, .smart);
        var first: ?[]const u8 = null;
        var previous: []const u8 = "";
        var count: u32 = 0;
        var target: ?[]const u8 = null;

        for (0..span.length + 1) |_| {
            const text = (bits.next() orelse break).text(source);

            if (std.mem.eql(u8, previous, "as")) target = text;
            if (count == 0) first = text;

            count += 1;
            previous = text;
        }

        if (cycles) {
            const named = if (count == 1) first else target;
            const held = named orelse return;
            const unnamed = held.len == 0 or count == 1 and !scope.is_bound(held);
            if (unnamed) return;

            var reference = scope.unknown(held, site);

            reference.varying = true;

            return scope.bind_upward(held, .of(reference));
        }

        const held = target orelse return;

        if (!is_word(held)) return;

        if (std.mem.eql(u8, name, "firstof")) return renderings.firstof_bind(tag, held);

        if (std.mem.eql(u8, name, "regroup")) {
            const list = scope.expression(first.?);
            const arguments = renderings.arguments_reference(tag);

            return scope.bind(held, .{ .sequence = .{
                .extent = .{
                    .identity = arguments.identity,
                    .link = .{ .truth = scope.terms.truthy(&list) },
                    .varying = list.is_varying(),
                },
                .itself = .{ .identity = arguments.identity, .varying = list.is_varying() },
                .nature = .grouped,
            } });
        }

        scope.bind_unknown(held, site);
    }

    fn firstof_bind(renderings: *Renderings, tag: *const Blocks.Tag, name: []const u8) void {
        assert(name.len <= renderings.source.len);

        const source = renderings.source;
        const span = tag.condition(renderings.tokens, source);
        const scope = &renderings.scope;
        const decisions = &scope.terms.values.decisions;
        const arguments = renderings.arguments_reference(tag);
        var bits: Bits = .init(source, span, .smart);
        var truth: Guard = .never;

        for (0..span.length + 1) |_| {
            const text = (bits.next() orelse break).text(source);

            if (std.mem.eql(u8, text, "as")) break;

            const term = scope.expression(text);

            truth = decisions.either(.{ truth, scope.terms.truthy(&term) });
        }

        scope.bind(
            name,
            .of(.{
                .identity = arguments.identity,
                .link = .{ .truth = truth },
                .varying = arguments.varying,
            }),
        );
    }

    fn translation_name(renderings: *const Renderings, block: *const Block) ?[]const u8 {
        const source = renderings.source;
        const span = block.open.condition(renderings.tokens, source);
        var bits: Bits = .init(source, span, .smart);

        for (0..span.length + 1) |_| {
            const bit = bits.next() orelse break;

            if (!std.mem.eql(u8, bit.text(source), "asvar")) continue;

            const name = bits.next() orelse break;

            return name.text(source);
        }

        return null;
    }

    fn translation_bind(renderings: *Renderings, block: *const Block) void {
        if (!renderings.path.possible()) return;

        const name = renderings.translation_name(block) orelse return;

        assert(name.len > 0);

        renderings.scope.bind_unknown(name, block.span.offset);
    }
};

const change_count_max: u32 = 1 << 8;
const found_count_max: u32 = 1 << 13;
const digits = "0123456789";
const frame_count_max: u32 = 1 << 8;
const loop_passes_all = std.enums.values(scope_module.Pass);
const loop_weight_max: u32 = 243;
const part_pass_first: u32 = 1 << 19;
const piece_count_max: u32 = 1 << 20;
const with_count_max: u32 = 1 << 6;

pub fn diagnose(
    gpa: std.mem.Allocator,
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
) !void {
    assert(source.len <= std.math.maxInt(u32));

    var map: Blocks = try .init(gpa, 1);
    defer map.deinit(gpa);

    const renderings = try gpa.create(Renderings);
    defer gpa.destroy(renderings);

    renderings.run(&.{ .map = &map, .source = source, .tokens = tokens });

    const outcome = renderings.emit(.construction, tree);

    if (outcome == .truncated) return error.Truncated;
    if (outcome != .complete) return error.DepthExceeded;
}

fn block_order(offset: u32, block: Block) std.math.Order {
    return std.math.order(offset, block.span.offset);
}

fn is_construct(kind: Kind) bool {
    return kind == .comment_open or kind == .tag_open or kind == .variable_open;
}

fn is_word(text: []const u8) bool {
    if (text.len == 0) return false;

    for (text) |byte| {
        const word = std.ascii.isAlphanumeric(byte) or byte == '_' or byte >= 0x80;

        if (!word) return false;
    }

    return true;
}

fn loop_passes(options: struct { height: u32, weight: u32 }) []const scope_module.Pass {
    assert(options.weight > 0);
    assert(options.height <= std.math.maxInt(u8));

    var all = options.weight;
    var ends = options.weight;

    for (0..@min(options.height, 8) + 1) |_| {
        all *= 3;
        ends *= 2;
    }

    if (all <= loop_weight_max) return loop_passes_all;
    if (ends <= loop_weight_max) return &.{ .first, .last };
    return &.{.first};
}

fn tag_order(position: u32, tag: Blocks.Tag) std.math.Order {
    return std.math.order(position, tag.token_start);
}

fn translation_captured(
    renderings: *const Renderings,
    block: *const Block,
    name: []const u8,
) bool {
    const translation = std.mem.eql(u8, name, "blocktranslate") or
        std.mem.eql(u8, name, "blocktrans");

    if (!translation) return false;
    return renderings.translation_name(block) != null;
}

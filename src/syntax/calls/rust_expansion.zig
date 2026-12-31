const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const calls_module = @import("../calls.zig");
const child_count_max = @import("../view.zig").child_count_max;
const rust = @import("rust.zig");
const scan = @import("../../text.zig").scan;
const stream = @import("../stream.zig");

const Argument = union(enum) {
    absent,
    omitted,
    passed: Written,
};

const Comparison = struct {
    caller: u32,
    fit: Fit,
    front: *const Front,
    header: Cursor,
    resolves: bool,
    wanted: Cursor,

    fn advance(comparison: *Comparison) bool {
        assert(comparison.fit != .differs);
        assert(!comparison.header.is_done());
        assert(!comparison.wanted.is_done());

        const source = comparison.front.source;
        const header = comparison.header.token().text(source);
        const wanted = comparison.wanted.token().text(source);
        const alike = std.mem.eql(u8, header, wanted);
        const divides = comparison.header.divides() or comparison.wanted.divides();
        const omits = divides and !alike;

        if (omits) {
            comparison.lower(.open);
            return false;
        }

        const qualified = scan.word_in(&pointer_qualifiers, header) or
            scan.word_in(&pointer_qualifiers, wanted);
        const clashes = qualified and !alike;

        if (clashes) {
            comparison.lower(.differs);
            return false;
        }

        switch (comparison.meanings_fit()) {
            .same => {},
            .differs => {
                comparison.lower(.differs);
                return false;
            },
            .fits, .open => |fit| {
                comparison.lower(fit);
                comparison.header.type_pass();
                comparison.wanted.type_pass();
                return true;
            },
        }

        const named = comparison.resolves and is_segment(comparison.header.token(), source);
        const compares = named or !alike;

        if (compares) {
            comparison.header.qualifiers_pass(source);
            comparison.wanted.qualifiers_pass(source);

            const names: Names = .{
                .header = comparison.header.token(),
                .wanted = comparison.wanted.token(),
            };

            comparison.lower(names.fit_of(comparison.front));
        }

        comparison.header.index += 1;
        comparison.wanted.index += 1;

        return comparison.fit != .differs;
    }

    fn lower(comparison: *Comparison, fit: Fit) void {
        assert(comparison.fit != .differs);

        const lowers = @backingInt(fit) < @backingInt(comparison.fit);
        if (lowers) comparison.fit = fit;

        assert(@backingInt(comparison.fit) <= @backingInt(fit));
    }

    fn meanings_fit(comparison: *const Comparison) Fit {
        assert(!comparison.header.is_done());
        assert(!comparison.wanted.is_done());

        const front = comparison.front;
        const header: Meaning = .of(front, &comparison.header);
        const wanted: Meaning = .of(front, &comparison.wanted);

        return switch (header) {
            .fixed => switch (wanted) {
                .fixed => .same,
                .open, .value => .open,
                .parameter => |held| if (is_around(front, .{
                    .caller = comparison.caller,
                    .parameter = held,
                }))
                    .differs
                else
                    .open,
            },
            .open => .open,
            .parameter => |parameter| switch (wanted) {
                .fixed, .open, .value => .fits,
                .parameter => |held| if (held == parameter) .same else .fits,
            },
            .value => |value| switch (wanted) {
                .fixed, .open, .parameter => .open,
                .value => |held| if (held == value) .same else .open,
            },
        };
    }

    fn run(comparison: *Comparison) Fit {
        assert(comparison.fit == .same);
        assert(comparison.front.language == .rust);

        for (0..tokens_max * 2) |_| {
            if (comparison.header.is_done()) {
                if (!comparison.wanted.is_done()) comparison.lower(.open);
                break;
            }

            if (comparison.wanted.is_done()) {
                comparison.lower(.open);
                break;
            }

            if (!comparison.advance()) break;
        }

        return comparison.fit;
    }
};

const Context = struct {
    applied: Span,
    definition: u32,
    outer: u32,
};

const Contexts = struct {
    count: u32,
    held: [contexts_max]Context,

    const empty: Contexts = .{ .count = 0, .held = undefined };

    fn argument_of(contexts: *const Contexts, front: *const Front, written: Written) Argument {
        assert(written.context <= contexts.count);
        assert(written.span.end() <= front.source.len);

        if (written.context == 0) return .absent;

        const context = &contexts.held[written.context - 1];
        const parameter = Parameter.of(front, written.span) orelse return .absent;
        if (parameter.definition != context.definition) return .absent;

        if (argument_at(front, context.applied, parameter.position)) |span| {
            return .{ .passed = .{ .context = context.outer, .span = span } };
        }

        const span = parameter.default orelse return .omitted;
        if (is_inferred(front, context.applied)) return .omitted;
        return .{ .passed = .{ .context = written.context, .span = span } };
    }

    fn enter(contexts: *Contexts, front: *const Front, spelled: Spelled) u32 {
        assert(contexts.count == 0);
        assert(spelled.span.end() <= front.source.len);

        var current = spelled.applied orelse return 0;

        for (0..contexts_max) |_| {
            const head = rust.head_of(front, current) orelse break;
            const alias = rust.alias_of(front, head);
            const definition = alias orelse rust.declared_type_of(front, head) orelse break;

            contexts.push(.{
                .applied = current,
                .definition = definition.index(),
                .outer = contexts.count,
            });

            if (definition.span().contains(spelled.span.offset)) return contexts.count;
            if (alias == null) break;

            current = rust.type_span_of(definition) orelse break;
        }

        contexts.count = 0;

        return 0;
    }

    fn full(contexts: *const Contexts) bool {
        assert(contexts.count <= contexts_max);

        return contexts.count == contexts_max;
    }

    fn names_parameter(contexts: *const Contexts, front: *const Front, written: Written) bool {
        assert(written.context <= contexts.count);
        assert(written.span.end() <= front.source.len);

        if (written.context == 0) return false;

        const definition = contexts.held[written.context - 1].definition;

        for (rust.tokens_in(front, written.span)) |token| {
            if (token.kind != .identifier) continue;

            const parameter = Parameter.of(front, token.span()) orelse continue;
            if (parameter.definition == definition) return true;
        }

        return false;
    }

    fn push(contexts: *Contexts, context: Context) void {
        assert(contexts.count < contexts_max);
        assert(context.outer <= contexts.count);

        contexts.held[contexts.count] = context;
        contexts.count += 1;
    }
};

const Cursor = struct {
    index: u32 = 0,
    tokens: []const Token,

    fn divides(cursor: *const Cursor) bool {
        assert(!cursor.is_done());
        assert(cursor.tokens.len <= tokens_max);

        const held = cursor.token();
        if (held.is_punctuation(.less)) return cursor.follows_name();
        return held.is_punctuation(.comma) or held.is_punctuation(.greater);
    }

    fn follows_name(cursor: *const Cursor) bool {
        assert(!cursor.is_done());
        assert(cursor.tokens.len <= tokens_max);

        if (cursor.index == 0) return false;
        return cursor.tokens[cursor.index - 1].kind == .identifier;
    }

    fn is_done(cursor: *const Cursor) bool {
        assert(cursor.tokens.len <= tokens_max);
        assert(cursor.index <= cursor.tokens.len);

        return cursor.index == cursor.tokens.len;
    }

    fn leads_a_path(cursor: *const Cursor, source: []const u8) bool {
        assert(!cursor.is_done());
        assert(cursor.token().end() <= source.len);

        const next = cursor.index + 1;
        if (next == cursor.tokens.len) return false;
        return std.mem.eql(u8, cursor.tokens[next].text(source), "::");
    }

    fn qualifiers_pass(cursor: *Cursor, source: []const u8) void {
        assert(!cursor.is_done());
        assert(cursor.token().end() <= source.len);

        for (0..cursor.tokens.len) |_| {
            const rooted = std.mem.eql(u8, cursor.token().text(source), "::");
            const separator = if (rooted) cursor.index else cursor.index + 1;
            if (separator + 1 >= cursor.tokens.len) return;
            if (!is_segment(cursor.tokens[separator + 1], source)) return;
            if (!std.mem.eql(u8, cursor.tokens[separator].text(source), "::")) return;

            cursor.index = separator + 1;
        }
    }

    fn token(cursor: *const Cursor) Token {
        assert(cursor.index < cursor.tokens.len);
        assert(cursor.tokens.len <= tokens_max);

        return cursor.tokens[cursor.index];
    }

    fn type_pass(cursor: *Cursor) void {
        assert(!cursor.is_done());
        assert(cursor.tokens.len <= tokens_max);

        var depth: calls_module.RustDepth = .{};

        for (cursor.tokens[cursor.index..]) |held| {
            const closes = held.is_punctuation(.greater) or held.closes_a_group();
            const separates = held.is_punctuation(.comma) or held.is_punctuation(.semicolon);
            const ends = depth.is_zero() and (closes or separates);
            if (ends) return;

            depth.step(held);
            cursor.index += 1;
        }
    }
};

const Expansion = struct {
    contexts: Contexts,
    count: u32,
    depth: u32,
    frames: [frames_max]Frame,
    front: *const Front,
    held: [tokens_max]Token,

    fn descend(expansion: *Expansion, frame: *Frame) bool {
        const front = expansion.front;
        const tokens = front.tokens();

        assert(frame.index < frame.stop);
        assert(frame.stop <= tokens.len);

        if (expansion.depth == expansion.frames.len) return false;

        const name = tokens[frame.index].span();
        const projects = frame.leads_a_path(front);

        if (std.mem.eql(u8, name.text(front.source), "Self")) {
            if (projects) return false;

            const header = rust.header_span_around(front, name) orelse return false;
            if (header.contains(name.offset)) return false;

            frame.index += 1;
            expansion.enter(.{ .context = 0, .span = header });

            return true;
        }

        if (!is_segment(tokens[frame.index], front.source)) return false;

        const written: Written = .{ .context = frame.context, .span = name };

        switch (expansion.contexts.argument_of(front, written)) {
            .absent => {},
            .omitted => return false,
            .passed => |passed| {
                if (projects) return false;

                frame.index += 1;
                expansion.enter(passed);

                return true;
            },
        }

        if (expansion.contexts.full()) return false;

        const last = path_last_at(front, frame);
        const definition = rust.alias_of(front, tokens[last].span()) orelse return false;
        const inner = rust.type_span_of(definition) orelse return false;
        const stop = application_stop(front, .{ .last = last, .stop = frame.stop });

        expansion.contexts.push(.{
            .applied = .between(.{ .start = name.offset, .stop = tokens[stop - 1].end() }),
            .definition = definition.index(),
            .outer = frame.context,
        });
        frame.index = stop;
        expansion.enter(.{ .context = expansion.contexts.count, .span = inner });

        return true;
    }

    fn elide(expansion: *const Expansion, frame: *Frame) bool {
        const front = expansion.front;
        const tokens = front.tokens()[frame.index..frame.stop];

        assert(tokens.len > 0);
        assert(expansion.depth > 0);

        if (tokens.len == 1) return false;

        const text = tokens[0].text(front.source);

        if (std.mem.eql(u8, text, "'")) {
            const separated = tokens.len > 2 and tokens[2].is_punctuation(.comma);

            frame.index += if (separated) 3 else 2;

            return true;
        }

        const typed = std.mem.eql(u8, tokens[1].text(front.source), ":");
        const named = typed and tokens[0].kind == .identifier;

        if (named) {
            frame.index += 2;

            return true;
        }

        if (!std.mem.eql(u8, text, "::")) return false;
        if (!tokens[1].is_punctuation(.less)) return false;

        frame.index += 1;

        return true;
    }

    fn enter(expansion: *Expansion, written: Written) void {
        const front = expansion.front;

        assert(expansion.depth < expansion.frames.len);
        assert(written.context <= expansion.contexts.count);

        const tokens = front.tokens();
        const start = stream.index_starting_from(Token, tokens, written.span.offset);
        const stop = stream.index_starting_from(Token, tokens, written.span.end());

        assert(start <= stop);

        expansion.frames[expansion.depth] = .{
            .context = written.context,
            .index = @intCast(start),
            .stop = @intCast(stop),
        };
        expansion.depth += 1;
    }

    fn expand(expansion: *Expansion, front: *const Front, spelled: Spelled) []const Token {
        assert(front.language == .rust);
        assert(spelled.span.end() <= front.source.len);

        expansion.contexts = .empty;
        expansion.count = 0;
        expansion.depth = 0;
        expansion.front = front;

        const context = expansion.contexts.enter(front, spelled);

        expansion.enter(.{ .context = context, .span = spelled.span });

        for (0..steps_max) |_| {
            if (expansion.depth == 0) return expansion.held[0..expansion.count];

            const frame = &expansion.frames[expansion.depth - 1];

            if (frame.index == frame.stop) {
                expansion.depth -= 1;
                continue;
            }

            if (expansion.elide(frame)) continue;
            if (expansion.descend(frame)) continue;
            if (expansion.count == expansion.held.len) return &.{};

            expansion.held[expansion.count] = front.tokens()[frame.index];
            expansion.count += 1;
            frame.index += 1;
        }

        return &.{};
    }
};

pub const Fit = enum(u8) {
    differs,
    open,
    fits,
    same,

    pub fn applies(fit: Fit) bool {
        const result = fit == .fits or fit == .same;

        if (fit == .differs) assert(!result);
        if (fit == .same) assert(result);

        return result;
    }

    pub fn order(left: *const Fit, right: Fit) std.math.Order {
        const limit = @backingInt(Fit.fits);

        assert(limit < @backingInt(Fit.same));

        return std.math.order(@min(@backingInt(left.*), limit), @min(@backingInt(right), limit));
    }
};

const Frame = struct {
    context: u32,
    index: u32,
    stop: u32,

    fn leads_a_path(frame: *const Frame, front: *const Front) bool {
        assert(frame.index < frame.stop);
        assert(front.language == .rust);

        const next = frame.index + 1;
        if (next == frame.stop) return false;
        return std.mem.eql(u8, front.tokens()[next].text(front.source), "::");
    }
};

const Meaning = union(enum) {
    fixed,
    open,
    parameter: u32,
    value: u32,

    fn of(front: *const Front, cursor: *const Cursor) Meaning {
        assert(front.language == .rust);
        assert(!cursor.is_done());

        const token = cursor.token();
        if (token.kind == .block_start) return .open;
        if (token.is_punctuation(.less)) return if (cursor.follows_name()) .fixed else .open;
        if (scan.word_in(&.{ "Self", "_" }, token.text(front.source))) return .open;
        if (token.kind != .identifier) return .fixed;

        const bound = calls_module.declaring_view_of(front, token.span()) orelse return .fixed;

        switch (bound.declaring.rust.kind()) {
            .const_param, .type_param => {},
            .item_const, .item_type => return .{ .value = bound.declaring.index() },
            else => return .fixed,
        }

        if (cursor.leads_a_path(front.source)) return .open;
        if (Parameter.of(front, token.span()) != null) return .open;
        return .{ .parameter = bound.declaring.index() };
    }
};

const Names = struct {
    header: Token,
    wanted: Token,

    fn fit_of(names: *const Names, front: *const Front) Fit {
        assert(names.header.end() <= front.source.len);
        assert(names.wanted.end() <= front.source.len);

        const valued = (names.header.kind == .number) != (names.wanted.kind == .number);
        if (valued) return .open;
        if (names.header.kind != .identifier) return .differs;
        if (names.wanted.kind != .identifier) return .differs;

        const source = front.source;
        const same = std.mem.eql(u8, names.header.text(source), names.wanted.text(source));
        const header = rust.declared_type_of(front, names.header.span());
        const wanted = rust.declared_type_of(front, names.wanted.span());

        if (header) |one| {
            if (wanted) |other| {
                const items: rust.NodePair = .{ .first = one.index(), .second = other.index() };
                return if (rust.is_same_item(front, items)) .same else .differs;
            }
        }

        const declared = header != null or wanted != null;

        if (declared) {
            const other = if (header == null) names.header else names.wanted;
            const apart = !same or rust.is_foreign(front, other.span());
            return if (apart) .differs else .open;
        }

        const unknown: Fit = if (same) .open else .differs;
        const one = rust.Origin.of(front, names.header.span()) orelse return unknown;
        const other = rust.Origin.of(front, names.wanted.span()) orelse return unknown;
        return if (one.hash == other.hash) .same else unknown;
    }
};

const Parameter = struct {
    default: ?Span,
    definition: u32,
    position: u32,

    fn default_of(front: *const Front, parameter: Span) ?Span {
        assert(front.language == .rust);
        assert(parameter.end() <= front.source.len);

        var depth: calls_module.RustDepth = .{};

        for (rust.tokens_in(front, parameter)) |token| {
            const assigns = depth.is_zero() and token.is_punctuation(.assign);
            if (assigns) return .between(.{ .start = token.end(), .stop = parameter.end() });

            depth.step(token);
        }

        return null;
    }

    fn of(front: *const Front, name: Span) ?Parameter {
        assert(front.language == .rust);
        assert(name.end() <= front.source.len);

        const bound = calls_module.declaring_view_of(front, name) orelse return null;
        const generics = bound.declaring.parent() orelse return null;
        const definition = generics.parent() orelse return null;

        switch (definition.rust.kind()) {
            .item_enum, .item_struct, .item_type, .item_union => {},
            else => return null,
        }

        var children = generics.rust.children();
        var position: u32 = 0;

        for (0..child_count_max) |_| {
            const child = children.next() orelse return null;

            if (child.node == bound.declaring.index()) {
                return .{
                    .default = default_of(front, bound.declaring.span()),
                    .definition = definition.index(),
                    .position = position,
                };
            }

            if (child.kind() != .lifetime_param) position += 1;
        }

        return null;
    }
};

pub const Spelled = struct {
    applied: ?Span = null,
    span: Span,
};

pub const Wanted = struct {
    caller: u32,
    spelled: Spelled,

    pub fn at(front: *const Front, name: Span) Wanted {
        assert(front.language == .rust);
        assert(name.end() <= front.source.len);

        return .{ .caller = name.offset, .spelled = rust.spelled_at(front, name) };
    }
};

const Written = struct {
    context: u32,
    span: Span,
};

const contexts_max: u32 = 8;
const frames_max: u32 = 8;
const path_roots = [_][]const u8{ "crate", "self", "super" };
const pointer_qualifiers = [_][]const u8{ "const", "mut" };
const steps_max: u32 = tokens_max * 2;
const tokens_max: u32 = 64;

pub fn argument_in(front: *const Front, spelled: Spelled) ?Spelled {
    assert(front.language == .rust);
    assert(spelled.span.end() <= front.source.len);

    var contexts: Contexts = .empty;
    var held: Written = .{ .context = contexts.enter(front, spelled), .span = spelled.span };

    for (0..contexts_max) |_| {
        const name = calls_module.name_first_in(front, held.span) orelse break;
        if (name.end() != held.span.end()) break;

        switch (contexts.argument_of(front, .{ .context = held.context, .span = name })) {
            .absent => break,
            .omitted => return null,
            .passed => |passed| held = passed,
        }
    }

    const applied = if (contexts.names_parameter(front, held)) spelled.applied else null;
    return .{ .applied = applied, .span = held.span };
}

pub fn fit_of(front: *const Front, types: struct { header: Spelled, wanted: Wanted }) Fit {
    assert(front.language == .rust);
    assert(types.header.span.end() <= front.source.len);
    assert(types.wanted.caller < front.source.len);

    var expansions: [2]Expansion = undefined;
    const header = expansions[0].expand(front, types.header);
    const wanted = expansions[1].expand(front, types.wanted.spelled);
    const known = header.len > 0 and wanted.len > 0;
    if (!known) return .open;

    var comparison: Comparison = .{
        .caller = types.wanted.caller,
        .fit = .same,
        .front = front,
        .header = .{ .tokens = header },
        .resolves = false,
        .wanted = .{ .tokens = wanted },
    };

    const fit = comparison.run();
    if (fit == .differs) return fit;

    const aliased = expansions[0].contexts.count + expansions[1].contexts.count > 0;
    const spans: [2]Span = .{ types.header.span, types.wanted.spelled.span };
    const settled = !aliased and rust.is_beside(front, spans);
    if (settled) return fit;

    comparison.fit = .same;
    comparison.header.index = 0;
    comparison.resolves = true;
    comparison.wanted.index = 0;

    return comparison.run();
}

pub fn settled_of(front: *const Front, spelled: Spelled) Spelled {
    assert(front.language == .rust);
    assert(spelled.span.end() <= front.source.len);

    return argument_in(front, spelled) orelse spelled;
}

fn application_stop(front: *const Front, range: struct { last: u32, stop: u32 }) u32 {
    const tokens = front.tokens();

    assert(range.last < range.stop);
    assert(range.stop <= tokens.len);

    var open = range.last + 1;
    if (open == range.stop) return range.stop;
    if (std.mem.eql(u8, tokens[open].text(front.source), "::")) open += 1;
    if (open == range.stop) return range.last + 1;
    if (!tokens[open].is_punctuation(.less)) return range.last + 1;

    var depth: calls_module.RustDepth = .{};
    var stop = range.stop;

    for (open..range.stop) |index| {
        depth.step(tokens[index]);

        if (!depth.is_zero()) continue;

        stop = @intCast(index + 1);
        break;
    }

    assert(stop > range.last);

    return stop;
}

fn argument_at(front: *const Front, applied: Span, position: u32) ?Span {
    assert(front.language == .rust);
    assert(applied.end() <= front.source.len);
    assert(position < child_count_max);

    const end = applied.end();
    const head = rust.head_of(front, applied) orelse return null;

    const open = calls_module.rust_angle_open_after(front, .{
        .end = end,
        .offset = head.end(),
    }) orelse return null;

    return calls_module.rust_angle_argument_at(front, .{
        .end = end,
        .open_index = open,
        .wanted = position,
    });
}

fn is_around(front: *const Front, options: struct { caller: u32, parameter: u32 }) bool {
    assert(options.parameter < front.node_count());
    assert(options.caller < front.source.len);

    const held = front.view(options.parameter) orelse return false;
    const generics = held.parent() orelse return false;
    const definition = generics.parent() orelse return false;
    return definition.span().contains(options.caller);
}

fn is_inferred(front: *const Front, applied: Span) bool {
    assert(front.language == .rust);
    assert(applied.end() <= front.source.len);

    const head = rust.head_of(front, applied) orelse return false;
    const path = rust.path_around(front, head) orelse return false;
    const holder = path.parent() orelse return false;
    if (holder.rust.kind() == .type_path) return false;

    return calls_module.rust_angle_open_after(front, .{
        .end = applied.end(),
        .offset = head.end(),
    }) == null;
}

fn is_segment(token: Token, source: []const u8) bool {
    assert(token.length > 0);
    assert(token.end() <= source.len);

    if (token.kind == .identifier) return true;
    return scan.word_in(&path_roots, token.text(source));
}

fn path_last_at(front: *const Front, frame: *const Frame) u32 {
    const tokens = front.tokens();

    assert(frame.index < frame.stop);
    assert(frame.stop <= tokens.len);

    var last = frame.index;

    for (frame.index..frame.stop) |_| {
        if (last + 2 >= frame.stop) break;
        if (!is_segment(tokens[last + 2], front.source)) break;
        if (!std.mem.eql(u8, tokens[last + 1].text(front.source), "::")) break;

        last += 2;
    }

    assert(last < frame.stop);

    return last;
}
